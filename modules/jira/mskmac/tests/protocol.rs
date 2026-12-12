use serde_json::{Value, json};
use std::{
    fs,
    io::Write,
    os::unix::fs::PermissionsExt,
    path::Path,
    process::{Command, Stdio},
};
use tempfile::TempDir;

fn fixtures() -> TempDir {
    let dir = tempfile::tempdir().unwrap();
    fs::create_dir(dir.path().join("issues")).unwrap();
    fs::create_dir(dir.path().join("comments")).unwrap();
    let issue = json!({"key":"DEMO-1","id":"1","fields":{"summary":"Example","customfield_123":{"raw":[1,true,null]},"description":{"type":"doc","content":[]}}});
    write_json(dir.path(), "issues/DEMO-1.json", &issue);
    write_json(
        dir.path(),
        "search.json",
        &json!({"startAt":0,"total":2,"issues":[issue,{"key":"DEMO-2","fields":{}}]}),
    );
    let comments: Vec<_> = (0..205)
        .map(|i| json!({"id":i.to_string(),"body":{"type":"doc","content":[]},"extra":i}))
        .collect();
    write_json(
        dir.path(),
        "comments/DEMO-1.json",
        &json!({"startAt":0,"total":205,"comments":comments}),
    );
    dir
}

fn write_json(dir: &Path, name: &str, value: &Value) {
    fs::write(dir.join(name), serde_json::to_vec(value).unwrap()).unwrap();
}

fn command() -> Command {
    let mut command = Command::new(env!("CARGO_BIN_EXE_tessera-jira-mskmac"));
    command
        .env_remove("TESSERA_JIRA_FIXTURE_DIR")
        .env_remove("TESSERA_JIRA_SOURCE_ID")
        .env("TESSERA_JIRA_MSKMAC", "/nonexistent-no-production-fallback");
    command
}

fn invoke(mut command: Command, request: &[u8]) -> Value {
    let mut child = command
        .arg("request")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    child.stdin.take().unwrap().write_all(request).unwrap();
    let output = child.wait_with_output().unwrap();
    assert!(output.stderr.is_empty(), "{:?}", output.stderr);
    let value: Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(output.status.success(), value["ok"] == true);
    assert_eq!(value["schema_version"], 1);
    value
}

fn fixture_request(dir: &Path, source: &str, request: Value) -> Value {
    let mut cmd = command();
    cmd.env("TESSERA_JIRA_FIXTURE_DIR", dir)
        .env("TESSERA_JIRA_SOURCE_ID", source);
    invoke(cmd, &serde_json::to_vec(&request).unwrap())
}

fn fake(dir: &Path, body: &str) -> std::path::PathBuf {
    let path = dir.join("fake helper");
    fs::write(&path, format!("#!/bin/sh\n{body}\n")).unwrap();
    fs::set_permissions(&path, fs::Permissions::from_mode(0o700)).unwrap();
    path
}

fn fake_request(path: &Path, request: Value) -> Value {
    let mut cmd = command();
    cmd.env("TESSERA_JIRA_SOURCE_ID", "test-source")
        .env("TESSERA_JIRA_MSKMAC", path);
    invoke(cmd, &serde_json::to_vec(&request).unwrap())
}

#[test]
fn fixture_context_preserves_raw_fields_and_collects_all_comments() {
    let dir = fixtures();
    let value = fixture_request(
        dir.path(),
        "demo-one",
        json!({"schema_version":1,"operation":"context","key":"DEMO-1"}),
    );
    assert_eq!(value["ok"], true, "{value}");
    let data = &value["data"];
    let original: Value =
        serde_json::from_slice(&fs::read(dir.path().join("issues/DEMO-1.json")).unwrap()).unwrap();
    assert_eq!(data["issue"], original);
    assert_eq!(data["comments"].as_array().unwrap().len(), 205);
    assert_eq!(data["comments"][204]["extra"], 204);
    assert_eq!(data["coverage"]["comments"], "complete");
    assert!(
        data["coverage"]["finished_at"].as_u64().unwrap()
            >= data["coverage"]["started_at"].as_u64().unwrap()
    );
}

#[test]
fn source_is_echoed_for_same_key_in_distinct_configured_sources_and_errors() {
    let first = fixtures();
    let second = fixtures();
    write_json(
        second.path(),
        "issues/DEMO-1.json",
        &json!({"key":"DEMO-1","fields":{"summary":"Second origin fixture"}}),
    );
    let request = json!({"schema_version":1,"operation":"issue","key":"DEMO-1"});
    let a = fixture_request(first.path(), "one", request.clone());
    let b = fixture_request(second.path(), "two", request);
    assert_eq!(a["source_id"], "one");
    assert_eq!(b["source_id"], "two");
    assert_ne!(a["data"]["issue"], b["data"]["issue"]);
    let err = fixture_request(
        second.path(),
        "two",
        json!({"schema_version":1,"operation":"issue","key":"BAD/path"}),
    );
    assert_eq!(err["source_id"], "two");
    assert_eq!(err["ok"], false);
}

#[test]
fn missing_source_fails_before_reading_input_or_dispatching() {
    let dir = tempfile::tempdir().unwrap();
    let helper = fake(dir.path(), "touch \"$0.called\"");
    let mut cmd = command();
    cmd.env("TESSERA_JIRA_MSKMAC", helper);
    // Keep stdin open: identity validation must not wait for a request.
    let mut child = cmd
        .arg("request")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let _stdin = child.stdin.take().unwrap();
    let out = child.wait_with_output().unwrap();
    let value: Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(value["source_id"], Value::Null);
    assert_eq!(value["error"]["kind"], "invalid_source");
    assert!(!dir.path().join("fake helper.called").exists());
}

#[test]
fn fixture_search_is_honest_and_pages_requested_offsets() {
    let dir = fixtures();
    let value = fixture_request(
        dir.path(),
        "demo",
        json!({"schema_version":1,"operation":"search","jql":"project = DEMO ORDER BY key ASC","max_results":1}),
    );
    assert_eq!(value["data"]["next_start_at"], 1);
    let last = fixture_request(
        dir.path(),
        "demo",
        json!({"schema_version":1,"operation":"search","jql":"project = DEMO ORDER BY key ASC","start_at":1,"max_results":1}),
    );
    assert_eq!(last["data"]["issues"][0]["key"], "DEMO-2");
    assert_eq!(last["data"]["next_start_at"], Value::Null);
    let rejected = fixture_request(
        dir.path(),
        "demo",
        json!({"schema_version":1,"operation":"search","jql":"project = OTHER"}),
    );
    assert_eq!(rejected["error"]["kind"], "unsupported_fixture_query");
}

#[test]
fn missing_malformed_wrong_identity_and_partial_fixtures_fail_closed() {
    let dir = fixtures();
    let request = json!({"schema_version":1,"operation":"context","key":"DEMO-1"});
    write_json(
        dir.path(),
        "issues/DEMO-1.json",
        &json!({"key":"DEMO-2","fields":{}}),
    );
    assert_eq!(
        fixture_request(dir.path(), "demo", request.clone())["error"]["kind"],
        "identity_mismatch"
    );
    fs::write(dir.path().join("issues/DEMO-1.json"), "{").unwrap();
    assert_eq!(
        fixture_request(dir.path(), "demo", request.clone())["error"]["kind"],
        "invalid_response"
    );
    fs::remove_file(dir.path().join("issues/DEMO-1.json")).unwrap();
    assert_eq!(
        fixture_request(dir.path(), "demo", request.clone())["error"]["kind"],
        "fixture"
    );
    write_json(
        dir.path(),
        "issues/DEMO-1.json",
        &json!({"key":"DEMO-1","fields":{}}),
    );
    write_json(
        dir.path(),
        "comments/DEMO-1.json",
        &json!({"startAt":0,"total":2,"comments":[{"id":"1"}]}),
    );
    let result = fixture_request(dir.path(), "demo", request);
    assert_eq!(result["error"]["kind"], "fixture");
    assert!(result.get("data").is_none());
}

#[test]
fn real_command_shape_is_get_only_and_jql_is_encoded() {
    let dir = tempfile::tempdir().unwrap();
    let helper = fake(
        dir.path(),
        "printf '%s\\n' \"$#\" \"$1\" \"$2\" \"$3\" > \"$0.args\"\nprintf '{\"startAt\":0,\"maxResults\":50,\"total\":0,\"issues\":[]}'\nprintf 'HTTP 200 application/json\\n' >&2",
    );
    let result = fake_request(
        &helper,
        json!({"schema_version":1,"operation":"search","jql":"text ~ \"a/b & c\""}),
    );
    assert_eq!(result["ok"], true, "{result}");
    let args = fs::read_to_string(dir.path().join("fake helper.args")).unwrap();
    assert_eq!(
        args,
        "3\njira-api\nGET\n/rest/api/2/search?jql=text%20~%20%22a%2Fb%20%26%20c%22&startAt=0&maxResults=50&fields=%2Aall\n"
    );
}

#[test]
fn context_page_cap_and_duplicate_identity_never_return_partial_success() {
    let dir = tempfile::tempdir().unwrap();
    for (body, expected) in [
        (
            "case \"$3\" in *'/comment?'*) n=${3#*startAt=}; n=${n%%&*}; printf '{\"startAt\":%s,\"maxResults\":1,\"total\":101,\"comments\":[{\"id\":\"%s\"}]}' \"$n\" \"$n\";; *) printf '{\"key\":\"DEMO-1\",\"fields\":{}}';; esac",
            "page_limit",
        ),
        (
            "case \"$3\" in *'/comment?'*) n=${3#*startAt=}; n=${n%%&*}; printf '{\"startAt\":%s,\"maxResults\":1,\"total\":2,\"comments\":[{\"id\":\"same\"}]}' \"$n\";; *) printf '{\"key\":\"DEMO-1\",\"fields\":{}}';; esac",
            "pagination",
        ),
        (
            "case \"$3\" in *'/comment?'*) n=${3#*startAt=}; n=${n%%&*}; printf '{\"startAt\":%s,\"maxResults\":1,\"total\":%s,\"comments\":[{\"id\":\"%s\"}]}' \"$n\" \"$((n+2))\" \"$n\";; *) printf '{\"key\":\"DEMO-1\",\"fields\":{}}';; esac",
            "pagination",
        ),
    ] {
        let helper = fake(
            dir.path(),
            &format!("{body}\nprintf 'HTTP 200 application/json\\n' >&2"),
        );
        let value = fake_request(
            &helper,
            json!({"schema_version":1,"operation":"context","key":"DEMO-1"}),
        );
        assert_eq!(value["error"]["kind"], expected, "{value}");
        assert!(value.get("data").is_none());
    }
}

#[test]
fn command_errors_and_malformed_json_remain_explicit() {
    let dir = tempfile::tempdir().unwrap();
    for (body, kind) in [
        (
            "printf '{}'; printf 'HTTP 429 application/json\\n' >&2; exit 22",
            "http",
        ),
        ("printf 'unavailable' >&2; exit 255", "process"),
        (
            "printf '{'; printf 'HTTP 200 application/json\\n' >&2",
            "invalid_response",
        ),
        ("printf '{}'", "transport_protocol"),
    ] {
        let helper = fake(dir.path(), body);
        let value = fake_request(
            &helper,
            json!({"schema_version":1,"operation":"issue","key":"DEMO-1"}),
        );
        assert_eq!(value["error"]["kind"], kind, "{value}");
        assert_eq!(value["source_id"], "test-source");
    }
}

#[test]
fn newly_introduced_total_cannot_contradict_collected_comments() {
    let dir = tempfile::tempdir().unwrap();
    let helper = fake(
        dir.path(),
        r#"
case "$3" in
    *'/comment?startAt=0&'*) printf '{"startAt":0,"maxResults":100,"comments":[{"id":"1"}]}' ;;
    *'/comment?'*) printf '{"startAt":1,"maxResults":100,"total":0,"comments":[]}' ;;
    *) printf '{"key":"DEMO-1","fields":{}}' ;;
esac
printf 'HTTP 200 application/json\n' >&2
"#,
    );
    let value = fake_request(
        &helper,
        json!({"schema_version":1,"operation":"context","key":"DEMO-1"}),
    );
    assert_eq!(value["error"]["kind"], "pagination", "{value}");
    assert!(value.get("data").is_none());
}

#[test]
fn unread_large_response_is_cancelled_without_retrying_output() {
    use std::os::fd::AsRawFd;
    let dir = fixtures();
    write_json(
        dir.path(),
        "issues/DEMO-1.json",
        &json!({
            "key":"DEMO-1","fields":{"description":"x".repeat(2 * 1024 * 1024)}
        }),
    );
    let mut child = command()
        .arg("request")
        .env("TESSERA_JIRA_SOURCE_ID", "blocked-output")
        .env("TESSERA_JIRA_FIXTURE_DIR", dir.path())
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(br#"{"schema_version":1,"operation":"issue","key":"DEMO-1"}"#)
        .unwrap();
    // Keep the pipe unread. Readiness proves the adapter reached output rather
    // than accidentally cancelling earlier during fixture parsing.
    let unread_stdout = child.stdout.take().unwrap();
    let mut pollfd = libc::pollfd {
        fd: unread_stdout.as_raw_fd(),
        events: libc::POLLIN,
        revents: 0,
    };
    // SAFETY: one initialized pollfd, retained by unread_stdout.
    let ready = unsafe { libc::poll(&mut pollfd, 1, 5000) };
    if ready != 1 || pollfd.revents & libc::POLLIN == 0 {
        let _ = child.kill();
        let _ = child.wait();
        panic!("Adapter did not begin response output");
    }
    // SAFETY: signal only this still-owned, unreaped subprocess.
    assert_eq!(unsafe { libc::kill(child.id() as i32, libc::SIGTERM) }, 0);
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
    loop {
        if let Some(status) = child.try_wait().unwrap() {
            assert!(!status.success());
            break;
        }
        if std::time::Instant::now() >= deadline {
            let _ = child.kill();
            let _ = child.wait();
            panic!("Adapter remained blocked on unread response output after SIGTERM");
        }
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
}

#[test]
fn help_version_and_input_bound_are_independent_of_transport() {
    for arg in ["--help", "--version"] {
        assert!(command().arg(arg).output().unwrap().status.success());
    }
    let mut cmd = command();
    cmd.env("TESSERA_JIRA_SOURCE_ID", "test");
    let value = invoke(cmd, &vec![b' '; 65_537]);
    assert_eq!(value["error"]["kind"], "input_limit");
}

#[test]
fn sigterm_cleans_local_command_group_and_returns_identity_bound_error() {
    let dir = tempfile::tempdir().unwrap();
    let helper = fake(
        dir.path(),
        "(sleep 1; printf leaked > \"$0.leak\") &\nprintf ready > \"$0.ready\"\nsleep 30",
    );
    let mut child = command()
        .arg("request")
        .env("TESSERA_JIRA_SOURCE_ID", "cancel-test")
        .env("TESSERA_JIRA_MSKMAC", helper)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(br#"{"schema_version":1,"operation":"issue","key":"DEMO-1"}"#)
        .unwrap();
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(5);
    while !dir.path().join("fake helper.ready").exists() {
        if std::time::Instant::now() >= deadline {
            let _ = child.kill();
            let _ = child.wait();
            panic!("Fake helper did not become ready");
        }
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
    // SAFETY: this is the still-owned unreaped CLI child, not a discovered PID.
    assert_eq!(unsafe { libc::kill(child.id() as i32, libc::SIGTERM) }, 0);
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
    while child.try_wait().unwrap().is_none() {
        if std::time::Instant::now() >= deadline {
            let _ = child.kill();
            let _ = child.wait();
            panic!("Cancellation did not terminate the adapter");
        }
        std::thread::sleep(std::time::Duration::from_millis(10));
    }
    let output = child.wait_with_output().unwrap();
    let value: Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(value["error"]["kind"], "cancelled");
    assert_eq!(value["source_id"], "cancel-test");
    std::thread::sleep(std::time::Duration::from_millis(1100));
    assert!(!dir.path().join("fake helper.leak").exists());
}

#[test]
fn open_stdin_has_a_bounded_deadline() {
    let mut child = command()
        .arg("request")
        .env("TESSERA_JIRA_SOURCE_ID", "input-test")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let _stdin = child.stdin.take().unwrap();
    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(13);
    while child.try_wait().unwrap().is_none() {
        if std::time::Instant::now() >= deadline {
            let _ = child.kill();
            let _ = child.wait();
            panic!("Open stdin was not bounded");
        }
        std::thread::sleep(std::time::Duration::from_millis(20));
    }
    let output = child.wait_with_output().unwrap();
    let value: Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(value["error"]["kind"], "timeout");
    assert_eq!(value["source_id"], "input-test");
}
