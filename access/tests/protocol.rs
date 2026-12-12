use serde_json::{Value, json};
use std::{
    fs,
    io::Write,
    os::unix::fs::PermissionsExt,
    process::{Command, Stdio},
};

fn command() -> Command {
    let mut cmd = Command::new(env!("CARGO_BIN_EXE_tessera-jira-access"));
    for key in [
        "TESSERA_JIRA_SOURCE_ID",
        "TESSERA_JIRA_FIXTURE_DIR",
        "TESSERA_JIRA_PROFILE",
        "TESSERA_JIRA_URL",
        "TESSERA_JIRA_TOKEN",
        "TESSERA_JIRA_MSKMAC",
    ] {
        cmd.env_remove(key);
    }
    cmd.env("TESSERA_JIRA_SOURCE_ID", "standard-test");
    cmd
}

fn invoke(mut cmd: Command, request: Value) -> Value {
    let mut child = cmd
        .arg("request")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    child
        .stdin
        .take()
        .unwrap()
        .write_all(&serde_json::to_vec(&request).unwrap())
        .unwrap();
    let output = child.wait_with_output().unwrap();
    assert!(output.stderr.is_empty());
    let response: Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(output.status.success(), response["ok"] == true);
    assert_eq!(response["source_id"], "standard-test");
    response
}

fn capabilities() -> Value {
    json!({"schema_version":1,"operation":"capabilities"})
}

#[test]
fn standard_configuration_is_explicit_and_never_invokes_inherited_helper() {
    let dir = tempfile::tempdir().unwrap();
    let helper = dir.path().join("mskmac");
    let marker = dir.path().join("called");
    fs::write(
        &helper,
        format!("#!/bin/sh\nprintf called > '{}'\n", marker.display()),
    )
    .unwrap();
    fs::set_permissions(&helper, fs::Permissions::from_mode(0o700)).unwrap();
    for path in [dir.path().to_path_buf(), dir.path().join("absent")] {
        let mut cmd = command();
        cmd.env("PATH", path).env("TESSERA_JIRA_MSKMAC", &helper);
        assert_eq!(
            invoke(cmd, capabilities())["error"]["kind"],
            "configuration"
        );
    }
    let mut cmd = command();
    cmd.env("PATH", dir.path())
        .env("TESSERA_JIRA_MSKMAC", &helper)
        .env("TESSERA_JIRA_PROFILE", "cloud")
        .env("TESSERA_JIRA_URL", "https://never-contact.invalid")
        .env("TESSERA_JIRA_TOKEN", "synthetic-secret");
    assert_eq!(
        invoke(cmd, capabilities())["error"]["kind"],
        "unsupported_profile"
    );
    assert!(!marker.exists());
}

#[test]
fn production_rejects_http_and_secret_bearing_urls_without_echoing_them() {
    for url in [
        "http://127.0.0.1:1",
        "https://user:synthetic-secret@example.invalid",
        "https://example.invalid?token=synthetic-secret",
        "https://example.invalid/#secret",
    ] {
        let mut cmd = command();
        cmd.env("TESSERA_JIRA_PROFILE", "server-dc-v2")
            .env("TESSERA_JIRA_URL", url)
            .env("TESSERA_JIRA_TOKEN", "synthetic-secret");
        let response = invoke(cmd, capabilities());
        assert_eq!(response["error"]["kind"], "configuration");
        assert!(!response.to_string().contains("synthetic-secret"));
        assert!(!response.to_string().contains("example.invalid"));
    }
}

#[test]
fn configured_capabilities_do_not_claim_remote_verification() {
    let mut cmd = command();
    cmd.env("PATH", "/nonexistent-no-helper")
        .env("TESSERA_JIRA_PROFILE", "server-dc-v2")
        .env("TESSERA_JIRA_URL", "https://never-contact.invalid/jira")
        .env("TESSERA_JIRA_TOKEN", "synthetic-secret");
    let response = invoke(cmd, capabilities());
    assert_eq!(response["ok"], true, "{response}");
    assert_eq!(response["data"]["transport"], "https");
    assert_eq!(response["data"]["profile"], "server-dc-v2");
    assert_eq!(response["data"]["live_compatibility_verified"], false);
    assert!(!response.to_string().contains("synthetic-secret"));
}

#[test]
fn fixture_is_explicit_complete_and_works_with_an_empty_path() {
    let dir = tempfile::tempdir().unwrap();
    fs::create_dir(dir.path().join("issues")).unwrap();
    fs::create_dir(dir.path().join("comments")).unwrap();
    fs::write(
        dir.path().join("issues/DEMO-1.json"),
        br#"{"key":"DEMO-1","fields":{"exact":123456789012345678901234567890}}"#,
    )
    .unwrap();
    let comments: Vec<_> = (0..205)
        .map(|i| json!({"id":i.to_string(),"body":"data"}))
        .collect();
    fs::write(
        dir.path().join("comments/DEMO-1.json"),
        serde_json::to_vec(&json!({"startAt":0,"total":205,"comments":comments})).unwrap(),
    )
    .unwrap();
    let mut cmd = command();
    cmd.env("PATH", dir.path().join("empty"))
        .env("TESSERA_JIRA_FIXTURE_DIR", dir.path())
        .env("TESSERA_JIRA_PROFILE", "unsupported-inherited");
    let response = invoke(
        cmd,
        json!({"schema_version":1,"operation":"context","key":"DEMO-1"}),
    );
    assert_eq!(response["ok"], true, "{response}");
    assert_eq!(response["data"]["comments"].as_array().unwrap().len(), 205);
    assert_eq!(response["data"]["coverage"]["comments"], "complete");
    assert_eq!(
        response["data"]["issue"]["fields"]["exact"].to_string(),
        "123456789012345678901234567890"
    );
    let mut cmd = command();
    cmd.env("TESSERA_JIRA_FIXTURE_DIR", dir.path());
    let response = invoke(cmd, capabilities());
    assert_eq!(response["data"]["transport"], "fixture");
    assert_eq!(response["data"]["profile"], "fixture-rest-v2");
}

#[test]
fn fixture_failure_and_empty_fixture_selection_never_fall_back() {
    for path in ["", "/nonexistent-fixture-no-fallback"] {
        let mut cmd = command();
        cmd.env("TESSERA_JIRA_FIXTURE_DIR", path)
            .env("TESSERA_JIRA_PROFILE", "server-dc-v2")
            .env("TESSERA_JIRA_URL", "https://never-contact.invalid")
            .env("TESSERA_JIRA_TOKEN", "synthetic-secret");
        let response = invoke(
            cmd,
            json!({"schema_version":1,"operation":"issue","key":"DEMO-1"}),
        );
        assert_eq!(response["error"]["kind"], "fixture");
    }
}

#[test]
fn source_and_request_validation_precede_production_configuration() {
    let mut cmd = command();
    cmd.env_remove("TESSERA_JIRA_SOURCE_ID");
    let mut child = cmd
        .arg("request")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    let _open = child.stdin.take().unwrap();
    let output = child.wait_with_output().unwrap();
    let response: Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(response["error"]["kind"], "invalid_source");
    assert!(response["source_id"].is_null());
    assert_eq!(
        invoke(
            command(),
            json!({"schema_version":2,"operation":"capabilities"})
        )["error"]["kind"],
        "unsupported_version"
    );
    for arg in ["--help", "--version"] {
        assert!(command().arg(arg).output().unwrap().status.success());
    }
}
