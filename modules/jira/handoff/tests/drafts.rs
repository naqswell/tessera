use serde_json::{Value, json};
use std::{
    fs,
    io::{Read, Write},
    os::unix::fs::{PermissionsExt, symlink},
    path::PathBuf,
    process::{Child, Command, ExitStatus, Stdio},
    time::{Duration, Instant},
};
use tessera_jira_handoff::execute;

struct Fixture {
    _temp: tempfile::TempDir,
    root: PathBuf,
    snapshot: PathBuf,
    state: PathBuf,
    raw: String,
    request: Value,
}
impl Fixture {
    fn new() -> Self {
        let temp = tempfile::tempdir().unwrap();
        let root = fs::canonicalize(temp.path()).unwrap();
        fs::set_permissions(&root, fs::Permissions::from_mode(0o700)).unwrap();
        // Frozen access context envelope inside the snapshot.lua wrapper.
        // Only the sandbox-specific origin is substituted.
        let mut frozen: Value =
            serde_json::from_str(include_str!("fixtures/nvim-snapshot.json")).unwrap();
        frozen["project_root"] = json!(root);
        let raw = frozen["raw_response"].as_str().unwrap().to_owned();
        let snapshot = root.join("snapshot.json");
        fs::write(&snapshot, serde_json::to_vec(&frozen).unwrap()).unwrap();
        fs::set_permissions(&snapshot, fs::Permissions::from_mode(0o600)).unwrap();
        let request = json!({"schema_version":1,"operation":"draft","snapshot_path":snapshot,"origin_project":root,"issue_key":"DEMO-1","destination":root,"instruction":"  Original instruction\n保持原文\n"});
        let state = root.join("state");
        Self {
            _temp: temp,
            root,
            snapshot,
            state,
            raw,
            request,
        }
    }
    fn run(&self) -> Result<Value, String> {
        execute(
            &serde_json::to_vec(&self.request).unwrap(),
            "demo",
            &self.state,
        )
    }
}

#[test]
fn authoritative_bytes_and_instruction_survive_source_removal() {
    let f = Fixture::new();
    let original = fs::read_to_string(&f.snapshot).unwrap();
    let result = f.run().unwrap();
    let path = PathBuf::from(result["draft_path"].as_str().unwrap());
    fs::remove_file(&f.snapshot).unwrap();
    let saved: Value = serde_json::from_slice(&fs::read(&path).unwrap()).unwrap();
    assert_eq!(saved["raw_response"], f.raw);
    assert_eq!(saved["snapshot"]["bytes"], original);
    assert_eq!(saved["instruction"], f.request["instruction"]);
    assert_eq!(saved["message"], result["message"]);
    assert!(
        result["message"]
            .as_str()
            .unwrap()
            .starts_with("Jira task instruction\n")
    );
    assert!(
        !result["message"]
            .as_str()
            .unwrap()
            .contains("Local handoff draft — not sent")
    );
    assert!(
        result["message"]
            .as_str()
            .unwrap()
            .contains(f.request["instruction"].as_str().unwrap())
    );
    use sha2::{Digest, Sha256};
    assert_eq!(
        saved["snapshot"]["sha256"],
        format!("{:x}", Sha256::digest(original.as_bytes()))
    );
    assert!(
        result["message"]
            .as_str()
            .unwrap()
            .contains("9007199254740993")
    );
    assert_eq!(
        fs::metadata(path).unwrap().permissions().mode() & 0o777,
        0o400
    );
}

#[test]
fn oversized_and_malformed_authority_fail_before_storage() {
    for case in [
        "instruction",
        "message",
        "snapshot",
        "malformed",
        "raw_source",
        "raw_key",
        "raw_status",
    ] {
        let mut f = Fixture::new();
        let mut snapshot: Value = serde_json::from_slice(&fs::read(&f.snapshot).unwrap()).unwrap();
        let mut raw: Value = serde_json::from_str(&f.raw).unwrap();
        match case {
            "instruction" => f.request["instruction"] = json!("x".repeat(16 * 1024 + 1)),
            "message" => raw["data"]["issue"]["body"] = json!("x".repeat(8 * 1024 * 1024)),
            "snapshot" => {
                fs::OpenOptions::new()
                    .write(true)
                    .open(&f.snapshot)
                    .unwrap()
                    .set_len(64 * 1024 * 1024 + 1)
                    .unwrap();
                assert!(f.run().is_err());
                assert!(!f.state.exists());
                continue;
            }
            "raw_source" => raw["source_id"] = json!("other"),
            "raw_key" => raw["data"]["issue"]["key"] = json!("DEMO-2"),
            "raw_status" => raw["ok"] = json!(false),
            "malformed" => {}
            _ => unreachable!(),
        }
        snapshot["raw_response"] = if case == "malformed" {
            json!("{")
        } else {
            json!(raw.to_string())
        };
        fs::write(&f.snapshot, snapshot.to_string()).unwrap();
        assert!(f.run().is_err(), "{case}");
        assert!(!f.state.exists(), "{case}");
    }
}

#[test]
fn invalid_inputs_do_not_write_state() {
    for mutation in [
        "unknown", "empty", "source", "raw", "coverage", "time", "origin", "key", "version",
        "extra",
    ] {
        let mut f = Fixture::new();
        let mut snapshot: Value = serde_json::from_slice(&fs::read(&f.snapshot).unwrap()).unwrap();
        match mutation {
            "unknown" => f.request["operation"] = json!("send"),
            "empty" => f.request["instruction"] = json!(" \n"),
            "source" => snapshot["source_id"] = json!("other"),
            "raw" => snapshot["raw_response"] = json!("{}"),
            "coverage" => snapshot["context"]["coverage"]["comments"] = json!("partial"),
            "time" => snapshot["context"]["coverage"]["finished_at"] = json!(0),
            "origin" => snapshot["project_root"] = json!("/"),
            "key" => f.request["issue_key"] = json!("DEMO-2"),
            "version" => f.request["schema_version"] = json!(2),
            "extra" => f.request["recipient"] = json!("hidden"),
            _ => unreachable!(),
        }
        fs::write(&f.snapshot, serde_json::to_vec(&snapshot).unwrap()).unwrap();
        assert!(f.run().is_err(), "{mutation}");
        assert!(!f.state.exists(), "{mutation}");
    }
}

#[test]
fn rejects_symlinks_insecure_paths_and_nonregular_snapshot() {
    let mut f = Fixture::new();
    let alias = f.root.join("alias");
    symlink(&f.snapshot, &alias).unwrap();
    f.request["snapshot_path"] = json!(alias);
    assert!(f.run().is_err());
    f.request["snapshot_path"] = json!(f.snapshot);
    fs::create_dir(&f.state).unwrap();
    fs::set_permissions(&f.state, fs::Permissions::from_mode(0o755)).unwrap();
    assert!(f.run().is_err());
    assert!(!f.state.join("tessera").exists());
    fs::remove_dir(&f.state).unwrap();
    symlink(&f.root, &f.state).unwrap();
    assert!(f.run().is_err());
    fs::remove_file(&f.state).unwrap();
    fs::set_permissions(&f.root, fs::Permissions::from_mode(0o777)).unwrap();
    assert!(f.run().is_err());
    fs::set_permissions(&f.root, fs::Permissions::from_mode(0o700)).unwrap();
    fs::remove_file(&f.snapshot).unwrap();
    let name = std::ffi::CString::new(f.snapshot.to_str().unwrap()).unwrap();
    assert_eq!(unsafe { libc::mkfifo(name.as_ptr(), 0o600) }, 0);
    let start = Instant::now();
    assert!(f.run().is_err());
    assert!(start.elapsed() < Duration::from_secs(1));
}

#[test]
fn concurrent_publication_is_complete_and_unique() {
    let f = Fixture::new();
    let request = serde_json::to_vec(&f.request).unwrap();
    let handles: Vec<_> = (0..16)
        .map(|_| {
            let request = request.clone();
            let state = f.state.clone();
            std::thread::spawn(move || execute(&request, "demo", &state).unwrap())
        })
        .collect();
    let mut paths = std::collections::HashSet::new();
    for handle in handles {
        let data = handle.join().unwrap();
        let path = data["draft_path"].as_str().unwrap();
        assert!(paths.insert(path.to_owned()));
        let saved: Value = serde_json::from_slice(&fs::read(path).unwrap()).unwrap();
        assert_eq!(saved["message"], data["message"]);
    }
    assert_eq!(
        fs::read_dir(f.state.join("tessera/jira/handoff-drafts"))
            .unwrap()
            .count(),
        16
    );
}

fn command(f: &Fixture) -> Command {
    let mut c = Command::new(env!("CARGO_BIN_EXE_tessera-jira-handoff"));
    c.arg("request")
        .env("TESSERA_JIRA_SOURCE_ID", "demo")
        .env("XDG_STATE_HOME", &f.state)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    c
}

#[test]
fn frozen_nvim_snapshot_drafts_through_process_with_exact_instruction_and_numbers() {
    let f = Fixture::new();
    let mut child = command(&f).spawn().unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(&serde_json::to_vec(&f.request).unwrap())
        .unwrap();
    let output = child.wait_with_output().unwrap();
    assert!(
        output.status.success(),
        "{}",
        String::from_utf8_lossy(&output.stdout)
    );
    let envelope: Value = serde_json::from_slice(&output.stdout).unwrap();
    let draft: Value = serde_json::from_slice(
        &fs::read(envelope["data"]["draft_path"].as_str().unwrap()).unwrap(),
    )
    .unwrap();
    assert_eq!(draft["instruction"], f.request["instruction"]);
    assert_eq!(draft["raw_response"], f.raw);
    let raw: Value = serde_json::from_str(draft["raw_response"].as_str().unwrap()).unwrap();
    assert_eq!(
        raw["data"]["issue"]["fields"]["customfield_large"].to_string(),
        "9007199254740993"
    );
    assert_eq!(
        raw["data"]["comments"][0]["customfield_large"].to_string(),
        "12345678901234567890"
    );
    assert_eq!(raw["data"]["coverage"]["started_at"], 1700000000_u64);
    assert_eq!(draft["message"], envelope["data"]["message"]);
}

#[test]
fn collection_timestamps_must_be_nested_and_match_authority() {
    for case in ["missing", "misplaced", "different", "future"] {
        let f = Fixture::new();
        let mut snapshot: Value = serde_json::from_slice(&fs::read(&f.snapshot).unwrap()).unwrap();
        match case {
            "missing" => {
                snapshot["context"]["coverage"]
                    .as_object_mut()
                    .unwrap()
                    .remove("started_at");
            }
            "misplaced" => {
                for field in ["started_at", "finished_at"] {
                    let value = snapshot["context"]["coverage"]
                        .as_object_mut()
                        .unwrap()
                        .remove(field)
                        .unwrap();
                    snapshot["context"][field] = value;
                }
            }
            "different" => snapshot["context"]["coverage"]["started_at"] = json!(1),
            "future" => snapshot["context"]["coverage"]["finished_at"] = json!(u64::MAX),
            _ => unreachable!(),
        }
        fs::write(&f.snapshot, snapshot.to_string()).unwrap();
        assert!(f.run().is_err(), "{case}");
        assert!(!f.state.exists());
    }
}

#[test]
fn process_protocol_and_unknown_operation_never_send() {
    let f = Fixture::new();
    for operation in ["capabilities", "send", "retry"] {
        let mut child = command(&f).spawn().unwrap();
        write!(
            child.stdin.take().unwrap(),
            "{}",
            json!({"schema_version":1,"operation":operation})
        )
        .unwrap();
        let output = child.wait_with_output().unwrap();
        let response: Value = serde_json::from_slice(&output.stdout).unwrap();
        assert_eq!(response["ok"], operation == "capabilities");
        assert_eq!(output.status.success(), operation == "capabilities");
        if operation == "capabilities" {
            assert_eq!(response["data"]["delivery"], false);
        }
        assert!(!f.state.exists());
    }
}

fn wait_bounded(child: &mut Child, limit: Duration) -> ExitStatus {
    let start = Instant::now();
    loop {
        if let Some(status) = child.try_wait().unwrap() {
            return status;
        }
        if start.elapsed() >= limit {
            let _ = child.kill();
            let _ = child.wait();
            panic!("Child did not exit within watchdog allowance {limit:?}");
        }
        std::thread::sleep(Duration::from_millis(20));
    }
}

#[test]
fn stalled_input_and_cancellation_are_bounded() {
    let f = Fixture::new();
    let mut child = command(&f).spawn().unwrap();
    let input = child.stdin.take().unwrap();
    // Runtime deadline remains five seconds. Allow CI scheduling delay while
    // ensuring a broken deadline cannot hang the test suite indefinitely.
    let status = wait_bounded(&mut child, Duration::from_secs(15));
    assert!(!status.success());
    let mut bytes = Vec::new();
    child
        .stdout
        .take()
        .unwrap()
        .read_to_end(&mut bytes)
        .unwrap();
    let response: Value = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(response["error"]["message"], "Pipe deadline exceeded");
    drop(input);
    let mut child = command(&f).spawn().unwrap();
    std::thread::sleep(Duration::from_millis(100));
    unsafe {
        libc::kill(child.id() as i32, libc::SIGTERM);
    }
    assert!(!wait_bounded(&mut child, Duration::from_secs(5)).success());
    assert!(!f.state.exists());
}

#[test]
fn stalled_output_is_bounded_even_after_local_save() {
    let mut f = Fixture::new();
    let mut snapshot: Value = serde_json::from_slice(&fs::read(&f.snapshot).unwrap()).unwrap();
    let mut response: Value = serde_json::from_str(&f.raw).unwrap();
    response["data"]["issue"]["description"] = json!("x".repeat(1024 * 1024));
    snapshot["raw_response"] = json!(response.to_string());
    fs::write(&f.snapshot, snapshot.to_string()).unwrap();
    f.request["instruction"] = json!("Draft");
    let mut child = command(&f).spawn().unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(&serde_json::to_vec(&f.request).unwrap())
        .unwrap();
    assert!(!wait_bounded(&mut child, Duration::from_secs(15)).success());
    assert_eq!(
        fs::read_dir(f.state.join("tessera/jira/handoff-drafts"))
            .unwrap()
            .count(),
        1
    );
}
