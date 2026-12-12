#![cfg(unix)]
//! Runtime regressions use disposable repositories and per-child environment.
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    ffi::OsString,
    fs::{self, File, OpenOptions},
    io::Write,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
    process::{Child, Command, Output, Stdio},
    thread,
    time::{Duration, Instant},
};

struct Running(Option<Child>);

struct SnapshotPause {
    entered: PathBuf,
    release: PathBuf,
}

impl SnapshotPause {
    fn wait(&self) {
        let deadline = Instant::now() + Duration::from_secs(5);
        while !self.entered.exists() {
            assert!(Instant::now() < deadline, "snapshot did not reach Git");
            thread::sleep(Duration::from_millis(10));
        }
    }

    fn release(&self) {
        fs::write(&self.release, "").unwrap();
    }
}

impl Drop for SnapshotPause {
    fn drop(&mut self) {
        let _ = fs::write(&self.release, "");
    }
}

struct ReadOnlyDirectory {
    path: PathBuf,
    permissions: fs::Permissions,
}

impl ReadOnlyDirectory {
    fn new(path: &Path) -> Self {
        let guard = Self {
            path: path.to_owned(),
            permissions: fs::metadata(path).unwrap().permissions(),
        };
        fs::set_permissions(path, fs::Permissions::from_mode(0o500)).unwrap();
        guard
    }
}

impl Drop for ReadOnlyDirectory {
    fn drop(&mut self) {
        fs::set_permissions(&self.path, self.permissions.clone()).unwrap();
    }
}

impl Running {
    fn wait(mut self) -> Output {
        let deadline = Instant::now() + Duration::from_secs(20);
        let child = self.0.as_mut().unwrap();
        while child.try_wait().unwrap().is_none() {
            assert!(Instant::now() < deadline, "runtime process timed out");
            thread::sleep(Duration::from_millis(10));
        }
        self.0.take().unwrap().wait_with_output().unwrap()
    }

    fn is_running(&mut self) -> bool {
        self.0.as_mut().unwrap().try_wait().unwrap().is_none()
    }
}

impl Drop for Running {
    fn drop(&mut self) {
        if let Some(child) = &mut self.0 {
            let _ = child.kill();
            let _ = child.wait();
        }
    }
}

fn checked(output: Output) -> Output {
    assert!(
        output.status.success(),
        "stdout: {}\nstderr: {}",
        String::from_utf8_lossy(&output.stdout),
        String::from_utf8_lossy(&output.stderr)
    );
    output
}

fn parsed(output: Output) -> Value {
    serde_json::from_slice(&checked(output).stdout).unwrap()
}

#[test]
fn assistant_message_requires_opt_in_and_matching_assignment() {
    let mut f = Fixture::new();
    for (id, enabled) in [("one", "0"), ("two", "1")] {
        f.set("TESSERA_CAPTURE_AGENT_MESSAGE", enabled);
        f.hook("prompt", Some(id));
        let mut payload = f.payload("stop", "thread-1", Some(id));
        payload["last_assistant_message"] = json!("Check input\nГотово");
        checked(f.call(&["turn", "hook", "codex"], Some(payload)));
        let current = f.current();
        if enabled == "0" {
            assert!(current["last_message"].is_null());
        } else {
            assert_eq!(current["last_message"]["body"], "Check input\nГотово");
            assert_eq!(current["last_message"]["turn"], current["latest"]["id"]);
        }
    }
    f.bind("codex", "other");
    assert!(f.current()["last_message"].is_null());
}

struct Fixture {
    temp: tempfile::TempDir,
    repo: PathBuf,
    env: BTreeMap<String, OsString>,
}

impl Fixture {
    fn new() -> Self {
        let temp = tempfile::tempdir().unwrap();
        let repo = temp.path().join("worktree");
        fs::create_dir(&repo).unwrap();
        let repo = repo.canonicalize().unwrap();
        let mut fixture = Self {
            env: BTreeMap::from([
                ("XDG_STATE_HOME".into(), temp.path().join("state").into()),
                ("HOME".into(), temp.path().into()),
                ("GIT_CONFIG_GLOBAL".into(), "/dev/null".into()),
                ("GIT_CONFIG_NOSYSTEM".into(), "1".into()),
                ("GIT_ALLOW_PROTOCOL".into(), "file".into()),
                ("GIT_TERMINAL_PROMPT".into(), "0".into()),
                ("GIT_AUTHOR_NAME".into(), "Test".into()),
                ("GIT_COMMITTER_NAME".into(), "Test".into()),
                ("GIT_AUTHOR_EMAIL".into(), "test@example.invalid".into()),
                ("GIT_COMMITTER_EMAIL".into(), "test@example.invalid".into()),
                ("TESSERA_LAST_TURN_GRACE_MS".into(), "0".into()),
                ("TESSERA_LAST_TURN_LIMIT".into(), "10".into()),
                ("TESSERA_LAST_TURN_STALE_MS".into(), "86400000".into()),
                ("TESSERA_LAST_TURN_LOCK_WAIT_MS".into(), "5000".into()),
            ]),
            temp,
            repo,
        };
        fixture.git(&["init", "-qb", "task/test"]);
        fixture.edit("base\nsecond\n");
        fixture.git(&["add", "file.txt"]);
        fixture.git(&["commit", "-qm", "fixture"]);
        fixture.bind("codex", "thread-1");
        fixture.set("TESSERA_LAST_TURN_LOCK_WAIT_MS", "0");
        fixture
    }

    fn set(&mut self, key: &str, value: impl Into<OsString>) {
        self.env.insert(key.into(), value.into());
    }

    fn command(&self, executable: impl AsRef<std::ffi::OsStr>) -> Command {
        let mut command = Command::new(executable);
        command.current_dir(&self.repo).envs(&self.env);
        for key in [
            "GIT_DIR",
            "GIT_WORK_TREE",
            "GIT_INDEX_FILE",
            "GIT_OBJECT_DIRECTORY",
            "GIT_ALTERNATE_OBJECT_DIRECTORIES",
            "GIT_CONFIG_COUNT",
        ] {
            command.env_remove(key);
        }
        command
    }

    fn git_at(&self, root: &Path, args: &[&str]) -> Vec<u8> {
        checked(
            self.command("git")
                .arg("-C")
                .arg(root)
                .args(args)
                .output()
                .unwrap(),
        )
        .stdout
    }

    fn git(&self, args: &[&str]) -> Vec<u8> {
        self.git_at(&self.repo, args)
    }

    fn spawn(&self, args: &[&str], input: Option<Value>) -> Running {
        let mut child = self
            .command(env!("CARGO_BIN_EXE_tessera-review"))
            .args(args)
            .stdin(if input.is_some() {
                Stdio::piped()
            } else {
                Stdio::null()
            })
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        if let Some(input) = input {
            child
                .stdin
                .take()
                .unwrap()
                .write_all(input.to_string().as_bytes())
                .unwrap();
        }
        Running(Some(child))
    }

    fn call(&self, args: &[&str], input: Option<Value>) -> Output {
        self.spawn(args, input).wait()
    }

    fn agent(&self, args: &[&str]) -> Output {
        let mut command = vec!["native-feedback", "/bin/false", "agent"];
        command.extend(args);
        self.call(&command, None)
    }

    fn bind(&self, host: &str, session: &str) {
        checked(self.agent(&["--bind", host, session]));
    }

    fn payload(&self, event: &str, session: &str, id: Option<&str>) -> Value {
        json!({"cwd": self.repo, "session_id": session, "event": event, "turn_id": id})
    }

    fn event(&self, host: &str, session: &str, event: &str, id: Option<&str>) -> Output {
        self.call(
            &["turn", "hook", host],
            Some(self.payload(event, session, id)),
        )
    }

    fn hook(&self, event: &str, id: Option<&str>) {
        checked(self.event("codex", "thread-1", event, id));
    }

    fn current(&self) -> Value {
        parsed(self.call(&["turn", "current", "--json"], None))
    }

    fn latest(&self) -> Value {
        self.current()["latest"].clone()
    }

    fn edit(&self, text: &str) {
        fs::write(self.repo.join("file.txt"), text).unwrap();
    }

    fn patch(turn: &Value) -> Vec<u8> {
        fs::read(turn["patch"].as_str().unwrap()).unwrap()
    }

    fn state_path(&self, folder: &str, extension: &str) -> PathBuf {
        let hash: String = Sha256::digest(self.repo.to_str().unwrap().as_bytes())
            .iter()
            .map(|byte| format!("{byte:02x}"))
            .collect();
        Path::new(self.env.get("XDG_STATE_HOME").unwrap())
            .join("tessera/review")
            .join(folder)
            .join(format!("{hash}.{extension}"))
    }

    fn lock(&self, folder: &str, extension: &str) -> File {
        let path = self.state_path(folder, extension);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        let file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(path)
            .unwrap();
        file.lock().unwrap();
        file
    }

    fn diagnostic(&self) -> Option<Value> {
        fs::read(self.state_path("last-turn", "diagnostic.json"))
            .ok()
            .map(|bytes| serde_json::from_slice(&bytes).unwrap())
    }

    fn save_state(&self, value: &Value) {
        fs::write(self.state_path("last-turn", "json"), value.to_string()).unwrap();
    }

    fn state(&self) -> Value {
        serde_json::from_slice(&fs::read(self.state_path("last-turn", "json")).unwrap()).unwrap()
    }

    fn snapshot(&self) -> Vec<Vec<u8>> {
        vec![
            self.git(&["rev-parse", "HEAD"]),
            self.git(&["symbolic-ref", "HEAD"]),
            self.git(&["show-ref"]),
            self.git(&["status", "--porcelain=v2", "--untracked-files=all"]),
            fs::read(self.repo.join(".git/index")).unwrap(),
        ]
    }

    fn complete_a_start_b(&self) -> Value {
        self.hook("prompt", Some("A"));
        self.edit("A changes\n");
        self.hook("idle", Some("A"));
        self.hook("prompt", Some("B"));
        self.edit("B changes\n");
        self.latest()
    }

    fn timeout(&self, host: &str, session: &str, event: &str, id: Option<&str>) {
        let output = self.event(host, session, event, id);
        assert!(!output.status.success());
        assert!(String::from_utf8_lossy(&output.stderr).contains("capture admission failed"));
    }

    fn pause_snapshot(&mut self) -> SnapshotPause {
        let bin = self.temp.path().join("bin");
        fs::create_dir(&bin).unwrap();
        let real_git = std::env::split_paths(&std::env::var_os("PATH").unwrap())
            .map(|path| path.join("git"))
            .find(|path| path.is_file())
            .unwrap();
        let pause = SnapshotPause {
            entered: self.temp.path().join("entered"),
            release: self.temp.path().join("release"),
        };
        let shim = bin.join("git");
        fs::write(&shim, "#!/bin/sh\ncase \" $* \" in\n*' hash-object '*)\n if [ ! -e \"$CAPTURE_MARKER\" ]; then\n  touch \"$CAPTURE_MARKER\"\n  n=0\n  while [ ! -e \"$CAPTURE_RELEASE\" ] && [ \"$n\" -lt 1000 ]; do sleep 0.01; n=$((n+1)); done\n fi;;\nesac\nexec \"$REAL_GIT\" \"$@\"\n").unwrap();
        fs::set_permissions(&shim, fs::Permissions::from_mode(0o700)).unwrap();
        self.set("REAL_GIT", real_git);
        self.set("CAPTURE_MARKER", pause.entered.as_os_str());
        self.set("CAPTURE_RELEASE", pause.release.as_os_str());
        let mut paths = vec![bin];
        paths.extend(std::env::split_paths(&std::env::var_os("PATH").unwrap()));
        self.set("PATH", std::env::join_paths(paths).unwrap());
        pause
    }
}

#[test]
fn duplicate_stop_preserves_reviewed_bytes_and_deadline() {
    let mut f = Fixture::new();
    f.set("TESSERA_LAST_TURN_GRACE_MS", "60000");
    f.hook("prompt", Some("one"));
    f.edit("reviewed\n");
    f.hook("idle", Some("one"));
    let old = f.latest();
    let bytes = Fixture::patch(&old);
    f.edit("after idle\n");
    f.hook("idle", Some("one"));
    assert_eq!(Fixture::patch(&old), bytes);
    checked(f.call(&["turn", "reference", old["id"].as_str().unwrap()], None));
    for id in [Some("one"), None] {
        f.hook("idle", id);
        assert_eq!(f.latest()["stopped_at"], old["stopped_at"]);
        assert_eq!(Fixture::patch(&old), bytes);
    }
    f.hook("interrupt", Some("one"));
    assert_eq!(Fixture::patch(&old), bytes);
}

#[test]
fn comparison_uses_retained_ends_not_live_files_or_patch_text() {
    let f = Fixture::new();
    f.hook("prompt", Some("one"));
    f.edit("first\n");
    f.hook("idle", Some("one"));
    let first = f.latest();
    let a = first["snapshot"].as_str().unwrap();
    fs::write(f.repo.join("between turns.txt"), "external\n").unwrap();
    f.hook("prompt", Some("two"));
    assert!(f.current()["current"]["snapshot"].is_null());
    f.edit("second\n");
    fs::write(f.repo.join("binary"), [0, 1, 2]).unwrap();
    f.hook("idle", Some("two"));
    let second = f.latest();
    let b = second["snapshot"].as_str().unwrap();
    f.edit("live only\n");
    let before = f.snapshot();
    let state = f.state();
    let compare = |x, y| f.call(&["turn", "compare", x, y], None);
    let result = parsed(compare(a, b));
    let files = result["files"].as_array().unwrap();
    assert_eq!(files.len(), 3);
    assert_eq!(files[0]["path"], "between turns.txt");
    assert!(files[0]["patch"].as_str().unwrap().contains("+external"));
    assert!(files[1]["additions"].is_null());
    assert!(
        files[2]["patch"]
            .as_str()
            .unwrap()
            .contains("-first\n+second")
    );
    assert!(!result.to_string().contains("live only"));
    for (x, y) in [(a, a), (b, a), ("stale", b)] {
        assert!(!compare(x, y).status.success());
    }
    assert_eq!(before, f.snapshot());
    assert_eq!(state, f.state());
    f.hook("prompt", Some("three"));
    f.hook("idle", Some("three"));
    let third = f.latest();
    f.hook("prompt", Some("four"));
    f.hook("idle", Some("four"));
    let fourth = f.latest();
    assert_eq!(
        parsed(compare(
            third["snapshot"].as_str().unwrap(),
            fourth["snapshot"].as_str().unwrap()
        ))["files"],
        json!([])
    );
    let mut pruned = f.state();
    pruned["iterations"].as_array_mut().unwrap().remove(0);
    f.save_state(&pruned);
    assert!(!compare(a, b).status.success());
}

#[test]
fn referenced_patch_survives_error_clear_and_reassignment() {
    for ending in ["failed", "clear", "bind"] {
        let mut f = Fixture::new();
        f.set("TESSERA_LAST_TURN_GRACE_MS", "60000");
        f.hook("prompt", Some("one"));
        f.edit("reviewed\n");
        f.hook("idle", Some("one"));
        let old = f.latest();
        let bytes = Fixture::patch(&old);
        checked(f.call(&["turn", "reference", old["id"].as_str().unwrap()], None));
        f.edit("after idle\n");
        match ending {
            "failed" => f.hook("failed", Some("one")),
            "clear" => {
                checked(f.agent(&["--clear"]));
            }
            _ => f.bind("codex", "replacement"),
        }
        assert_eq!(
            f.latest()["status"],
            if ending == "failed" {
                "failed"
            } else {
                "incomplete"
            }
        );
        assert_eq!(Fixture::patch(&old), bytes);
    }
}

#[test]
fn stale_terminal_events_cannot_close_newer_execution_or_steering() {
    let f = Fixture::new();
    let b = f.complete_a_start_b();
    for event in ["stop", "idle", "interrupt", "end", "failed", "error"] {
        f.hook(event, Some("A"));
        assert_eq!(f.current()["current"]["id"], b["id"]);
    }
    f.hook("prompt", Some("C"));
    f.hook("idle", Some("B"));
    assert_eq!(f.current()["current"]["id"], b["id"]);
    f.edit("C changes\n");
    f.hook("idle", Some("C"));
    assert_eq!(f.latest()["status"], "completed");
    let patch = String::from_utf8(Fixture::patch(&f.latest())).unwrap();
    assert!(patch.contains("-A changes") && patch.contains("+C changes"));
}

#[test]
fn capture_excludes_assignment_mutations_and_waiting_hook_revalidates() {
    for args in [vec!["--clear"], vec!["--bind", "codex", "replacement"]] {
        let mut f = Fixture::new();
        f.set("TESSERA_LAST_TURN_LOCK_WAIT_MS", "5000");
        let lock = f.lock("last-turn", "lock");
        let mut hook = f.spawn(
            &["turn", "hook", "codex"],
            Some(f.payload("prompt", "thread-1", Some("A"))),
        );
        thread::sleep(Duration::from_millis(100));
        assert!(hook.is_running());
        assert!(!f.agent(&args).status.success());
        drop(lock);
        checked(hook.wait());
        assert_eq!(f.latest()["status"], "running");
        checked(f.agent(&args));
        assert_eq!(f.latest()["status"], "incomplete");
        let count = f.current()["count"].clone();
        f.hook("prompt", Some("old-session"));
        assert_eq!(f.current()["count"], count);
        assert_eq!(
            f.current()["last_ignored"]["reason"],
            if args[0] == "--clear" {
                "not-assigned"
            } else {
                "session-mismatch"
            }
        );
    }
}

#[test]
fn delivery_lock_allows_idless_hooks_and_reads_but_excludes_bind_clear() {
    let f = Fixture::new();
    f.bind("opencode", "ses_one");
    let _delivery = f.lock("bindings", "lock");
    for args in [vec!["--clear"], vec!["--bind", "codex", "replacement"]] {
        assert!(!f.agent(&args).status.success());
    }
    checked(f.event("opencode", "ses_one", "prompt", None));
    assert_eq!(f.latest()["status"], "running");
    f.edit("during delivery\n");
    checked(f.event("opencode", "ses_one", "idle", None));
    let state = f.current();
    assert_eq!(state["latest"]["status"], "completed");
    assert!(state["last_ignored"].is_null());
    assert_eq!(
        parsed(f.call(&["turn", "list", "--json"], None))["iterations"][0]["id"],
        state["latest"]["id"]
    );
    assert!(
        String::from_utf8(Fixture::patch(&state["latest"]))
            .unwrap()
            .contains("during delivery")
    );
}

#[test]
fn idless_admission_failures_survive_idle_and_recover_only_with_new_baseline() {
    for event in ["prompt", "idle"] {
        let f = Fixture::new();
        f.bind("opencode", "ses_one");
        if event == "idle" {
            checked(f.event("opencode", "ses_one", "prompt", None));
        }
        let lock = f.lock("last-turn", "lock");
        f.timeout("opencode", "ses_one", event, None);
        drop(lock);
        checked(f.event("opencode", "ses_one", "idle", None));
        let state = f.current();
        assert_eq!(state["last_ignored"]["reason"], "capture-incomplete");
        assert_eq!(state["last_ignored"]["event"], event);
        assert!(state["current"].is_null());
        if event == "prompt" {
            assert_eq!(state["count"], 0);
        } else {
            assert_eq!(state["latest"]["status"], "incomplete");
        }
        checked(f.event("opencode", "ses_one", "prompt", None));
        assert!(f.current()["last_ignored"].is_null());
    }
}

#[test]
fn admission_failure_during_baseline_survives_snapshot_publication() {
    let mut f = Fixture::new();
    let pause = f.pause_snapshot();
    let process = f.spawn(
        &["turn", "hook", "codex"],
        Some(f.payload("prompt", "thread-1", None)),
    );
    pause.wait();
    f.timeout("codex", "thread-1", "idle", None);
    pause.release();
    checked(process.wait());
    assert_eq!(f.latest()["status"], "incomplete");
    assert_eq!(f.current()["last_ignored"]["reason"], "capture-incomplete");
}

#[test]
fn identified_idle_during_baseline_survives_pruned_event_in_either_order() {
    for stale_first in [false, true] {
        let mut f = Fixture::new();
        f.set("TESSERA_LAST_TURN_LIMIT", "1");
        f.hook("prompt", Some("X"));
        f.edit("X changes\n");
        f.hook("idle", Some("X"));
        f.hook("prompt", Some("A"));
        f.edit("A changes\n");
        f.set("TESSERA_LAST_TURN_GRACE_MS", "60000");
        f.hook("idle", Some("A"));
        assert_eq!(f.current()["count"], 1);
        assert_eq!(f.latest()["turn_id"], "A");
        assert_eq!(f.latest()["status"], "stopping");
        let before = f.snapshot();
        let pause = f.pause_snapshot();
        let process = f.spawn(
            &["turn", "hook", "codex"],
            Some(f.payload("prompt", "thread-1", Some("B"))),
        );
        pause.wait();
        let during = f.state();
        assert_eq!(during["admission"]["turn_id"], "B");
        assert_eq!(during["iterations"][0]["turn_id"], "A");
        assert_eq!(during["iterations"][0]["status"], "stopping");
        if stale_first {
            f.timeout("codex", "thread-1", "idle", Some("X"));
            assert!(f.diagnostic().is_none());
        }
        f.timeout("codex", "thread-1", "idle", Some("B"));
        let evidence = f.diagnostic().unwrap();
        assert_eq!(evidence["turn_id"], "B");
        if !stale_first {
            f.timeout("codex", "thread-1", "idle", Some("X"));
            assert_eq!(f.diagnostic().unwrap(), evidence);
        }
        pause.release();
        checked(process.wait());
        assert_eq!(f.snapshot(), before);
        assert_eq!(f.latest()["turn_id"], "B");
        assert_eq!(f.latest()["status"], "incomplete");
        assert!(f.state().get("admission").is_none());
        f.edit("B work after the missed idle\n");
        f.hook("prompt", Some("D"));
        f.edit("D work\n");
        f.hook("idle", Some("D"));
        f.set("TESSERA_LAST_TURN_GRACE_MS", "0");
        assert_eq!(f.latest()["status"], "completed");
        assert_eq!(f.latest()["turn_ids"], json!(["D"]));
        let patch = String::from_utf8(Fixture::patch(&f.latest())).unwrap();
        assert!(patch.contains("-B work after the missed idle"));
        assert!(patch.contains("+D work"));
        assert!(!patch.contains("-A changes"));
    }
}

#[test]
fn killed_baseline_recovers_incomplete_and_preserves_prior_referenced_patch() {
    for prior_review in [false, true] {
        let mut f = Fixture::new();
        let old = if prior_review {
            f.set("TESSERA_LAST_TURN_GRACE_MS", "60000");
            f.hook("prompt", Some("A"));
            f.edit("reviewed A\n");
            f.hook("idle", Some("A"));
            let old = f.latest();
            checked(f.call(&["turn", "reference", old["id"].as_str().unwrap()], None));
            Some((old.clone(), Fixture::patch(&old)))
        } else {
            None
        };
        let before = f.snapshot();
        let pause = f.pause_snapshot();
        let mut process = f.spawn(
            &["turn", "hook", "codex"],
            Some(f.payload("prompt", "thread-1", Some("B"))),
        );
        pause.wait();
        assert_eq!(f.state()["admission"]["turn_id"], "B");
        process.0.as_mut().unwrap().kill().unwrap();
        pause.release();
        assert!(!process.wait().status.success());
        assert_eq!(f.snapshot(), before);
        let recovered = f.latest();
        assert_eq!(recovered["turn_id"], "B");
        assert_eq!(recovered["status"], "incomplete");
        assert_eq!(recovered["boundary"], "missing-baseline");
        assert!(recovered["patch"].is_null());
        assert!(f.state().get("admission").is_none());
        if let Some((old, patch)) = old {
            assert_eq!(Fixture::patch(&old), patch);
        }
        f.hook("prompt", Some("D"));
        f.edit("after crash\n");
        f.hook("idle", Some("D"));
        f.set("TESSERA_LAST_TURN_GRACE_MS", "0");
        assert_eq!(f.latest()["status"], "completed");
        assert_eq!(f.latest()["turn_ids"], json!(["D"]));
    }
}

#[test]
fn admission_and_result_storage_failures_never_publish_a_completed_baseline() {
    for fail_at_admission in [true, false] {
        let mut f = Fixture::new();
        f.hook("prompt", Some("A"));
        f.hook("idle", Some("A"));
        let state_file = f.state_path("last-turn", "json");
        let old = fs::read(&state_file).unwrap();
        let pause = f.pause_snapshot();
        if fail_at_admission {
            let guard = ReadOnlyDirectory::new(state_file.parent().unwrap());
            let result = f.event("codex", "thread-1", "prompt", Some("B"));
            drop(guard);
            assert!(!result.status.success());
            assert!(
                !pause.entered.exists(),
                "snapshot ran without durable admission"
            );
            assert_eq!(fs::read(&state_file).unwrap(), old);
        } else {
            let process = f.spawn(
                &["turn", "hook", "codex"],
                Some(f.payload("prompt", "thread-1", Some("B"))),
            );
            pause.wait();
            let guard = ReadOnlyDirectory::new(state_file.parent().unwrap());
            pause.release();
            let result = process.wait();
            drop(guard);
            assert!(!result.status.success());
            assert_eq!(f.state()["admission"]["turn_id"], "B");
            assert_eq!(f.latest()["turn_id"], "B");
            assert_eq!(f.latest()["status"], "incomplete");
            assert!(f.latest()["patch"].is_null());
            assert!(f.state().get("admission").is_none());
        }
    }
}

#[test]
fn all_steering_ids_are_duplicates_after_idle_at_retention_one() {
    for grace in ["0", "60000"] {
        let mut f = Fixture::new();
        f.set("TESSERA_LAST_TURN_LIMIT", "1");
        f.set("TESSERA_LAST_TURN_GRACE_MS", grace);
        f.hook("prompt", Some("A"));
        f.edit("A changes\n");
        f.hook("prompt", Some("B"));
        f.edit("B changes\n");
        f.hook("idle", Some("B"));
        let original = f.latest();
        let patch = Fixture::patch(&original);
        assert_eq!(original["turn_ids"], json!(["A", "B"]));
        f.hook("idle", Some("A"));
        f.set("TESSERA_LAST_TURN_GRACE_MS", "0");
        assert_eq!(f.latest()["status"], "completed");
        for id in ["A", "B"] {
            f.hook("idle", Some(id));
        }
        assert_eq!(f.current()["count"], 1);
        assert_eq!(f.latest()["id"], original["id"]);
        assert_eq!(Fixture::patch(&original), patch);
    }
}

#[test]
fn legacy_single_ids_and_terminal_only_ids_remain_deduplicated() {
    let f = Fixture::new();
    f.hook("prompt", Some("legacy"));
    let mut state = f.state();
    state["iterations"][0]
        .as_object_mut()
        .unwrap()
        .remove("turn_ids");
    f.save_state(&state);
    f.hook("prompt", Some("new"));
    f.hook("idle", Some("new"));
    f.hook("idle", Some("legacy"));
    assert_eq!(f.current()["count"], 1);
    assert_eq!(f.latest()["turn_ids"], json!(["legacy", "new"]));
    let mut state = f.state();
    state["iterations"][0]
        .as_object_mut()
        .unwrap()
        .remove("turn_ids");
    f.save_state(&state);
    f.hook("idle", Some("new"));
    assert_eq!(f.current()["count"], 1);
    f.hook("prompt", None);
    f.hook("idle", Some("terminal-only"));
    let original = f.latest();
    f.hook("idle", Some("terminal-only"));
    assert_eq!(f.latest()["id"], original["id"]);
    assert_eq!(f.latest()["turn_ids"], json!(["terminal-only"]));
}

#[test]
fn note_add_validates_and_pins_actual_iteration_against_retention() {
    let mut f = Fixture::new();
    f.set("TESSERA_LAST_TURN_LIMIT", "1");
    f.hook("prompt", Some("one"));
    f.edit("changed\n");
    f.hook("idle", Some("one"));
    let iteration = f.latest();
    let patch = String::from_utf8(Fixture::patch(&iteration)).unwrap();
    let line = patch.lines().position(|line| line == "+changed").unwrap() + 1;
    let revision = json!({
        "kind": "last-turn", "label": "Last Turn",
        "left": {"source": "patch", "patch": iteration["patch"]},
        "right": {"source": "patch", "patch": iteration["patch"]},
        "iteration": iteration["id"],
    });
    let input = json!({
        "path": "file.txt", "side": "new", "line_start": line, "line_end": line,
        "excerpt": "+changed", "text": "Keep this context", "revision": revision,
    });
    for (key, value) in [
        ("iteration", json!("unknown")),
        ("iteration", Value::Null),
        (
            "right",
            json!({"source": "patch", "patch": f.temp.path().join("wrong.patch")}),
        ),
        ("right", json!({"source": "working"})),
    ] {
        let mut invalid = input.clone();
        invalid["revision"][key] = value;
        assert!(
            !f.call(
                &["native-feedback", "/bin/false", "notes", "add"],
                Some(invalid)
            )
            .status
            .success()
        );
    }
    assert!(
        parsed(f.call(
            &["native-feedback", "/bin/false", "notes", "list", "--json"],
            None
        ))["drafts"]
            .as_array()
            .unwrap()
            .is_empty()
    );
    let before = f.snapshot();
    let draft = parsed(f.call(
        &["native-feedback", "/bin/false", "notes", "add"],
        Some(input),
    ));
    assert_eq!(draft["draft"]["revision"], revision);
    assert_eq!(f.snapshot(), before);
    assert!(f.latest()["referenced"].as_bool().unwrap());
    f.hook("prompt", Some("two"));
    f.edit("later\n");
    f.hook("idle", Some("two"));
    assert_eq!(f.current()["count"], 2);
    assert_eq!(
        String::from_utf8(Fixture::patch(&iteration)).unwrap(),
        patch
    );
}

#[test]
fn dirty_submodules_are_incomplete_and_capture_preserves_real_git_state() {
    for kind in ["checkout", "tracked", "untracked"] {
        let f = Fixture::new();
        let source = f.temp.path().join("sub-source");
        f.git(&[
            "clone",
            "-q",
            f.repo.to_str().unwrap(),
            source.to_str().unwrap(),
        ]);
        f.git(&["submodule", "add", source.to_str().unwrap(), "sub"]);
        f.git(&["commit", "-qam", "submodule fixture"]);
        let sub = f.repo.join("sub");
        f.hook("prompt", Some(kind));
        fs::write(
            sub.join(if kind == "untracked" {
                "new.txt"
            } else {
                "file.txt"
            }),
            "sub change\n",
        )
        .unwrap();
        if kind == "checkout" {
            f.git_at(&sub, &["commit", "-qam", "checkout fixture"]);
        }
        let before = f.snapshot();
        let sub_before = f.git_at(&sub, &["status", "--porcelain=v2"]);
        f.hook("idle", Some(kind));
        assert_eq!(f.latest()["status"], "incomplete");
        assert!(f.latest()["error"].as_str().unwrap().contains("submodule"));
        assert_eq!(f.snapshot(), before);
        assert_eq!(f.git_at(&sub, &["status", "--porcelain=v2"]), sub_before);
    }
}

#[test]
fn delayed_a_admission_failure_never_marks_running_b_incomplete() {
    for event in ["idle", "stop", "interrupt", "failed", "error", "end"] {
        let f = Fixture::new();
        let b = f.complete_a_start_b();
        let lock = f.lock("last-turn", "lock");
        f.timeout("codex", "thread-1", event, Some("A"));
        drop(lock);
        assert!(f.diagnostic().is_none());
        assert_eq!(f.current()["current"]["id"], b["id"]);
        f.hook("idle", Some("B"));
        assert_eq!(f.latest()["status"], "completed");
        assert!(
            String::from_utf8(Fixture::patch(&f.latest()))
                .unwrap()
                .contains("+B changes")
        );
    }
}

#[test]
fn relevant_missed_idle_survives_foreign_and_stale_timeout_publication() {
    let f = Fixture::new();
    let b = f.complete_a_start_b();
    let lock = f.lock("last-turn", "lock");
    f.timeout("codex", "thread-1", "idle", Some("B"));
    let evidence = f.diagnostic().unwrap();
    assert_eq!(evidence["harness"], "codex");
    assert_eq!(evidence["turn_id"], "B");
    for (host, session, id) in [
        ("codex", "unassigned", "B"),
        ("opencode", "thread-1", "B"),
        ("codex", "thread-1", "A"),
        ("codex", "thread-1", "unknown-stale"),
    ] {
        f.timeout(host, session, "idle", Some(id));
        assert_eq!(f.diagnostic().unwrap(), evidence);
    }
    drop(lock);
    f.hook("prompt", Some("C"));
    f.edit("C changes\n");
    f.hook("idle", Some("C"));
    let current = f.current();
    let old = current["iterations"]
        .as_array()
        .unwrap()
        .iter()
        .find(|turn| turn["id"] == b["id"])
        .unwrap();
    assert_eq!(old["status"], "incomplete");
    assert_eq!(current["latest"]["status"], "completed");
    let patch = String::from_utf8(Fixture::patch(&current["latest"])).unwrap();
    assert!(patch.contains("-B changes") && patch.contains("+C changes"));
    assert!(!patch.contains("-A changes"));
}

#[test]
fn foreign_timeout_cannot_publish_even_with_same_session_id() {
    for (host, session) in [("opencode", "thread-1"), ("codex", "unassigned")] {
        let f = Fixture::new();
        f.hook("prompt", Some("B"));
        let lock = f.lock("last-turn", "lock");
        f.timeout(host, session, "idle", Some("B"));
        drop(lock);
        assert!(f.diagnostic().is_none());
        assert_eq!(f.latest()["status"], "running");
        f.hook("idle", Some("B"));
        assert_eq!(f.latest()["status"], "completed");
    }
}

#[test]
fn persisted_failure_consumption_checks_execution_host_and_current_assignment() {
    for mismatch in ["execution", "harness", "assignment"] {
        let f = Fixture::new();
        let b = f.complete_a_start_b();
        let lock = f.lock("last-turn", "lock");
        f.timeout("codex", "thread-1", "idle", Some("B"));
        drop(lock);
        let mut evidence = f.diagnostic().unwrap();
        match mismatch {
            "execution" => evidence["turn_id"] = json!("A"),
            "harness" => evidence["harness"] = json!("opencode"),
            _ => evidence["assigned"]["session"] = json!("previous"),
        }
        fs::write(
            f.state_path("last-turn", "diagnostic.json"),
            evidence.to_string(),
        )
        .unwrap();
        assert_eq!(f.current()["current"]["id"], b["id"]);
        f.hook("idle", Some("B"));
        assert_eq!(f.latest()["status"], "completed");
    }
}

#[test]
fn legacy_diagnostics_are_session_scoped_only_with_matching_saved_assignment() {
    for saved_session in [Some("thread-1"), Some("foreign"), None] {
        let f = Fixture::new();
        f.hook("prompt", Some("B"));
        let lock = f.lock("last-turn", "lock");
        f.timeout("codex", "thread-1", "idle", None);
        drop(lock);
        let mut evidence = f.diagnostic().unwrap();
        evidence.as_object_mut().unwrap().remove("harness");
        evidence.as_object_mut().unwrap().remove("turn_id");
        if let Some(session) = saved_session {
            evidence["assigned"]["session"] = json!(session);
        } else {
            evidence["assigned"] = Value::Null;
        }
        fs::write(
            f.state_path("last-turn", "diagnostic.json"),
            evidence.to_string(),
        )
        .unwrap();
        assert_eq!(
            f.latest()["status"],
            if saved_session == Some("thread-1") {
                "incomplete"
            } else {
                "running"
            }
        );
    }
}

#[test]
fn diagnostic_publication_serializes_with_reassignment_and_same_target_rebind() {
    let f = Fixture::new();
    f.hook("prompt", Some("B"));
    let capture = f.lock("last-turn", "lock");
    let diagnostic = f.lock("last-turn", "diagnostic.lock");
    let mut timeout = f.spawn(
        &["turn", "hook", "codex"],
        Some(f.payload("idle", "thread-1", Some("B"))),
    );
    thread::sleep(Duration::from_millis(100));
    assert!(timeout.is_running());
    drop(capture);
    let mut bind = f.spawn(
        &[
            "native-feedback",
            "/bin/false",
            "agent",
            "--bind",
            "opencode",
            "thread-1",
        ],
        None,
    );
    thread::sleep(Duration::from_millis(100));
    assert!(bind.is_running());
    drop(diagnostic);
    assert!(!timeout.wait().status.success());
    checked(bind.wait());
    assert!(f.diagnostic().is_none());
    checked(f.event("opencode", "thread-1", "prompt", Some("new")));
    assert_eq!(f.latest()["status"], "running");
    let capture = f.lock("last-turn", "lock");
    f.timeout("opencode", "thread-1", "idle", Some("new"));
    drop(capture);
    let evidence = f.diagnostic();
    f.bind("opencode", "thread-1");
    assert_eq!(f.diagnostic(), evidence);
    assert_eq!(f.latest()["status"], "incomplete");
}
