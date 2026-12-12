#![cfg(unix)]
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    fs,
    io::{Read, Write},
    net::TcpListener,
    os::unix::fs::PermissionsExt,
    path::PathBuf,
    process::{Command, Output, Stdio},
    thread,
    time::{Duration, Instant},
};

const RUNTIME: &str = env!("CARGO_BIN_EXE_tessera-review");

#[test]
fn person_message_freezes_worktree_recipient_body_and_retry_key() {
    let f = Fixture::new();
    let before = f.git_bytes();
    let mut input = json!({"worktree":f.root,"to":{"host":"codex","session":"A"},
        "key":"a".repeat(64),"body":"Check the empty case\nСпасибо"});
    let send = |value| f.call(&["agent", "--message"], value);
    f.bind("B");
    let blocked = send(input.clone());
    assert!(!blocked.status.success());
    assert_eq!(
        serde_json::from_slice::<Value>(&blocked.stdout).unwrap()["reason"],
        "recipient_changed"
    );
    f.bind("A");
    let mut wrong = input.clone();
    wrong["worktree"] = json!("/");
    assert!(!send(wrong).status.success());
    let first = send(input.clone());
    assert!(first.status.success(), "{first:?}");
    assert_eq!(
        serde_json::from_slice::<Value>(&first.stdout).unwrap()["status"],
        "unconfirmed"
    );
    let folder = f.state.join("tessera/review/receipts");
    let file = fs::read_dir(&folder)
        .unwrap()
        .next()
        .unwrap()
        .unwrap()
        .path();
    let saved = fs::read(&file).unwrap();
    assert!(send(input.clone()).status.success());
    input["body"] = json!("other");
    assert!(!send(input).status.success());
    assert_eq!(saved, fs::read(file).unwrap());
    assert_eq!(fs::read_dir(folder).unwrap().count(), 1);
    assert_eq!(before, f.git_bytes());
}

struct Fixture {
    _temp: tempfile::TempDir,
    root: PathBuf,
    state: PathBuf,
    native: PathBuf,
    binding: PathBuf,
    drafts: PathBuf,
}

impl Fixture {
    fn git_bytes(&self) -> BTreeMap<PathBuf, Vec<u8>> {
        fn visit(path: &std::path::Path, rows: &mut BTreeMap<PathBuf, Vec<u8>>) {
            for entry in fs::read_dir(path).unwrap() {
                let path = entry.unwrap().path();
                if path.is_dir() {
                    visit(&path, rows);
                } else {
                    rows.insert(path.clone(), fs::read(path).unwrap());
                }
            }
        }
        let mut rows = BTreeMap::new();
        visit(&self.root, &mut rows);
        rows
    }
    fn new() -> Self {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path().join("repo");
        fs::create_dir(&root).unwrap();
        assert!(
            Command::new("git")
                .args(["init", "-q"])
                .arg(&root)
                .status()
                .unwrap()
                .success()
        );
        let root = root.canonicalize().unwrap();
        fs::write(root.join("file"), "original\n").unwrap();
        let state = temp.path().join("state");
        let native = temp.path().join("native");
        fs::write(&native, "#!/bin/sh\nexit 87\n").unwrap();
        fs::set_permissions(&native, fs::Permissions::from_mode(0o700)).unwrap();
        let hash: String = Sha256::digest(root.to_str().unwrap().as_bytes())
            .iter()
            .map(|byte| format!("{byte:02x}"))
            .collect();
        let base = state.join("tessera/review");
        let binding = base.join(format!("bindings/{hash}.json"));
        let drafts = base.join(format!("drafts/{hash}.json"));
        fs::create_dir_all(binding.parent().unwrap()).unwrap();
        fs::create_dir_all(drafts.parent().unwrap()).unwrap();
        let fixture = Self {
            _temp: temp,
            root,
            state,
            native,
            binding,
            drafts,
        };
        fixture.bind("A");
        fixture
    }

    fn bind(&self, session: &str) {
        fs::write(
            &self.binding,
            json!({"version":1,"worktree":self.root,
            "to":{"host":"codex","session":session}})
            .to_string(),
        )
        .unwrap();
    }

    fn call(&self, args: &[&str], input: Value) -> Output {
        let mut child = Command::new(RUNTIME)
            .arg("native-feedback")
            .arg(&self.native)
            .args(args)
            .current_dir(&self.root)
            .env("XDG_STATE_HOME", &self.state)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        child
            .stdin
            .take()
            .unwrap()
            .write_all(input.to_string().as_bytes())
            .unwrap();
        child.wait_with_output().unwrap()
    }

    fn add(&self) -> String {
        let result = self.call(&["notes","add"], json!({
            "path":"file","side":"new","line_start":1,"line_end":1,"excerpt":"original",
            "text":"Keep the original excerpt","revision":{"kind":"file","label":"Working","right":{"source":"working"}}
        }));
        assert!(result.status.success(), "{:?}", result);
        serde_json::from_slice::<Value>(&result.stdout).unwrap()["draft"]["id"]
            .as_str()
            .unwrap()
            .into()
    }
}

#[test]
fn followup_binds_exact_open_decisions_body_and_recipient() {
    let f = Fixture::new();
    let id = f.add();
    f.add();
    let mut store: Value = serde_json::from_slice(&fs::read(&f.drafts).unwrap()).unwrap();
    store["comments"][0]["status"] = json!("sent");
    store["comments"][0]["sent_at"] = json!(123);
    fs::write(&f.drafts, store.to_string()).unwrap();
    let read = |command: &str| {
        let result = if command == "list" {
            f.call(&["notes", "list", "--json"], json!({}))
        } else {
            f.call(&["notes", command], json!({}))
        };
        assert!(result.status.success(), "{result:?}");
        serde_json::from_slice::<Value>(&result.stdout).unwrap()
    };
    assert_eq!(read("attention")["files"]["file"], json!([1, 0]));
    let token = read("checks")["items"][0]["token"].clone();
    assert!(
        f.call(
            &["notes", "decide"],
            json!({"id":id,"decision":"open","token":token})
        )
        .status
        .success()
    );
    assert_eq!(read("attention")["files"]["file"], json!([1, 1]));
    let before = fs::read(&f.drafts).unwrap();
    let preview = read("preview-open");
    assert_eq!(preview["count"], 1);
    let send = || {
        f.call(
            &["notes", "resend-open", "--expect-recipient", "codex", "A"],
            json!({"token":preview["token"]}),
        )
    };
    f.bind("B");
    assert!(!send().status.success());
    f.bind("A");
    fs::write(f.root.join("file"), "edited\n").unwrap();
    assert!(!send().status.success());
    assert_eq!(fs::read(&f.drafts).unwrap(), before);
    fs::write(f.root.join("file"), "original\n").unwrap();
    let result = send();
    assert!(result.status.success(), "{result:?}");
    let packet: Value = serde_json::from_slice(&result.stdout).unwrap();
    assert_eq!(packet["status"], "unconfirmed");
    let path = packet["receipt"].as_str().unwrap();
    let mut receipt: Value = serde_json::from_slice(&fs::read(path).unwrap()).unwrap();
    assert_eq!(receipt["request"]["body"], preview["body"]);
    assert_eq!(read("preview-open")["status"], "pending");
    receipt["status"] = json!("accepted");
    receipt["thread_id"] = json!("thread_fixture");
    fs::write(path, receipt.to_string()).unwrap();
    assert_eq!(read("list")["drafts"].as_array().unwrap().len(), 1);
    let items = read("checks")["items"].clone();
    assert_eq!(items.as_array().unwrap().len(), 1);
    assert_eq!(items[0]["decision"], "recheck");
    assert!(!send().status.success());
    let after: Value = serde_json::from_slice(&fs::read(&f.drafts).unwrap()).unwrap();
    assert_eq!(after["comments"][0], store["comments"][0]);
    assert_eq!(after["comments"][1], store["comments"][1]);
}

#[test]
fn sent_checks_are_local_conditional_and_never_rewrite_delivery() {
    let f = Fixture::new();
    let id = f.add();
    let checks = || {
        let out = f.call(&["notes", "checks"], json!({}));
        assert!(out.status.success(), "{out:?}");
        serde_json::from_slice::<Value>(&out.stdout).unwrap()["items"].clone()
    };
    assert_eq!(checks(), json!([]));
    let mut store: Value = serde_json::from_slice(&fs::read(&f.drafts).unwrap()).unwrap();
    store["comments"][0]["status"] = json!("sent");
    store["comments"][0]["sent_at"] = json!(123);
    fs::write(&f.drafts, store.to_string()).unwrap();
    let original = fs::read(&f.drafts).unwrap();
    let file = f.root.join("file");
    let item = checks()[0].clone();
    assert_eq!(item["location"], "same");
    let decide = |item: &Value, value: &str| {
        f.call(
            &["notes", "decide"],
            json!({"id":id,"token":item["token"],"decision":value}),
        )
        .status
        .success()
    };
    fs::write(&file, "other\noriginal\n").unwrap();
    assert!(!decide(&item, "fixed"));
    let moved = checks()[0].clone();
    assert_eq!(moved["location"], "moved");
    assert_eq!(moved["line"], 2);
    let git = f.git_bytes();
    let code = f.call(&["notes", "code"], json!({"id":id,"token":moved["token"]}));
    assert_eq!(
        serde_json::from_slice::<Value>(&code.stdout).unwrap()["code"],
        "other\noriginal\n"
    );
    assert!(decide(&moved, "fixed"));
    assert!(!decide(&moved, "open"));
    assert_eq!(checks()[0]["decision"], "fixed");
    assert_eq!(git, f.git_bytes());
    fs::write(&file, "corrected\n").unwrap();
    let changed = checks()[0].clone();
    assert_eq!(changed["location"], "changed");
    assert_eq!(changed["current"], "corrected");
    assert_eq!(changed["decision"], "recheck");
    assert!(decide(&changed, "open"));
    assert_eq!(checks()[0]["decision"], "open");
    fs::write(&file, "original\noriginal\n").unwrap();
    assert_eq!(checks()[0]["location"], "ambiguous");
    assert!(checks()[0]["line"].is_null());
    fs::remove_file(&file).unwrap();
    std::os::unix::fs::symlink(&f.binding, &file).unwrap();
    let missing = checks()[0].clone();
    assert_eq!(missing["location"], "unavailable");
    assert!(!decide(&missing, "fixed"));
    assert_eq!(original, fs::read(&f.drafts).unwrap());
}

#[test]
fn checks_translate_saved_patch_rows_without_guessing_when_the_patch_is_lost() {
    let f = Fixture::new();
    f.add();
    let patch = f._temp.path().join("saved.patch");
    fs::write(
        &patch,
        "diff --git a/file b/file\n--- a/file\n+++ b/file\n@@ -9 +1,2 @@\n-old\n+first\n+second\n",
    )
    .unwrap();
    let mut store: Value = serde_json::from_slice(&fs::read(&f.drafts).unwrap()).unwrap();
    let d = &mut store["comments"][0];
    d["status"] = json!("sent");
    d["revision"] = json!({"kind":"last-turn","label":"Last Turn","iteration":"fixture",
        "right":{"source":"patch","patch":patch}});
    d["anchor"] =
        json!({"path":"file","side":"new","line_start":7,"line_end":7,"excerpt":"+second"});
    fs::write(&f.drafts, store.to_string()).unwrap();
    fs::write(f.root.join("file"), "first\ncorrected\n").unwrap();
    let check = || {
        let output = f.call(&["notes", "checks"], json!({}));
        assert!(output.status.success(), "{output:?}");
        serde_json::from_slice::<Value>(&output.stdout).unwrap()["items"][0].clone()
    };
    let result = check();
    assert_eq!(result["line"], 2);
    assert_eq!(result["before"], "second");
    assert_eq!(result["current"], "corrected");
    fs::remove_file(patch).unwrap();
    let lost = check();
    assert_eq!(lost["location"], "unavailable");
    assert!(lost["line"].is_null());
    assert_ne!(lost["token"], result["token"]);
}

#[test]
fn capabilities_are_non_launching_outside_git_without_home() {
    let temp = tempfile::tempdir().unwrap();
    let sentinel = temp.path().join("git");
    fs::write(&sentinel, "#!/bin/sh\n: > \"$0.called\"\nexit 91\n").unwrap();
    fs::set_permissions(&sentinel, fs::Permissions::from_mode(0o700)).unwrap();
    for wrapper in [false, true] {
        let mut command = if wrapper {
            let mut command = Command::new("/bin/sh");
            command
                .arg(concat!(env!("CARGO_MANIFEST_DIR"), "/bin/pln"))
                .arg("--capabilities");
            command
        } else {
            let mut command = Command::new(RUNTIME);
            command.arg("capabilities");
            command
        };
        let output = command
            .arg("--json")
            .env_clear()
            .env("PATH", temp.path())
            .env("TESSERA_REVIEW_RUNTIME", RUNTIME)
            .env("TESSERA_PLANNOTATOR", &sentinel)
            .current_dir(temp.path())
            .output()
            .unwrap();
        assert!(output.status.success(), "{output:?}");
        let value: Value = serde_json::from_slice(&output.stdout).unwrap();
        assert_eq!(value["schema_version"], 1);
        assert_eq!(
            value["wrapper_protocol"],
            if wrapper { json!(1) } else { Value::Null }
        );
        assert!(PathBuf::from(value["runtime_executable"].as_str().unwrap()).is_absolute());
        assert_eq!(value["protocols"]["note_send_expected_recipient"], 1);
        assert_eq!(value["protocols"]["note_checks"], 1);
        assert_eq!(value["protocols"]["inbox_open"], 1);
        assert_eq!(fs::read_dir(temp.path()).unwrap().count(), 1);
    }
    assert!(
        !Command::new(RUNTIME)
            .args(["capabilities", "--json", "--wrapper-protocol", "2"])
            .env_clear()
            .current_dir(temp.path())
            .output()
            .unwrap()
            .status
            .success()
    );
}

#[test]
fn inbox_open_protocol_forwards_exact_arguments_and_native_failure() {
    let f = Fixture::new();
    let git = f.git_bytes();
    let log = f._temp.path().join("native-args");
    fs::write(
        &f.native,
        format!(
            "#!/bin/sh\nprintf '%s\\n' \"$@\" > '{}'\nprintf 'native output\\n'\nexit 23\n",
            log.display()
        ),
    )
    .unwrap();
    let mut binding: Value = serde_json::from_slice(&fs::read(&f.binding).unwrap()).unwrap();
    binding["thread_id"] = json!("saved_123");
    fs::write(&f.binding, binding.to_string()).unwrap();
    for (args, expected) in [
        (vec!["inbox", "--open"], "inbox\n--open\nsaved_123\n"),
        (
            vec!["inbox", "--open", "explicit_456"],
            "inbox\n--open\nexplicit_456\n",
        ),
        (vec!["inbox"], "inbox\n--open\nsaved_123\n"),
    ] {
        let output = Command::new("/bin/sh")
            .arg(concat!(env!("CARGO_MANIFEST_DIR"), "/bin/pln"))
            .args(args)
            .env("TESSERA_REVIEW_RUNTIME", RUNTIME)
            .env("TESSERA_PLANNOTATOR", &f.native)
            .env("XDG_STATE_HOME", &f.state)
            .current_dir(&f.root)
            .output()
            .unwrap();
        assert_eq!(output.status.code(), Some(23), "{output:?}");
        assert_eq!(output.stdout, b"native output\n");
        assert_eq!(fs::read_to_string(&log).unwrap(), expected);
    }
    f.bind("A");
    let output = f.call(&["inbox", "--open"], json!({}));
    assert_eq!(output.status.code(), Some(23));
    assert_eq!(fs::read_to_string(&log).unwrap(), "inbox\n--open\n");
    assert_eq!(f.git_bytes(), git);
}

#[test]
fn inbox_explicit_thread_validation_precedes_native_git_and_state() {
    let temp = tempfile::tempdir().unwrap();
    let native = temp.path().join("git");
    fs::write(&native, "#!/bin/sh\n: > \"$0.called\"\nexit 0\n").unwrap();
    fs::set_permissions(&native, fs::Permissions::from_mode(0o700)).unwrap();
    for args in [
        vec!["--open", ""],
        vec!["--open", "bad-thread"],
        vec!["--open", "../thread"],
        vec!["--open", "thread space"],
        vec!["--open", "тема"],
        vec!["--open", "--help"],
        vec!["--open", "valid_id", "extra"],
    ] {
        let output = Command::new(RUNTIME)
            .arg("native-feedback")
            .arg(&native)
            .arg("inbox")
            .args(args)
            .env_clear()
            .env("PATH", temp.path())
            .current_dir(temp.path())
            .output()
            .unwrap();
        assert!(!output.status.success(), "{output:?}");
        assert!(String::from_utf8_lossy(&output.stderr).contains("Usage: pln inbox --open"));
        assert_eq!(fs::read_dir(temp.path()).unwrap().count(), 1);
    }
}

#[test]
fn stale_confirmation_has_no_draft_receipt_or_binding_effects() {
    let f = Fixture::new();
    let git = f.git_bytes();
    let id = f.add();
    f.bind("B");
    let drafts = fs::read(&f.drafts).unwrap();
    let binding = fs::read(&f.binding).unwrap();
    let result = f.call(
        &["notes", "send", "--expect-recipient", "codex", "A"],
        json!({"ids":[id]}),
    );
    assert!(!result.status.success());
    let result: Value = serde_json::from_slice(&result.stdout).unwrap();
    assert_eq!(result["code"], "recipient_changed");
    assert_eq!(result["actual_recipient"]["session"], "B");
    assert_eq!(fs::read(&f.drafts).unwrap(), drafts);
    assert_eq!(fs::read(&f.binding).unwrap(), binding);
    assert!(!f.state.join("tessera/review/receipts").exists());
    fs::remove_file(&f.binding).unwrap();
    let result = f.call(
        &["notes", "send", "--expect-recipient", "codex", "A"],
        json!({}),
    );
    assert_eq!(
        serde_json::from_slice::<Value>(&result.stdout).unwrap()["actual_recipient"],
        Value::Null
    );
    assert_eq!(f.git_bytes(), git);
}

#[test]
fn conditional_discard_preserves_replacement_and_accepted_receipts() {
    let f = Fixture::new();
    let git = f.git_bytes();
    let id = f.add();
    let sent = f.call(
        &["notes", "send", "--expect-recipient", "codex", "A"],
        json!({"ids":[id]}),
    );
    assert!(sent.status.success(), "{sent:?}");
    let sent: Value = serde_json::from_slice(&sent.stdout).unwrap();
    assert_eq!(sent["status"], "unconfirmed");
    let batch = sent["batch"].as_str().unwrap();
    let receipt = sent["receipt"].as_str().unwrap();
    let before = fs::read(&f.drafts).unwrap();
    for wrong in ["replacement", "old-confirmation"] {
        let result = f.call(
            &[
                "notes",
                "discard",
                "--expect-batch",
                wrong,
                "--expect-receipt",
                receipt,
            ],
            json!({}),
        );
        assert!(!result.status.success());
        assert_eq!(
            serde_json::from_slice::<Value>(&result.stdout).unwrap()["code"],
            "pending_batch_changed"
        );
        assert_eq!(fs::read(&f.drafts).unwrap(), before);
    }
    let mut packet: Value = serde_json::from_slice(&fs::read(receipt).unwrap()).unwrap();
    packet["status"] = json!("accepted");
    packet["thread_id"] = json!("thread_test");
    fs::write(receipt, packet.to_string()).unwrap();
    let result = f.call(
        &[
            "notes",
            "discard",
            "--expect-batch",
            batch,
            "--expect-receipt",
            receipt,
        ],
        json!({}),
    );
    assert!(!result.status.success());
    assert_eq!(fs::read(&f.drafts).unwrap(), before);
    let retry = f.call(&["send", receipt], json!({}));
    assert!(retry.status.success(), "{retry:?}"); // Native sentinel must not run.
    packet["status"] = json!("unconfirmed");
    fs::write(receipt, packet.to_string()).unwrap();
    let result = f.call(
        &[
            "notes",
            "discard",
            "--expect-batch",
            batch,
            "--expect-receipt",
            receipt,
        ],
        json!({}),
    );
    assert!(result.status.success(), "{result:?}");
    let store: Value = serde_json::from_slice(&fs::read(&f.drafts).unwrap()).unwrap();
    assert_eq!(store["comments"][0]["status"], "draft");
    assert_eq!(store["comments"][0]["selected"], false);
    assert!(PathBuf::from(receipt).exists());
    assert_eq!(f.git_bytes(), git);
}

#[test]
fn accepted_receipt_is_reloaded_after_a_concurrent_retry() {
    let f = Fixture::new();
    f.add();
    let result = f.call(&["notes", "send"], json!({}));
    let sent: Value = serde_json::from_slice(&result.stdout).unwrap();
    let receipt = sent["receipt"].as_str().unwrap();
    let directory = f._temp.path().join("bin");
    fs::create_dir(&directory).unwrap();
    let entered = f._temp.path().join("entered");
    let release = f._temp.path().join("release");
    let git = Command::new("/bin/sh")
        .args(["-c", "command -v git"])
        .output()
        .unwrap();
    let git = String::from_utf8(git.stdout).unwrap();
    fs::write(directory.join("git"), format!(
        "#!/bin/sh\n: > \"$ENTERED\"\nwhile [ ! -f \"$RELEASE\" ]; do /bin/sleep 0.01; done\nexec '{}' \"$@\"\n", git.trim()
    )).unwrap();
    fs::set_permissions(directory.join("git"), fs::Permissions::from_mode(0o700)).unwrap();
    let mut child = Command::new(RUNTIME)
        .arg("native-feedback")
        .arg(&f.native)
        .args(["send", receipt])
        .current_dir(&f.root)
        .env("XDG_STATE_HOME", &f.state)
        .env("PATH", &directory)
        .env("ENTERED", &entered)
        .env("RELEASE", &release)
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(5);
    while !entered.exists() && Instant::now() < deadline {
        thread::sleep(Duration::from_millis(10));
    }
    if !entered.exists() {
        child.kill().unwrap();
        panic!("Retry never reached the worktree barrier");
    }
    // The first retry has loaded unconfirmed state. Another delivery now saves acceptance.
    let mut packet: Value = serde_json::from_slice(&fs::read(receipt).unwrap()).unwrap();
    packet["status"] = json!("accepted");
    packet["thread_id"] = json!("thread_concurrent");
    fs::write(receipt, packet.to_string()).unwrap();
    fs::write(release, "").unwrap();
    let result = child.wait_with_output().unwrap();
    assert!(result.status.success(), "{result:?}");
    assert!(String::from_utf8_lossy(&result.stderr).contains("nothing resent"));
}

#[test]
fn missing_receipt_write_recovers_without_losing_notes() {
    let f = Fixture::new();
    f.add();
    let receipts = f.state.join("tessera/review/receipts");
    fs::write(&receipts, "block directory creation").unwrap();
    let result = f.call(
        &["notes", "send", "--expect-recipient", "codex", "A"],
        json!({}),
    );
    assert!(!result.status.success());
    let store: Value = serde_json::from_slice(&fs::read(&f.drafts).unwrap()).unwrap();
    assert_eq!(store["comments"][0]["status"], "sending");
    fs::remove_file(receipts).unwrap();
    let result = f.call(&["notes", "list", "--json"], json!({}));
    assert!(result.status.success(), "{result:?}");
    let store: Value = serde_json::from_slice(&fs::read(&f.drafts).unwrap()).unwrap();
    assert_eq!(store["comments"][0]["status"], "draft");
    assert_eq!(store["comments"][0]["text"], "Keep the original excerpt");
}

#[test]
fn pointer_clear_failure_keeps_pending_drafts_and_receipt() {
    let f = Fixture::new();
    f.add();
    let result = f.call(&["notes", "send"], json!({}));
    let sent: Value = serde_json::from_slice(&result.stdout).unwrap();
    let receipt = sent["receipt"].as_str().unwrap();
    let batch = sent["batch"].as_str().unwrap();
    let mut binding: Value = serde_json::from_slice(&fs::read(&f.binding).unwrap()).unwrap();
    binding["pending_receipt"] = json!(receipt);
    fs::write(&f.binding, binding.to_string()).unwrap();
    let before = fs::read(&f.drafts).unwrap();
    let parent = f.binding.parent().unwrap();
    fs::set_permissions(parent, fs::Permissions::from_mode(0o500)).unwrap();
    let result = f.call(
        &[
            "notes",
            "discard",
            "--expect-batch",
            batch,
            "--expect-receipt",
            receipt,
        ],
        json!({}),
    );
    fs::set_permissions(parent, fs::Permissions::from_mode(0o700)).unwrap();
    assert!(!result.status.success(), "{result:?}");
    assert_eq!(fs::read(&f.drafts).unwrap(), before);
    assert!(PathBuf::from(receipt).exists());
    let result = f.call(
        &[
            "notes",
            "discard",
            "--expect-batch",
            batch,
            "--expect-receipt",
            receipt,
        ],
        json!({}),
    );
    assert!(result.status.success(), "{result:?}");
    let binding: Value = serde_json::from_slice(&fs::read(&f.binding).unwrap()).unwrap();
    assert!(binding["pending_receipt"].is_null());
}

#[test]
fn draft_write_failure_after_pointer_clear_is_recoverable() {
    let f = Fixture::new();
    f.add();
    let result = f.call(&["notes", "send"], json!({}));
    let sent: Value = serde_json::from_slice(&result.stdout).unwrap();
    let receipt = sent["receipt"].as_str().unwrap();
    let batch = sent["batch"].as_str().unwrap();
    let mut binding: Value = serde_json::from_slice(&fs::read(&f.binding).unwrap()).unwrap();
    binding["pending_receipt"] = json!(receipt);
    fs::write(&f.binding, binding.to_string()).unwrap();
    let before = fs::read(&f.drafts).unwrap();
    let parent = f.drafts.parent().unwrap();
    fs::set_permissions(parent, fs::Permissions::from_mode(0o500)).unwrap();
    let result = f.call(
        &[
            "notes",
            "discard",
            "--expect-batch",
            batch,
            "--expect-receipt",
            receipt,
        ],
        json!({}),
    );
    fs::set_permissions(parent, fs::Permissions::from_mode(0o700)).unwrap();
    assert!(!result.status.success(), "{result:?}");
    assert_eq!(fs::read(&f.drafts).unwrap(), before);
    let binding: Value = serde_json::from_slice(&fs::read(&f.binding).unwrap()).unwrap();
    assert!(binding["pending_receipt"].is_null());
    let result = f.call(
        &[
            "notes",
            "discard",
            "--expect-batch",
            batch,
            "--expect-receipt",
            receipt,
        ],
        json!({}),
    );
    assert!(result.status.success(), "{result:?}");
}

#[test]
fn reassigned_receipt_is_retained_without_native_call_and_other_drafts_survive_discard() {
    let f = Fixture::new();
    f.add();
    let result = f.call(&["notes", "send"], json!({}));
    let sent: Value = serde_json::from_slice(&result.stdout).unwrap();
    let receipt = sent["receipt"].as_str().unwrap();
    let batch = sent["batch"].as_str().unwrap();
    let saved = fs::read(receipt).unwrap();
    let other = f.add();
    f.bind("B");
    let result = f.call(&["send", receipt], json!({}));
    assert!(!result.status.success());
    assert!(String::from_utf8_lossy(&result.stderr).contains("assignment changed"));
    assert_eq!(fs::read(receipt).unwrap(), saved);
    let result = f.call(
        &[
            "notes",
            "discard",
            "--expect-batch",
            batch,
            "--expect-receipt",
            receipt,
        ],
        json!({}),
    );
    assert!(result.status.success(), "{result:?}");
    let store: Value = serde_json::from_slice(&fs::read(&f.drafts).unwrap()).unwrap();
    let other = store["comments"]
        .as_array()
        .unwrap()
        .iter()
        .find(|draft| draft["id"] == other)
        .unwrap();
    assert_eq!(other["status"], "draft");
    assert_eq!(other["selected"], true);
    assert_eq!(fs::read(receipt).unwrap(), saved);
}

#[test]
fn retry_preserves_native_key_recipient_body_and_reply_target() {
    let f = Fixture::new();
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let port = listener.local_addr().unwrap().port();
    fs::write(
        &f.native,
        format!("#!/bin/sh\nprintf '%s\\n' '{{\"running\":true,\"port\":{port}}}'\n"),
    )
    .unwrap();
    let server = thread::spawn(move || {
        let deadline = Instant::now() + Duration::from_secs(10);
        let mut posts = Vec::new();
        while posts.len() < 2 {
            let (mut stream, _) = match listener.accept() {
                Ok(stream) => stream,
                Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {
                    assert!(Instant::now() < deadline, "fixture request timed out");
                    thread::sleep(Duration::from_millis(5));
                    continue;
                }
                Err(error) => panic!("{error}"),
            };
            stream
                .set_read_timeout(Some(Duration::from_secs(3)))
                .unwrap();
            let mut bytes = Vec::new();
            let mut byte = [0];
            while !bytes.ends_with(b"\r\n\r\n") {
                stream.read_exact(&mut byte).unwrap();
                bytes.push(byte[0]);
            }
            let header = String::from_utf8(bytes).unwrap();
            let length: usize = header
                .lines()
                .find_map(|line| {
                    let (name, value) = line.split_once(':')?;
                    name.eq_ignore_ascii_case("content-length")
                        .then(|| value.trim().parse().unwrap())
                })
                .unwrap_or(0);
            let mut body = vec![0; length];
            stream.read_exact(&mut body).unwrap();
            let response = if header.starts_with("POST ") {
                let body: Value = serde_json::from_slice(&body).unwrap();
                posts.push((header.lines().next().unwrap().to_owned(), body.clone()));
                if posts.len() == 1 {
                    // Simulate acceptance with a lost response.
                    continue;
                }
                json!({"reply":{"thread_id":"thread_original","to":body["to"]}})
            } else {
                json!({"serverSession":"fixture_nonce"})
            }
            .to_string();
            write!(
                stream,
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
                response.len(),
                response
            )
            .unwrap();
        }
        posts
    });
    let mut binding: Value = serde_json::from_slice(&fs::read(&f.binding).unwrap()).unwrap();
    binding["thread_id"] = json!("thread_original");
    fs::write(&f.binding, binding.to_string()).unwrap();
    f.add();
    let first = f.call(
        &["notes", "send", "--expect-recipient", "codex", "A"],
        json!({}),
    );
    assert!(first.status.success(), "{first:?}");
    let first: Value = serde_json::from_slice(&first.stdout).unwrap();
    assert_eq!(first["status"], "unconfirmed");
    let receipt = first["receipt"].as_str().unwrap();
    let original: Value = serde_json::from_slice(&fs::read(receipt).unwrap()).unwrap();
    // Binding metadata may change, but the saved reply endpoint cannot.
    let mut binding: Value = serde_json::from_slice(&fs::read(&f.binding).unwrap()).unwrap();
    binding["thread_id"] = json!("thread_other");
    fs::write(&f.binding, binding.to_string()).unwrap();
    let result = f.call(&["send", receipt], json!({}));
    assert!(result.status.success(), "{result:?}");
    let posts = server.join().unwrap();
    assert_eq!(posts[0], posts[1]);
    assert!(posts[0].0.contains("/messages/thread_original/reply"));
    assert_eq!(posts[0].1["to"], original["request"]["to"]);
    assert_eq!(posts[0].1["words"], original["request"]["body"]);
    assert_eq!(
        posts[0].1["idempotency_key"],
        original["request"]["idempotency_key"]
    );
    let saved: Value = serde_json::from_slice(&fs::read(receipt).unwrap()).unwrap();
    assert_eq!(saved["status"], "accepted");
    assert_eq!(saved["reply_to"], original["reply_to"]);
}

#[test]
fn assignment_lock_contention_is_nonblocking_and_does_not_mutate_drafts() {
    let f = Fixture::new();
    f.add();
    let before = fs::read(&f.drafts).unwrap();
    let lock = fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(f.binding.with_extension("lock"))
        .unwrap();
    lock.try_lock().unwrap();
    let result = f.call(
        &["notes", "send", "--expect-recipient", "codex", "A"],
        json!({}),
    );
    assert!(!result.status.success());
    assert!(String::from_utf8_lossy(&result.stderr).contains("retry later"));
    assert_eq!(fs::read(&f.drafts).unwrap(), before);
    drop(lock);
    // Equality, not an assignment generation: returning to A permits A.
    f.bind("B");
    f.bind("A");
    let result = f.call(
        &["notes", "send", "--expect-recipient", "codex", "A"],
        json!({}),
    );
    assert!(result.status.success(), "{result:?}");
    assert_eq!(
        serde_json::from_slice::<Value>(&result.stdout).unwrap()["status"],
        "unconfirmed"
    );
}

#[test]
fn old_discard_confirmation_cannot_abandon_a_replacement_batch() {
    let f = Fixture::new();
    let id = f.add();
    let first = f.call(&["notes", "send"], json!({"ids":[id]}));
    let first: Value = serde_json::from_slice(&first.stdout).unwrap();
    assert!(f.call(&["notes", "discard"], json!({})).status.success());
    let second = f.call(&["notes", "send"], json!({"ids":[id]}));
    let second: Value = serde_json::from_slice(&second.stdout).unwrap();
    assert_ne!(first["batch"], second["batch"]);
    let before = fs::read(&f.drafts).unwrap();
    let result = f.call(
        &[
            "notes",
            "discard",
            "--expect-batch",
            first["batch"].as_str().unwrap(),
            "--expect-receipt",
            first["receipt"].as_str().unwrap(),
        ],
        json!({}),
    );
    assert!(!result.status.success());
    assert_eq!(
        serde_json::from_slice::<Value>(&result.stdout).unwrap()["code"],
        "pending_batch_changed"
    );
    assert_eq!(fs::read(&f.drafts).unwrap(), before);
}
