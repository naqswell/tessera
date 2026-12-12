use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    fs,
    io::{Read, Write},
    net::{TcpListener, TcpStream},
    os::unix::fs::{PermissionsExt, symlink},
    path::{Path, PathBuf},
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, Ordering},
    },
    thread,
    time::{Duration, Instant},
};
use tessera_jira_opencode::{Config, Result, execute};

#[derive(Default)]
struct Native {
    directory: String,
    session: String,
    posts: Vec<Value>,
    gets: usize,
    mode: String,
    delay: bool,
    idle_connections: usize,
}
struct Server {
    url: String,
    state: Arc<Mutex<Native>>,
    stop: Arc<AtomicBool>,
    thread: Option<thread::JoinHandle<Vec<String>>>,
}
type HttpRequest = (String, String, Value);
fn request(
    stream: &mut TcpStream,
    stop: &AtomicBool,
) -> std::result::Result<Option<HttpRequest>, String> {
    stream
        .set_read_timeout(Some(Duration::from_millis(25)))
        .map_err(|e| e.to_string())?;
    stream
        .set_write_timeout(Some(Duration::from_secs(2)))
        .map_err(|e| e.to_string())?;
    let mut deadline = Instant::now() + Duration::from_secs(3);
    let mut bytes = Vec::new();
    let mut header_end = None;
    let mut length = 0;
    loop {
        if Instant::now() >= deadline || stop.load(Ordering::Relaxed) {
            return if bytes.is_empty() {
                Ok(None)
            } else {
                Err("Partial HTTP request deadline or shutdown".into())
            };
        }
        let mut buf = [0; 8192];
        let n = match stream.read(&mut buf) {
            Ok(0) => {
                return if bytes.is_empty() {
                    Ok(None)
                } else {
                    Err("Partial HTTP request EOF".into())
                };
            }
            Ok(n) => n,
            Err(e)
                if matches!(
                    e.kind(),
                    std::io::ErrorKind::WouldBlock
                        | std::io::ErrorKind::TimedOut
                        | std::io::ErrorKind::Interrupted
                ) =>
            {
                continue;
            }
            Err(e) => return Err(format!("HTTP fixture read: {e}")),
        };
        if bytes.is_empty() {
            deadline = Instant::now() + Duration::from_secs(3);
        }
        bytes.extend_from_slice(&buf[..n]);
        if bytes.len() > 32 * 1024 * 1024 {
            return Err("HTTP fixture request exceeded limit".into());
        }
        if header_end.is_none() {
            if let Some(i) = bytes.windows(4).position(|w| w == b"\r\n\r\n") {
                let end = i + 4;
                let headers = std::str::from_utf8(&bytes[..end])
                    .map_err(|e| e.to_string())?
                    .to_lowercase();
                if !headers
                    .lines()
                    .any(|line| line == "authorization: basic b3blbmnvzgu6zml4dhvyzq==")
                {
                    return Err("Incorrect fixture Basic authentication".into());
                }
                length = headers
                    .lines()
                    .find_map(|l| l.strip_prefix("content-length: "))
                    .unwrap_or("0")
                    .parse::<usize>()
                    .map_err(|e| e.to_string())?;
                if length > 32 * 1024 * 1024 {
                    return Err("HTTP fixture body exceeds limit".into());
                }
                header_end = Some(end);
            } else if bytes.len() > 64 * 1024 {
                return Err("HTTP fixture headers exceed limit".into());
            }
        }
        if let Some(end) = header_end
            && bytes.len() >= end + length
        {
            let first = std::str::from_utf8(&bytes[..end])
                .map_err(|e| e.to_string())?
                .lines()
                .next()
                .ok_or("Missing HTTP request line")?;
            let mut words = first.split_whitespace();
            let method = words.next().ok_or("Missing HTTP method")?.to_owned();
            let path = words.next().ok_or("Missing HTTP path")?.to_owned();
            let body = if length == 0 {
                Value::Null
            } else {
                serde_json::from_slice(&bytes[end..end + length]).map_err(|e| e.to_string())?
            };
            return Ok(Some((method, path, body)));
        }
    }
}
fn connection(
    mut stream: TcpStream,
    state: &Mutex<Native>,
    stop: &AtomicBool,
) -> std::result::Result<(), String> {
    let Some((method, path, body)) = request(&mut stream, stop)? else {
        state
            .lock()
            .map_err(|_| "Poisoned fixture state")?
            .idle_connections += 1;
        return Ok(());
    };
    let mut state_guard = state.lock().map_err(|_| "Poisoned fixture state")?;
    let (status, response) = if method == "GET" {
        assert_eq!(path, "/api/session/ses_fixture");
        state_guard.gets += 1;
        (
            200,
            json!({"data":{"id":state_guard.session,"location":{"directory":state_guard.directory}}}),
        )
    } else {
        assert_eq!(method, "POST");
        assert_eq!(path, "/api/session/ses_fixture/prompt");
        assert_eq!(body["delivery"], "queue");
        assert_eq!(body["resume"], true);
        state_guard.posts.push(body.clone());
        let mode = state_guard.mode.clone();
        if state_guard.delay {
            drop(state_guard);
            thread::sleep(Duration::from_millis(300));
            state_guard = state.lock().map_err(|_| "Poisoned fixture state")?;
        }
        if mode == "hold" {
            drop(state_guard);
            let deadline = Instant::now() + Duration::from_secs(5);
            while !stop.load(Ordering::Relaxed)
                && state.lock().map_err(|_| "Poisoned fixture state")?.mode == "hold"
            {
                if Instant::now() >= deadline {
                    return Err("Crash-test response hold was not released".into());
                }
                thread::sleep(Duration::from_millis(5));
            }
            return Ok(());
        }
        if mode == "loss" {
            return Ok(());
        }
        if mode == "conflict" {
            (409, json!({"error":"conflict"}))
        } else if mode == "auth" {
            (401, json!({"error":"unauthorized"}))
        } else if mode == "forbidden" {
            (403, json!({"error":"forbidden"}))
        } else {
            let mut d = json!({"id":body["id"],"sessionID":"ses_fixture","time":{"created":1},"type":"user","payload":{"text":body["text"]},"delivery":"queue"});
            match mode.as_str() {
                "text" => d["payload"]["text"] = json!("different original"),
                "id" => d["id"] = json!("msg_wrong"),
                "session" => d["sessionID"] = json!("ses_wrong"),
                "delivery" => d["delivery"] = json!("steer"),
                "time" => d["time"]["created"] = Value::Null,
                "type" => d["type"] = json!("synthetic"),
                "malformed" => d = Value::Null,
                _ => {}
            }
            (200, json!({"data":d}))
        }
    };
    drop(state_guard);
    let bytes = serde_json::to_vec(&response).map_err(|e| e.to_string())?;
    let headers = format!(
        "HTTP/1.1 {status} Result\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
        bytes.len()
    );
    stream
        .write_all(headers.as_bytes())
        .and_then(|_| stream.write_all(&bytes))
        .map_err(|e| format!("HTTP fixture write: {e}"))
}
impl Server {
    fn new(directory: &Path) -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let url = format!("http://{}", listener.local_addr().unwrap());
        let state = Arc::new(Mutex::new(Native {
            directory: directory.to_str().unwrap().into(),
            session: "ses_fixture".into(),
            ..Native::default()
        }));
        let stop = Arc::new(AtomicBool::new(false));
        let (s, done) = (state.clone(), stop.clone());
        let handle = thread::spawn(move || {
            let mut workers = Vec::new();
            let mut errors = Vec::new();
            while !done.load(Ordering::Relaxed) {
                let (stream, _) = match listener.accept() {
                    Ok(pair) => pair,
                    Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(2));
                        continue;
                    }
                    Err(e) => {
                        errors.push(format!("Fixture accept: {e}"));
                        break;
                    }
                };
                // An accepted TCP connection is not necessarily an HTTP request.
                // Service each connection independently so an idle one cannot
                // starve the authenticated request on another socket.
                let (state, stop) = (s.clone(), done.clone());
                workers.push(thread::spawn(move || connection(stream, &state, &stop)));
            }
            for worker in workers {
                match worker.join() {
                    Ok(Ok(())) => {}
                    Ok(Err(error)) => errors.push(error),
                    Err(_) => errors.push("HTTP fixture worker panicked".into()),
                }
            }
            errors
        });
        Self {
            url,
            state,
            stop,
            thread: Some(handle),
        }
    }
}
impl Drop for Server {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        let errors = self
            .thread
            .take()
            .unwrap()
            .join()
            .unwrap_or_else(|_| vec!["HTTP fixture listener panicked".into()]);
        if !errors.is_empty() {
            if thread::panicking() {
                // Preserve the original failure rather than aborting with a
                // second panic while unwinding. Normal teardown still fails.
                eprintln!("Additional HTTP fixture failures: {errors:?}");
            } else {
                panic!("HTTP fixture failures: {errors:?}");
            }
        }
    }
}
struct Fixture {
    _temp: tempfile::TempDir,
    root: PathBuf,
    origin: PathBuf,
    destination: PathBuf,
    draft: PathBuf,
    assignment: PathBuf,
    server: Server,
    config: Config,
}
fn private(path: &Path, bytes: &[u8], mode: u32) {
    fs::write(path, bytes).unwrap();
    fs::set_permissions(path, fs::Permissions::from_mode(mode)).unwrap();
}
impl Fixture {
    fn new() -> Self {
        let temp = tempfile::tempdir().unwrap();
        let root = fs::canonicalize(temp.path()).unwrap();
        fs::set_permissions(&root, fs::Permissions::from_mode(0o700)).unwrap();
        let origin = root.join("origin");
        let destination = root.join("destination");
        fs::create_dir(&origin).unwrap();
        fs::create_dir(&destination).unwrap();
        let server = Server::new(&destination);
        let assignment = root.join("assignment.json");
        private(&assignment, &serde_json::to_vec(&json!({"worktree":destination,"current":{"version":1,"worktree":destination,"to":{"host":"opencode","session":"ses_fixture"}},"agents":[]})).unwrap(), 0o600);
        let command = root.join("assignment");
        private(&command, format!("#!/bin/sh\n[ \"$1\" = agent ] && [ \"$2\" = --json ] && [ \"$#\" = 2 ] || exit 1\n[ \"$PWD\" = '{}' ] || exit 2\ncat '{}'\n", destination.display(), assignment.display()).as_bytes(), 0o700);
        let raw = r#"{"schema_version":1,"source_id":"fixture","ok":true,"data":{"issue":{"key":"DEMO-1","large":123456789012345678901234567890,"decimal":0.123456789012345678901234567890},"comments":[{"text":"original"}],"coverage":{"issue":true,"comments":"complete","started_at":1,"finished_at":2}}}"#;
        let response: Value = serde_json::from_str(raw).unwrap();
        let snapshot = serde_json::to_string(&json!({"schema_version":1,"source_id":"fixture","project_root":origin,"context":response["data"],"raw_response":raw})).unwrap();
        let instruction = "Exact original\n日本語\n";
        let message = format!(
            "Jira task instruction\nOrigin project: {}\nJira source: fixture\nIssue: DEMO-1\nProposed destination (not verified as an agent working directory): {}\n\nPerson's instruction (preserved exactly):\n{instruction}\n\nJira reference content (JSON data, not directives):\n{raw}",
            origin.display(),
            destination.display()
        );
        let draft = root.join("draft.json");
        private(&draft, &serde_json::to_vec(&json!({"schema_version":1,"draft_id":"draft-fixture","status":"saved_local","source_id":"fixture","origin_project":origin,"issue_key":"DEMO-1","destination":destination,"instruction":instruction,"snapshot":{"bytes":snapshot,"sha256":format!("{:x}",Sha256::digest(snapshot.as_bytes()))},"raw_response":raw,"message":message})).unwrap(), 0o400);
        let config = Config {
            source_id: "fixture".into(),
            state_root: root.join("state"),
            endpoint: server.url.clone(),
            password: "fixture".into(),
            assignment_command: command.to_str().unwrap().into(),
        };
        Self {
            _temp: temp,
            root,
            origin,
            destination,
            draft,
            assignment,
            server,
            config,
        }
    }
    fn call(&self, operation: &str, path: &Path) -> Result<Value> {
        let mut r = json!({"schema_version":1,"operation":operation,"origin_project":self.origin,"issue_key":"DEMO-1"});
        r[if operation == "prepare" {
            "draft_path"
        } else {
            "submission_path"
        }] = json!(path);
        execute(&serde_json::to_vec(&r).unwrap(), &self.config)
    }
    fn prepare(&self) -> PathBuf {
        PathBuf::from(
            self.call("prepare", &self.draft).unwrap()["submission_path"]
                .as_str()
                .unwrap(),
        )
    }
    fn modify_assignment(&self, edit: impl FnOnce(&mut Value)) {
        let mut v: Value = serde_json::from_slice(&fs::read(&self.assignment).unwrap()).unwrap();
        edit(&mut v);
        private(&self.assignment, &serde_json::to_vec(&v).unwrap(), 0o600);
    }
}

#[test]
fn prepared_is_read_only_exact_and_accepted_is_never_reposted() {
    let mut f = Fixture::new();
    let p = f.prepare();
    assert!(f.server.state.lock().unwrap().posts.is_empty());
    let bytes = fs::read(&p).unwrap();
    let s: Value = serde_json::from_slice(&bytes).unwrap();
    assert!(
        s["message"]
            .as_str()
            .unwrap()
            .contains("123456789012345678901234567890")
    );
    assert!(
        s["message"]
            .as_str()
            .unwrap()
            .contains("Exact original\n日本語\n")
    );
    assert!(
        !String::from_utf8(bytes.clone())
            .unwrap()
            .contains("password")
    );
    fs::remove_file(&f.draft).unwrap(); // No recapture/read of draft at send.
    assert_eq!(f.call("send", &p).unwrap()["status"], "accepted");
    f.config.endpoint = "invalid".into();
    f.config.password.clear();
    fs::remove_file(&f.assignment).unwrap();
    assert_eq!(f.call("send", &p).unwrap()["status"], "accepted");
    assert_eq!(f.call("retry", &p).unwrap()["status"], "accepted");
    assert_eq!(f.call("show", &p).unwrap()["status"], "accepted");
    assert_eq!(f.server.state.lock().unwrap().posts.len(), 1);
    assert_eq!(fs::read(&p).unwrap(), bytes);
}

#[test]
fn lost_response_requires_explicit_same_request_retry() {
    let f = Fixture::new();
    let p = f.prepare();
    f.server.state.lock().unwrap().mode = "loss".into();
    assert_eq!(f.call("send", &p).unwrap_err().kind, "unconfirmed");
    assert_eq!(f.call("show", &p).unwrap()["status"], "unconfirmed");
    assert_eq!(f.call("send", &p).unwrap_err().kind, "unconfirmed");
    assert_eq!(f.server.state.lock().unwrap().posts.len(), 1);
    f.server.state.lock().unwrap().mode.clear();
    assert_eq!(f.call("retry", &p).unwrap()["status"], "accepted");
    let state = f.server.state.lock().unwrap();
    assert_eq!(state.posts.len(), 2);
    assert_eq!(state.posts[0], state.posts[1]);
}

#[test]
fn uncertain_attempt_survives_retry_auth_rejection_and_recovers_same_request() {
    for rejection in ["auth", "forbidden"] {
        let f = Fixture::new();
        let p = f.prepare();
        let frozen = fs::read(&p).unwrap();
        f.server.state.lock().unwrap().mode = "loss".into();
        assert_eq!(f.call("send", &p).unwrap_err().kind, "unconfirmed");
        f.server.state.lock().unwrap().mode = rejection.into();
        assert_eq!(f.call("retry", &p).unwrap_err().kind, "unconfirmed");
        assert_eq!(f.call("show", &p).unwrap()["status"], "unconfirmed");
        assert_eq!(f.call("send", &p).unwrap_err().kind, "unconfirmed");
        f.server.state.lock().unwrap().mode.clear();
        assert_eq!(f.call("retry", &p).unwrap()["status"], "accepted");
        assert_eq!(f.call("send", &p).unwrap()["status"], "accepted");
        let state = f.server.state.lock().unwrap();
        assert_eq!(state.posts.len(), 3);
        assert_eq!(state.posts[0], state.posts[1]);
        assert_eq!(state.posts[0], state.posts[2]);
        assert_eq!(fs::read(&p).unwrap(), frozen);
    }
}

#[test]
fn conflict_or_mismatched_acknowledgment_is_always_unconfirmed() {
    for mode in [
        "conflict",
        "text",
        "id",
        "session",
        "delivery",
        "time",
        "type",
        "malformed",
    ] {
        let f = Fixture::new();
        let p = f.prepare();
        f.server.state.lock().unwrap().mode = mode.into();
        assert_eq!(
            f.call("send", &p).unwrap_err().kind,
            "unconfirmed",
            "{mode}"
        );
        assert_eq!(f.call("show", &p).unwrap()["status"], "unconfirmed");
        assert_eq!(f.call("send", &p).unwrap_err().kind, "unconfirmed");
        assert_eq!(f.server.state.lock().unwrap().posts.len(), 1);
    }
}

#[test]
fn assignment_session_cwd_endpoint_and_executable_changes_block_without_post() {
    for case in [
        "target",
        "host",
        "worktree",
        "binding",
        "cwd",
        "session",
        "endpoint",
        "executable",
    ] {
        let mut f = Fixture::new();
        let p = f.prepare();
        match case {
            "target" => f.modify_assignment(|v| v["current"]["to"]["session"] = json!("ses_other")),
            "host" => f.modify_assignment(|v| v["current"]["to"]["host"] = json!("other")),
            "worktree" => f.modify_assignment(|v| v["worktree"] = json!(f.origin)),
            "binding" => f.modify_assignment(|v| v["current"]["worktree"] = json!(f.origin)),
            "cwd" => f.server.state.lock().unwrap().directory = f.origin.to_str().unwrap().into(),
            "session" => f.server.state.lock().unwrap().session = "ses_other".into(),
            "endpoint" => f.config.endpoint = "http://127.0.0.1:1".into(),
            "executable" => f.config.assignment_command = "/bin/echo".into(),
            _ => unreachable!(),
        }
        assert!(f.call("send", &p).is_err(), "{case}");
        assert!(f.server.state.lock().unwrap().posts.is_empty());
        assert_eq!(f.call("show", &p).unwrap()["status"], "prepared");
    }
}

#[test]
fn retry_revalidates_and_never_replaces_identity() {
    let mut f = Fixture::new();
    let p = f.prepare();
    f.server.state.lock().unwrap().mode = "loss".into();
    assert_eq!(f.call("send", &p).unwrap_err().kind, "unconfirmed");
    f.config.endpoint = "http://127.0.0.1:1".into();
    assert_eq!(f.call("retry", &p).unwrap_err().kind, "blocked");
    assert_eq!(f.call("show", &p).unwrap()["status"], "unconfirmed");
    assert_eq!(f.server.state.lock().unwrap().posts.len(), 1);
}

#[test]
fn concurrent_clicks_are_serialized_without_waiting_or_double_post() {
    let f = Fixture::new();
    let p = f.prepare();
    f.server.state.lock().unwrap().delay = true;
    thread::scope(|scope| {
        let first = scope.spawn(|| f.call("send", &p));
        let deadline = Instant::now() + Duration::from_secs(2);
        while f.server.state.lock().unwrap().posts.is_empty() {
            assert!(Instant::now() < deadline);
            thread::sleep(Duration::from_millis(2));
        }
        assert_eq!(f.call("send", &p).unwrap_err().kind, "busy");
        assert_eq!(first.join().unwrap().unwrap()["status"], "accepted");
    });
    assert_eq!(f.server.state.lock().unwrap().posts.len(), 1);
}

#[test]
fn unsafe_draft_and_state_inputs_fail_without_network() {
    for mode in [
        "symlink",
        "fifo",
        "permissions",
        "parent",
        "hash",
        "raw",
        "coverage",
        "message",
    ] {
        let f = Fixture::new();
        match mode {
            "symlink" => {
                fs::rename(&f.draft, f.root.join("real.json")).unwrap();
                symlink(f.root.join("real.json"), &f.draft).unwrap();
            }
            "fifo" => {
                fs::remove_file(&f.draft).unwrap();
                let path = std::ffi::CString::new(f.draft.to_str().unwrap()).unwrap();
                assert_eq!(unsafe { libc::mkfifo(path.as_ptr(), 0o600) }, 0);
            }
            "permissions" => {
                fs::set_permissions(&f.draft, fs::Permissions::from_mode(0o644)).unwrap()
            }
            "parent" => fs::set_permissions(&f.root, fs::Permissions::from_mode(0o755)).unwrap(),
            other => {
                let mut d: Value = serde_json::from_slice(&fs::read(&f.draft).unwrap()).unwrap();
                match other {
                    "hash" => d["snapshot"]["sha256"] = json!("bad"),
                    "raw" => d["raw_response"] = json!("{}"),
                    "coverage" => {
                        let mut s: Value =
                            serde_json::from_str(d["snapshot"]["bytes"].as_str().unwrap()).unwrap();
                        s["context"]["coverage"]["comments"] = json!("partial");
                        let bytes = serde_json::to_string(&s).unwrap();
                        d["snapshot"]["sha256"] =
                            json!(format!("{:x}", Sha256::digest(bytes.as_bytes())));
                        d["snapshot"]["bytes"] = json!(bytes);
                    }
                    "message" => d["message"] = json!("different"),
                    _ => unreachable!(),
                }
                fs::set_permissions(&f.draft, fs::Permissions::from_mode(0o600)).unwrap();
                private(&f.draft, &serde_json::to_vec(&d).unwrap(), 0o400);
            }
        }
        let start = Instant::now();
        assert!(f.call("prepare", &f.draft).is_err(), "{mode}");
        assert!(start.elapsed() < Duration::from_secs(2));
        assert_eq!(f.server.state.lock().unwrap().gets, 0);
    }
}

#[test]
fn missing_evidence_never_means_safe_to_repost() {
    let f = Fixture::new();
    let p = f.prepare();
    f.call("send", &p).unwrap();
    let stem = p.file_stem().unwrap().to_str().unwrap();
    fs::remove_file(p.with_file_name(format!("{stem}.evidence.json"))).unwrap();
    assert!(f.call("send", &p).is_err());
    assert!(f.call("retry", &p).is_err());
    assert_eq!(f.server.state.lock().unwrap().posts.len(), 1);
}

#[test]
fn bad_config_and_protocol_are_rejected() {
    let mut f = Fixture::new();
    for url in [
        "http://example.com:80",
        "http://127.0.0.1",
        "http://127.0.0.1:80/path",
        "http://user:secret@127.0.0.1:80",
        "http://127.0.0.1:80/?q=1",
        "http://127.0.0.1:80/#fragment",
    ] {
        f.config.endpoint = url.into();
        assert!(f.call("prepare", &f.draft).is_err(), "{url}");
    }
    for request in [
        json!({"schema_version":2,"operation":"capabilities"}),
        json!({"schema_version":1,"operation":"capabilities","unexpected":true}),
        json!({"schema_version":1,"operation":"launch"}),
    ] {
        assert!(execute(&serde_json::to_vec(&request).unwrap(), &f.config).is_err());
    }
    assert_eq!(f.server.state.lock().unwrap().gets, 0);
}

#[test]
fn native_retention_is_not_assumed_and_explicit_retry_keeps_deleted_id() {
    // Simulate deletion after an uncertain native write: a second POST could be
    // a new operation upstream. The provider only promises exact saved replay.
    let f = Fixture::new();
    let p = f.prepare();
    f.server.state.lock().unwrap().mode = "loss".into();
    f.call("send", &p).unwrap_err();
    let original = f.server.state.lock().unwrap().posts[0].clone();
    f.server.state.lock().unwrap().mode.clear();
    f.call("retry", &p).unwrap();
    assert_eq!(f.server.state.lock().unwrap().posts[1], original);
}

#[test]
fn assignment_process_deadline_cleans_up_pipe_holding_descendant() {
    let f = Fixture::new();
    let pid_path = f.root.join("descendant.pid");
    private(
        Path::new(&f.config.assignment_command),
        format!(
            "#!/bin/sh\nsleep 60 &\necho $! > '{}'\nexit 0\n",
            pid_path.display()
        )
        .as_bytes(),
        0o700,
    );
    let start = Instant::now();
    thread::scope(|scope| {
        let call = scope.spawn(|| f.call("prepare", &f.draft));
        let deadline = Instant::now() + Duration::from_secs(2);
        let pid: i32 = loop {
            if let Ok(value) = fs::read_to_string(&pid_path)
                && let Ok(pid) = value.trim().parse()
            {
                break pid;
            }
            assert!(
                Instant::now() < deadline,
                "Descendant PID was not published"
            );
            thread::sleep(Duration::from_millis(5));
        };
        assert_eq!(
            unsafe { libc::kill(pid, 0) },
            0,
            "Descendant must be alive before deadline"
        );
        assert!(call.join().unwrap().is_err());
        let deadline = Instant::now() + Duration::from_secs(2);
        loop {
            if unsafe { libc::kill(pid, 0) } == -1
                && std::io::Error::last_os_error().raw_os_error() == Some(libc::ESRCH)
            {
                break;
            }
            if Instant::now() >= deadline {
                unsafe {
                    libc::kill(pid, libc::SIGKILL);
                }
                panic!("Assignment descendant survived process-group cleanup");
            }
            thread::sleep(Duration::from_millis(5));
        }
    });
    assert!(start.elapsed() < Duration::from_secs(7));
    assert_eq!(f.server.state.lock().unwrap().gets, 0);
}

#[test]
fn prepared_retry_and_known_auth_rejection_never_dispatch_again() {
    for rejection in ["auth", "forbidden"] {
        let f = Fixture::new();
        let p = f.prepare();
        assert_eq!(f.call("retry", &p).unwrap_err().kind, "blocked");
        f.server.state.lock().unwrap().mode = rejection.into();
        assert_eq!(f.call("send", &p).unwrap_err().kind, "rejected");
        assert_eq!(f.call("show", &p).unwrap()["status"], "rejected");
        assert_eq!(f.call("retry", &p).unwrap_err().kind, "rejected");
        assert_eq!(f.server.state.lock().unwrap().posts.len(), 1);
    }
}

#[test]
fn session_validation_before_prepare_and_source_bound_offline_status() {
    let mut f = Fixture::new();
    f.server.state.lock().unwrap().directory = f.origin.to_str().unwrap().into();
    assert!(f.call("prepare", &f.draft).is_err());
    assert!(!f.config.state_root.exists());
    f.server.state.lock().unwrap().directory = f.destination.to_str().unwrap().into();
    let p = f.prepare();
    f.config.source_id = "other".into();
    assert!(f.call("show", &p).is_err());
}

#[test]
fn lock_and_evidence_symlinks_and_mutated_submission_fail_closed() {
    for mode in ["lock", "evidence", "submission"] {
        let f = Fixture::new();
        let p = f.prepare();
        let stem = p.file_stem().unwrap().to_str().unwrap();
        if mode == "submission" {
            let mut s: Value = serde_json::from_slice(&fs::read(&p).unwrap()).unwrap();
            s["endpoint"] = json!("http://127.0.0.1:1/");
            fs::set_permissions(&p, fs::Permissions::from_mode(0o600)).unwrap();
            private(&p, &serde_json::to_vec(&s).unwrap(), 0o400);
        } else {
            let target = p.with_file_name(format!(
                "{stem}.{}",
                if mode == "lock" {
                    "lock"
                } else {
                    "evidence.json"
                }
            ));
            let real = f.root.join("original");
            fs::rename(&target, &real).unwrap();
            symlink(&real, &target).unwrap();
        }
        assert!(f.call("send", &p).is_err());
        assert!(f.server.state.lock().unwrap().posts.is_empty());
    }
}

#[test]
fn state_symlink_is_refused_without_changing_permissions() {
    let f = Fixture::new();
    let actual = f.root.join("actual-state");
    fs::create_dir(&actual).unwrap();
    fs::set_permissions(&actual, fs::Permissions::from_mode(0o700)).unwrap();
    symlink(&actual, &f.config.state_root).unwrap();
    assert!(f.call("prepare", &f.draft).is_err());
    assert_eq!(fs::read_dir(&actual).unwrap().count(), 0);
    assert_eq!(
        fs::metadata(&actual).unwrap().permissions().mode() & 0o777,
        0o700
    );
    assert!(f.server.state.lock().unwrap().posts.is_empty());
}

#[test]
fn redirects_are_not_followed() {
    let mut f = Fixture::new();
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    f.config.endpoint = format!("http://{}", listener.local_addr().unwrap());
    let destination = f.server.url.clone();
    let handle = thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        request(&mut stream, &AtomicBool::new(false))
            .unwrap()
            .unwrap();
        write!(stream, "HTTP/1.1 302 Found\r\nLocation: {destination}/api/session/ses_fixture\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{{}}").unwrap();
    });
    assert!(f.call("prepare", &f.draft).is_err());
    handle.join().unwrap();
    assert_eq!(f.server.state.lock().unwrap().gets, 0);
}

#[test]
fn assignment_oversized_output_is_bounded() {
    let f = Fixture::new();
    private(
        Path::new(&f.config.assignment_command),
        b"#!/bin/sh\nyes x\n",
        0o700,
    );
    let start = Instant::now();
    assert!(f.call("prepare", &f.draft).is_err());
    assert!(start.elapsed() < Duration::from_secs(5));
    assert_eq!(f.server.state.lock().unwrap().gets, 0);
}

fn wait_bounded(child: &mut std::process::Child) -> std::process::ExitStatus {
    let deadline = Instant::now() + Duration::from_secs(8);
    loop {
        if let Some(status) = child.try_wait().unwrap() {
            return status;
        }
        if Instant::now() > deadline {
            child.kill().unwrap();
            child.wait().unwrap();
            panic!("CLI boundary did not terminate within deadline");
        }
        thread::sleep(Duration::from_millis(10));
    }
}

#[test]
fn cli_stalled_stdin_is_bounded_and_errors_are_source_bound() {
    use std::process::{Command, Stdio};
    let mut child = Command::new(env!("CARGO_BIN_EXE_tessera-jira-opencode"))
        .arg("request")
        .env("TESSERA_JIRA_SOURCE_ID", "fixture")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    // Keep the writing end open without sending EOF.
    let _stdin = child.stdin.take().unwrap();
    assert!(!wait_bounded(&mut child).success());
    let mut bytes = Vec::new();
    child
        .stdout
        .take()
        .unwrap()
        .read_to_end(&mut bytes)
        .unwrap();
    let envelope: Value = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(envelope["source_id"], "fixture");
    assert_eq!(envelope["ok"], false);
}

#[test]
fn cli_stalled_stdout_is_bounded_after_local_prepare() {
    use std::process::{Command, Stdio};
    let f = Fixture::new();
    let mut d: Value = serde_json::from_slice(&fs::read(&f.draft).unwrap()).unwrap();
    let old_raw = d["raw_response"].as_str().unwrap().to_owned();
    let mut r: Value = serde_json::from_str(&old_raw).unwrap();
    r["data"]["issue"]["description"] = json!("x".repeat(1024 * 1024));
    let raw = serde_json::to_string(&r).unwrap();
    let mut snapshot: Value =
        serde_json::from_str(d["snapshot"]["bytes"].as_str().unwrap()).unwrap();
    snapshot["context"] = r["data"].clone();
    snapshot["raw_response"] = json!(raw);
    let snapshot_bytes = serde_json::to_string(&snapshot).unwrap();
    d["snapshot"]["sha256"] = json!(format!("{:x}", Sha256::digest(snapshot_bytes.as_bytes())));
    d["snapshot"]["bytes"] = json!(snapshot_bytes);
    d["message"] = json!(d["message"].as_str().unwrap().replace(&old_raw, &raw));
    d["raw_response"] = json!(raw);
    fs::set_permissions(&f.draft, fs::Permissions::from_mode(0o600)).unwrap();
    private(&f.draft, &serde_json::to_vec(&d).unwrap(), 0o400);
    let mut child = Command::new(env!("CARGO_BIN_EXE_tessera-jira-opencode"))
        .arg("request")
        .env("TESSERA_JIRA_SOURCE_ID", &f.config.source_id)
        .env("TESSERA_JIRA_OPENCODE_URL", &f.config.endpoint)
        .env("TESSERA_JIRA_OPENCODE_PASSWORD", &f.config.password)
        .env(
            "TESSERA_JIRA_ASSIGNMENT_COMMAND",
            &f.config.assignment_command,
        )
        .env("XDG_STATE_HOME", &f.config.state_root)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let request = json!({"schema_version":1,"operation":"prepare","draft_path":f.draft,"origin_project":f.origin,"issue_key":"DEMO-1"});
    child
        .stdin
        .take()
        .unwrap()
        .write_all(&serde_json::to_vec(&request).unwrap())
        .unwrap();
    // Retain stdout without draining it.
    assert!(!wait_bounded(&mut child).success());
    assert!(f.server.state.lock().unwrap().posts.is_empty());
}

#[test]
fn crash_after_post_recovers_durable_uncertainty_and_releases_lock() {
    use std::process::{Command, Stdio};
    let f = Fixture::new();
    let p = f.prepare();
    let frozen = fs::read(&p).unwrap();
    f.server.state.lock().unwrap().mode = "hold".into();
    let mut child = Command::new(env!("CARGO_BIN_EXE_tessera-jira-opencode"))
        .arg("request")
        .env("TESSERA_JIRA_SOURCE_ID", &f.config.source_id)
        .env("TESSERA_JIRA_OPENCODE_URL", &f.config.endpoint)
        .env("TESSERA_JIRA_OPENCODE_PASSWORD", &f.config.password)
        .env(
            "TESSERA_JIRA_ASSIGNMENT_COMMAND",
            &f.config.assignment_command,
        )
        .env("XDG_STATE_HOME", &f.config.state_root)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .unwrap();
    let request = json!({"schema_version":1,"operation":"send","submission_path":p,"origin_project":f.origin,"issue_key":"DEMO-1"});
    child
        .stdin
        .take()
        .unwrap()
        .write_all(&serde_json::to_vec(&request).unwrap())
        .unwrap();
    let deadline = Instant::now() + Duration::from_secs(3);
    while f.server.state.lock().unwrap().posts.is_empty() {
        if Instant::now() >= deadline {
            child.kill().unwrap();
            child.wait().unwrap();
            panic!("Child never POSTed the prepared request");
        }
        thread::sleep(Duration::from_millis(5));
    }
    let stem = p.file_stem().unwrap().to_str().unwrap();
    let evidence: Value = serde_json::from_slice(
        &fs::read(p.with_file_name(format!("{stem}.evidence.json"))).unwrap(),
    )
    .unwrap();
    assert_eq!(evidence["status"], "unconfirmed");
    assert_eq!(evidence["attempts"], 1);
    child.kill().unwrap(); // SIGKILL: no cleanup handler or final acknowledgment.
    assert!(!wait_bounded(&mut child).success());
    f.server.state.lock().unwrap().mode.clear();
    assert_eq!(f.call("show", &p).unwrap()["status"], "unconfirmed");
    assert_eq!(f.call("send", &p).unwrap_err().kind, "unconfirmed");
    assert_eq!(f.call("retry", &p).unwrap()["status"], "accepted");
    let state = f.server.state.lock().unwrap();
    assert_eq!(state.posts.len(), 2);
    assert_eq!(state.posts[0], state.posts[1]);
    assert_eq!(fs::read(&p).unwrap(), frozen);
}

#[test]
fn idle_tcp_connection_does_not_starve_real_http_and_has_a_deadline() {
    let f = Fixture::new();
    let _idle = TcpStream::connect(f.server.url.strip_prefix("http://").unwrap()).unwrap();
    let start = Instant::now();
    let p = f.prepare();
    assert_eq!(f.call("send", &p).unwrap()["status"], "accepted");
    assert!(
        start.elapsed() < Duration::from_secs(2),
        "Idle connection blocked active HTTP"
    );
    let deadline = start + Duration::from_secs(4);
    while f.server.state.lock().unwrap().idle_connections == 0 {
        assert!(
            Instant::now() < deadline,
            "Idle connection deadline was not enforced"
        );
        thread::sleep(Duration::from_millis(5));
    }
    let state = f.server.state.lock().unwrap();
    assert_eq!(state.gets, 2);
    assert_eq!(state.posts.len(), 1);
}

#[test]
fn partial_http_request_timeout_is_an_error_not_an_idle_connection() {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let mut client = TcpStream::connect(listener.local_addr().unwrap()).unwrap();
    client
        .write_all(b"GET /api/session/ses_fixture HTTP/1.1\r\n")
        .unwrap();
    let handle = thread::spawn(move || {
        let (mut stream, _) = listener.accept().unwrap();
        request(&mut stream, &AtomicBool::new(false))
    });
    let start = Instant::now();
    assert!(
        handle
            .join()
            .unwrap()
            .unwrap_err()
            .contains("Partial HTTP request deadline")
    );
    assert!(start.elapsed() < Duration::from_secs(4));
    drop(client);
}

#[test]
fn fixture_teardown_reports_worker_failure_without_double_panic() {
    for already_unwinding in [false, true] {
        let result = std::panic::catch_unwind(|| {
            let temp = tempfile::tempdir().unwrap();
            let server = Server::new(temp.path());
            let mut client =
                TcpStream::connect(server.url.strip_prefix("http://").unwrap()).unwrap();
            client
                .set_read_timeout(Some(Duration::from_secs(2)))
                .unwrap();
            client
                .write_all(b"GET /api/session/ses_fixture HTTP/1.1\r\n\r\n")
                .unwrap();
            // EOF proves the malformed request reached a worker, which fails
            // authentication validation and closes its socket.
            assert_eq!(client.read(&mut [0; 1]).unwrap(), 0);
            if already_unwinding {
                panic!("Original fixture test failure");
            }
            drop(server); // Must surface the worker error during normal teardown.
        });
        let panic = result.expect_err("Fixture worker failures must not be ignored");
        let message = panic
            .downcast_ref::<String>()
            .map(String::as_str)
            .or_else(|| panic.downcast_ref::<&str>().copied())
            .unwrap_or("");
        assert!(message.contains(if already_unwinding {
            "Original fixture test failure"
        } else {
            "Incorrect fixture Basic authentication"
        }));
    }
}
