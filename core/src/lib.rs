//! Versioned, read-only Jira access. The caller owns UI and saved snapshots.
#![cfg(unix)]

pub mod cli;
mod transport;

use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    fs::OpenOptions,
    io::Read,
    os::unix::fs::OpenOptionsExt,
    path::PathBuf,
    sync::{
        Arc, OnceLock,
        atomic::{AtomicBool, Ordering},
    },
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

pub const INPUT_LIMIT: usize = 64 * 1024;
pub const OUTPUT_LIMIT: usize = 32 * 1024 * 1024;
pub const DEMO_JQL: &str = "project = DEMO ORDER BY key ASC";
const BODY_LIMIT: usize = 8 * 1024 * 1024;
const CONTEXT_LIMIT: usize = 16 * 1024 * 1024;
const PAGE_LIMIT: usize = 100;
const COMMENT_LIMIT: usize = 10_000;
static CANCELLED: OnceLock<Arc<AtomicBool>> = OnceLock::new();

/// CLI initialization only: handle ordinary termination while managing children.
pub fn install_signal_handlers() -> Result<()> {
    let flag = CANCELLED.get_or_init(|| Arc::new(AtomicBool::new(false)));
    for signal in [signal_hook::consts::SIGINT, signal_hook::consts::SIGTERM] {
        signal_hook::flag::register(signal, Arc::clone(flag))
            .map_err(|_| Error::new("process", "Cannot install cancellation handler"))?;
    }
    Ok(())
}

pub fn check_cancelled() -> Result<()> {
    if CANCELLED
        .get()
        .is_some_and(|flag| flag.load(Ordering::Relaxed))
    {
        return Err(Error::new("cancelled", "Request cancelled"));
    }
    Ok(())
}

#[derive(Debug)]
pub struct Error {
    pub kind: &'static str,
    pub message: String,
}

impl Error {
    pub fn new(kind: &'static str, message: impl Into<String>) -> Self {
        Self {
            kind,
            message: message.into(),
        }
    }
}

pub type Result<T> = std::result::Result<T, Error>;

#[derive(Debug, Deserialize)]
#[serde(tag = "operation", rename_all = "snake_case", deny_unknown_fields)]
enum Request {
    Capabilities {
        schema_version: u32,
    },
    Search {
        schema_version: u32,
        jql: String,
        #[serde(default)]
        start_at: u64,
        #[serde(default = "default_page")]
        max_results: u64,
    },
    Issue {
        schema_version: u32,
        key: String,
    },
    Context {
        schema_version: u32,
        key: String,
    },
}

fn default_page() -> u64 {
    50
}

fn parse_request(bytes: &[u8]) -> Result<Request> {
    if bytes.len() > INPUT_LIMIT {
        return Err(Error::new("input_limit", "Request exceeds 64 KiB"));
    }
    let request: Request = serde_json::from_slice(bytes).map_err(|_| {
        Error::new(
            "invalid_request",
            "Expected one valid version 1 request with supported operation and fields",
        )
    })?;
    let version = match &request {
        Request::Capabilities { schema_version }
        | Request::Search { schema_version, .. }
        | Request::Issue { schema_version, .. }
        | Request::Context { schema_version, .. } => *schema_version,
    };
    if version != 1 {
        return Err(Error::new(
            "unsupported_version",
            "Only schema_version 1 is supported",
        ));
    }
    match &request {
        Request::Issue { key, .. } | Request::Context { key, .. } => validate_key(key)?,
        Request::Search {
            jql,
            max_results,
            start_at,
            ..
        } => {
            if jql.trim().is_empty() || jql.len() > 16_384 || jql.chars().any(char::is_control) {
                return Err(Error::new(
                    "invalid_request",
                    "JQL must be nonempty, at most 16384 bytes, and contain no control characters",
                ));
            }
            if !(1..=100).contains(max_results) || *start_at > u32::MAX as u64 {
                return Err(Error::new(
                    "invalid_request",
                    "max_results must be 1..100 and start_at must fit an unsigned 32-bit integer",
                ));
            }
        }
        _ => {}
    }
    Ok(request)
}

fn validate_key(key: &str) -> Result<()> {
    let valid = key.len() <= 128
        && key.split_once('-').is_some_and(|(project, number)| {
            project.len() >= 2
                && project.as_bytes()[0].is_ascii_uppercase()
                && project
                    .bytes()
                    .all(|b| b.is_ascii_uppercase() || b.is_ascii_digit())
                && !number.is_empty()
                && number.bytes().all(|b| b.is_ascii_digit())
        });
    if !valid {
        return Err(Error::new(
            "invalid_key",
            "Issue key must match [A-Z][A-Z0-9]+-[0-9]+ (maximum 128 bytes)",
        ));
    }
    Ok(())
}

/// A single statically selected GET transport. Paths are built by the core.
pub trait Transport {
    fn get(&self, path: &str, deadline: Instant, cap: usize) -> Result<Vec<u8>>;
    fn adapter(&self) -> &'static str;
    fn profile(&self) -> &'static str;
}

/// Explicit fixtures never fall back to production.
pub enum Backend<T> {
    Production(T),
    Fixture(PathBuf),
}

impl<T: Transport> Backend<T> {
    pub fn from_env(production: impl FnOnce() -> Result<T>) -> Result<Self> {
        match std::env::var_os("TESSERA_JIRA_FIXTURE_DIR") {
            Some(path) if !path.is_empty() => Ok(Self::Fixture(path.into())),
            Some(_) => Err(Error::new("fixture", "Fixture directory must not be empty")),
            None => production().map(Self::Production),
        }
    }
}

pub fn validate_source_id(value: Option<&str>) -> Result<&str> {
    value.filter(|id| {
        !id.is_empty() && id.len() <= 128
            && id.as_bytes()[0].is_ascii_alphanumeric()
            && id.bytes().all(|b| b.is_ascii_alphanumeric() || b"._-".contains(&b))
    }).ok_or_else(|| Error::new("invalid_source", "TESSERA_JIRA_SOURCE_ID is required: 1..128 ASCII letters, digits, dots, underscores or hyphens, starting with a letter or digit"))
}

pub fn response(result: Result<Value>, source_id: Option<&str>) -> Value {
    match result {
        Ok(data) => json!({"schema_version":1,"source_id":source_id,"ok":true,"data":data}),
        Err(error) => {
            json!({"schema_version":1,"source_id":source_id,"ok":false,"error":{"kind":error.kind,"message":error.message}})
        }
    }
}

pub fn execute<T: Transport>(bytes: &[u8], backend: &Backend<T>) -> Result<Value> {
    check_cancelled()?;
    let request = parse_request(bytes)?;
    let deadline = Instant::now() + Duration::from_secs(120);
    match request {
        Request::Capabilities { .. } => Ok(json!({
            "operations":["capabilities","search","issue","context"],
            "read_only":true,
            "transport":match backend { Backend::Production(t) => t.adapter(), Backend::Fixture(_) => "fixture" },
            "profile":match backend { Backend::Production(t) => t.profile(), Backend::Fixture(_) => "fixture-rest-v2" },
            "live_compatibility_verified":false,
            "fixture_jql":DEMO_JQL,
            "limits":{"input_bytes":INPUT_LIMIT,"response_bytes":OUTPUT_LIMIT,"body_bytes":BODY_LIMIT,
                "context_bytes":CONTEXT_LIMIT,"comment_pages":PAGE_LIMIT,"comments":COMMENT_LIMIT,
                "request_seconds":120,"command_seconds":70,"input_seconds":10,"output_seconds":10},
            "context_excludes":["linked_issue_bodies","history","attachment_contents"],
            "atomic_snapshot":false
        })),
        Request::Search {
            jql,
            start_at,
            max_results,
            ..
        } => {
            let raw = match backend {
                Backend::Production(command) => fetch(
                    command,
                    &format!(
                        "/rest/api/2/search?jql={}&startAt={start_at}&maxResults={max_results}&fields=%2Aall",
                        encode(&jql)
                    ),
                    deadline,
                )?,
                Backend::Fixture(dir) => {
                    if jql != DEMO_JQL {
                        return Err(Error::new(
                            "unsupported_fixture_query",
                            format!("Fixture mode supports only: {DEMO_JQL}"),
                        ));
                    }
                    fixture_page(
                        read_fixture(dir, "search.json")?,
                        "issues",
                        start_at,
                        max_results,
                    )?
                }
            };
            let page = Page::parse(raw, "issues", start_at, max_results)?;
            let mut keys = HashSet::new();
            for issue in &page.items {
                let key = issue_key(issue)?;
                if !keys.insert(key) {
                    return Err(Error::new(
                        "invalid_response",
                        "Search page repeats an issue key",
                    ));
                }
            }
            Ok(
                json!({"issues":page.items,"start_at":start_at,"max_results":page.max_results,"total":page.total,"next_start_at":page.next}),
            )
        }
        Request::Issue { key, .. } => Ok(json!({"issue":get_issue(backend, &key, deadline)?})),
        Request::Context { key, .. } => {
            let started_at = unix_seconds()?;
            let issue = get_issue(backend, &key, deadline)?;
            let mut comments = Vec::new();
            let mut ids = HashSet::new();
            let mut start = 0;
            let mut bytes = serde_json::to_vec(&issue).expect("JSON value").len();
            let mut previous_total = None;
            for _ in 0..PAGE_LIMIT {
                check_cancelled()?;
                if Instant::now() >= deadline {
                    return Err(Error::new("timeout", "Context deadline exceeded"));
                }
                let raw = match backend {
                    Backend::Production(command) => fetch(
                        command,
                        &format!("/rest/api/2/issue/{key}/comment?startAt={start}&maxResults=100"),
                        deadline,
                    )?,
                    Backend::Fixture(dir) => fixture_page(
                        read_fixture(dir, &format!("comments/{key}.json"))?,
                        "comments",
                        start,
                        100,
                    )?,
                };
                bytes += serde_json::to_vec(&raw).expect("JSON value").len();
                if bytes > CONTEXT_LIMIT {
                    return Err(Error::new("context_limit", "Context exceeds 16 MiB"));
                }
                let page = Page::parse(raw, "comments", start, 100)?;
                if page
                    .total
                    .is_some_and(|total| total < comments.len() as u64 + page.items.len() as u64)
                {
                    return Err(Error::new(
                        "pagination",
                        "Comment total is smaller than the collected comment count",
                    ));
                }
                if previous_total.is_some_and(|total| page.total != Some(total)) {
                    return Err(Error::new(
                        "pagination",
                        "Comment total changed during collection; refresh explicitly",
                    ));
                }
                previous_total = page.total;
                for comment in page.items {
                    let id = comment
                        .get("id")
                        .and_then(Value::as_str)
                        .filter(|id| !id.is_empty())
                        .ok_or_else(|| {
                            Error::new("invalid_response", "Comment must have a nonempty string id")
                        })?;
                    if !ids.insert(id.to_owned()) {
                        return Err(Error::new("pagination", "Comment collection repeats an id"));
                    }
                    comments.push(comment);
                }
                if comments.len() > COMMENT_LIMIT {
                    return Err(Error::new("context_limit", "Comment count limit exceeded"));
                }
                match page.next {
                    Some(next) => start = next,
                    None => {
                        return Ok(json!({"issue":issue,"comments":comments,"coverage":{
                            "issue":true,"comments":"complete","started_at":started_at,"finished_at":unix_seconds()?
                        }}));
                    }
                }
            }
            Err(Error::new(
                "page_limit",
                "Comment collection exceeded 100 pages; no complete context returned",
            ))
        }
    }
}

fn unix_seconds() -> Result<u64> {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .map_err(|_| Error::new("clock", "System clock precedes Unix epoch"))
}

fn encode(value: &str) -> String {
    let mut out = String::new();
    for byte in value.bytes() {
        if byte.is_ascii_alphanumeric() || b"-._~".contains(&byte) {
            out.push(byte as char);
        } else {
            use std::fmt::Write;
            write!(out, "%{byte:02X}").expect("string write");
        }
    }
    out
}

fn fetch<T: Transport>(command: &T, path: &str, deadline: Instant) -> Result<Value> {
    let bytes = command.get(
        path,
        deadline.min(Instant::now() + Duration::from_secs(70)),
        BODY_LIMIT,
    )?;
    if bytes.len() > BODY_LIMIT {
        return Err(Error::new("output_limit", "Jira body exceeds 8 MiB"));
    }
    serde_json::from_slice(&bytes)
        .map_err(|_| Error::new("invalid_response", "Transport returned malformed JSON"))
}

fn read_fixture(dir: &std::path::Path, name: &str) -> Result<Value> {
    if dir.as_os_str().is_empty() {
        return Err(Error::new("fixture", "Fixture directory must not be empty"));
    }
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NONBLOCK)
        .open(dir.join(name))
        .map_err(|_| Error::new("fixture", format!("Cannot open fixture {name}")))?;
    if !file
        .metadata()
        .map_err(|_| Error::new("fixture", "Cannot inspect fixture"))?
        .is_file()
    {
        return Err(Error::new("fixture", "Fixture must be a regular file"));
    }
    let mut bytes = Vec::new();
    file.take(BODY_LIMIT as u64 + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| Error::new("fixture", "Cannot read fixture"))?;
    if bytes.len() > BODY_LIMIT {
        return Err(Error::new("output_limit", "Fixture exceeds 8 MiB"));
    }
    serde_json::from_slice(&bytes)
        .map_err(|_| Error::new("invalid_response", "Fixture contains malformed JSON"))
}

fn get_issue<T: Transport>(backend: &Backend<T>, key: &str, deadline: Instant) -> Result<Value> {
    let issue = match backend {
        Backend::Production(command) => fetch(
            command,
            &format!("/rest/api/2/issue/{key}?fields=%2Aall"),
            deadline,
        )?,
        Backend::Fixture(dir) => read_fixture(dir, &format!("issues/{key}.json"))?,
    };
    if issue_key(&issue)? != key {
        return Err(Error::new(
            "identity_mismatch",
            "Returned issue key does not match requested key",
        ));
    }
    Ok(issue)
}

fn issue_key(issue: &Value) -> Result<&str> {
    let key = issue
        .get("key")
        .and_then(Value::as_str)
        .ok_or_else(|| Error::new("invalid_response", "Issue must have a string key"))?;
    validate_key(key)
        .map_err(|_| Error::new("invalid_response", "Returned issue key is invalid"))?;
    if !issue.get("fields").is_some_and(Value::is_object) {
        return Err(Error::new(
            "invalid_response",
            "Issue fields must be an object",
        ));
    }
    Ok(key)
}

struct Page {
    items: Vec<Value>,
    max_results: u64,
    total: Option<u64>,
    next: Option<u64>,
}

impl Page {
    fn parse(raw: Value, collection: &str, start: u64, requested: u64) -> Result<Self> {
        let invalid = || {
            Error::new(
                "pagination",
                "Invalid or non-progressing pagination envelope",
            )
        };
        let offset = raw
            .get("startAt")
            .and_then(Value::as_u64)
            .ok_or_else(invalid)?;
        let max_results = raw
            .get("maxResults")
            .and_then(Value::as_u64)
            .ok_or_else(invalid)?;
        let total = match raw.get("total") {
            None | Some(Value::Null) => None,
            Some(value) => Some(value.as_u64().ok_or_else(invalid)?),
        };
        let is_last = match raw.get("isLast") {
            None => None,
            Some(value) => Some(value.as_bool().ok_or_else(invalid)?),
        };
        let items = raw
            .get(collection)
            .and_then(Value::as_array)
            .ok_or_else(invalid)?;
        let count = items.len() as u64;
        let end = start.checked_add(count).ok_or_else(invalid)?;
        if offset != start
            || max_results == 0
            || count > requested
            || count > max_results
            || items.iter().any(|item| !item.is_object())
            || total.is_some_and(|total| count > 0 && end > total)
        {
            return Err(invalid());
        }
        let done = match total {
            Some(total) => {
                let done = end >= total;
                if is_last.is_some_and(|last| last != done) {
                    return Err(invalid());
                }
                done
            }
            None => is_last == Some(true),
        };
        // A short page is not completion evidence. Unknown totals require isLast.
        if count == 0 && !done {
            return Err(invalid());
        }
        Ok(Self {
            items: items.clone(),
            max_results,
            total,
            next: if done { None } else { Some(end) },
        })
    }
}

fn fixture_page(raw: Value, collection: &str, start: u64, max: u64) -> Result<Value> {
    let items = raw
        .get(collection)
        .and_then(Value::as_array)
        .ok_or_else(|| Error::new("fixture", "Fixture collection must be an array"))?;
    if raw.get("startAt").and_then(Value::as_u64) != Some(0)
        || raw.get("total").and_then(Value::as_u64) != Some(items.len() as u64)
        || raw.get("isLast").is_some_and(|v| v != &Value::Bool(true))
    {
        return Err(Error::new(
            "fixture",
            "Fixture must contain the entire collection with startAt 0 and matching total",
        ));
    }
    let mut selected: Vec<&Value> = items.iter().collect();
    if collection == "issues" {
        let mut keys = HashSet::new();
        for issue in &selected {
            let key = issue_key(issue)?;
            if !keys.insert(key) {
                return Err(Error::new("fixture", "Fixture repeats an issue key"));
            }
        }
        selected.retain(|issue| {
            issue["key"]
                .as_str()
                .expect("validated key")
                .starts_with("DEMO-")
        });
        selected.sort_by(|a, b| {
            let a = a["key"].as_str().expect("validated key");
            let b = b["key"].as_str().expect("validated key");
            let an = a[5..].trim_start_matches('0');
            let bn = b[5..].trim_start_matches('0');
            an.len()
                .cmp(&bn.len())
                .then_with(|| an.cmp(bn))
                .then_with(|| a.cmp(b))
        });
    }
    let values: Vec<_> = selected
        .iter()
        .skip(usize::try_from(start).unwrap_or(usize::MAX))
        .take(max as usize)
        .map(|value| (*value).clone())
        .collect();
    Ok(json!({"startAt":start,"maxResults":max,"total":selected.len(),collection:values}))
}

pub fn read_request() -> Result<Vec<u8>> {
    transport::read_stdin(Instant::now() + Duration::from_secs(10), INPUT_LIMIT)
}

/// Deliver one response with a fixed output deadline; failures are not retried
/// by writing another response to the same potentially blocked descriptor.
pub fn write_response(bytes: &[u8]) -> Result<()> {
    transport::write_output(
        libc::STDOUT_FILENO,
        bytes,
        Instant::now() + Duration::from_secs(10),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::RefCell;

    struct Never;
    impl Transport for Never {
        fn get(&self, _: &str, _: Instant, _: usize) -> Result<Vec<u8>> {
            panic!("invalid requests must not dispatch")
        }
        fn adapter(&self) -> &'static str {
            "test"
        }
        fn profile(&self) -> &'static str {
            "test"
        }
    }

    struct Scripted(RefCell<Vec<Value>>);
    impl Transport for Scripted {
        fn get(&self, path: &str, _: Instant, _: usize) -> Result<Vec<u8>> {
            assert!(path.starts_with("/rest/api/2/issue/DEMO-1"));
            Ok(serde_json::to_vec(&self.0.borrow_mut().remove(0)).unwrap())
        }
        fn adapter(&self) -> &'static str {
            "test"
        }
        fn profile(&self) -> &'static str {
            "test"
        }
    }

    #[test]
    fn transport_independent_context_rejects_duplicate_and_contradictory_pages() {
        for pages in [
            vec![
                json!({"startAt":0,"maxResults":1,"total":2,"comments":[{"id":"same"}]}),
                json!({"startAt":1,"maxResults":1,"total":2,"comments":[{"id":"same"}]}),
            ],
            vec![
                json!({"startAt":0,"maxResults":1,"comments":[{"id":"one"}]}),
                json!({"startAt":1,"maxResults":1,"total":0,"comments":[]}),
            ],
            vec![
                json!({"startAt":0,"maxResults":1,"total":2,"comments":[{"id":"one"}]}),
                json!({"startAt":1,"maxResults":1,"total":3,"comments":[{"id":"two"}]}),
            ],
        ] {
            let mut responses = vec![json!({"key":"DEMO-1","fields":{}})];
            responses.extend(pages);
            let backend = Backend::Production(Scripted(RefCell::new(responses)));
            assert_eq!(
                execute(
                    br#"{"schema_version":1,"operation":"context","key":"DEMO-1"}"#,
                    &backend
                )
                .unwrap_err()
                .kind,
                "pagination"
            );
        }
    }

    #[test]
    fn transport_independent_context_follows_server_capped_pages() {
        let backend = Backend::Production(Scripted(RefCell::new(vec![
            json!({"key":"DEMO-1","fields":{"unknown":{"kept":true}}}),
            json!({"startAt":0,"maxResults":1,"total":2,"comments":[{"id":"one"}]}),
            json!({"startAt":1,"maxResults":1,"total":2,"comments":[{"id":"two"}]}),
        ])));
        let result = execute(
            br#"{"schema_version":1,"operation":"context","key":"DEMO-1"}"#,
            &backend,
        )
        .unwrap();
        assert_eq!(result["comments"].as_array().unwrap().len(), 2);
        assert_eq!(result["issue"]["fields"]["unknown"]["kept"], true);
        assert_eq!(result["coverage"]["comments"], "complete");
    }

    #[test]
    fn protocol_is_strict_before_any_transport() {
        let backend = Backend::Production(Never);
        for request in [
            json!({"schema_version":2,"operation":"capabilities"}),
            json!({"schema_version":1,"operation":"write"}),
            json!({"schema_version":1,"operation":"issue","key":"DEMO-1","origin":"unused"}),
            json!({"schema_version":1,"operation":"search","jql":"x","max_results":0}),
            json!({"schema_version":1,"operation":"search","jql":"x","max_results":101}),
            json!({"schema_version":1,"operation":"search","jql":"x","start_at":-1}),
            json!({"schema_version":1,"operation":"search","jql":"x","start_at":4294967296_u64}),
        ] {
            let error = execute(&serde_json::to_vec(&request).unwrap(), &backend).unwrap_err();
            assert_ne!(error.kind, "process");
        }
        for raw in [
            b"{} {}".as_slice(),
            b"\xff",
            b"{",
            b"null",
            br#"{"schema_version":1,"schema_version":1,"operation":"capabilities"}"#,
        ] {
            assert_eq!(execute(raw, &backend).unwrap_err().kind, "invalid_request");
        }
        assert_eq!(
            execute(&vec![b' '; INPUT_LIMIT + 1], &backend)
                .unwrap_err()
                .kind,
            "input_limit"
        );
    }

    #[test]
    fn keys_match_only_the_supported_command_profile() {
        for key in ["DEMO-1", "AB12-001", "A0-0"] {
            validate_key(key).unwrap();
        }
        for key in [
            "",
            "A-1",
            "demo-1",
            "DEMO-1/other",
            "../DEMO-1",
            "DEMO-1?x=y",
            "DEMO-1\n",
            "DEMO-1;echo",
            "DEMO-1%2F",
            "DEMO-1 extra",
            "-DEMO-1",
        ] {
            assert_eq!(validate_key(key).unwrap_err().kind, "invalid_key", "{key}");
        }
    }

    #[test]
    fn source_labels_are_local_bounded_identities() {
        for id in ["demo", "prod.team-1_test", "0"] {
            assert_eq!(validate_source_id(Some(id)).unwrap(), id);
        }
        for id in [
            None,
            Some(""),
            Some("../source"),
            Some("a b"),
            Some("a\n"),
            Some("ümlaut"),
        ] {
            assert_eq!(validate_source_id(id).unwrap_err().kind, "invalid_source");
        }
        assert!(validate_source_id(Some(&"x".repeat(129))).is_err());
    }

    #[test]
    fn percent_encoding_keeps_jql_in_one_query_parameter() {
        assert_eq!(encode("a /&?#='ü'"), "a%20%2F%26%3F%23%3D%27%C3%BC%27");
    }

    #[test]
    fn capped_short_pages_advance_by_actual_count() {
        let page = Page::parse(
            json!({"startAt":5,"maxResults":2,"total":20,"issues":[{},{}]}),
            "issues",
            5,
            100,
        )
        .unwrap();
        assert_eq!(page.next, Some(7));
        assert_eq!(page.max_results, 2);
        let unknown = Page::parse(
            json!({"startAt":0,"maxResults":100,"issues":[{}]}),
            "issues",
            0,
            100,
        )
        .unwrap();
        assert_eq!(unknown.total, None);
        assert_eq!(unknown.next, Some(1));
        let last = Page::parse(
            json!({"startAt":1,"maxResults":100,"isLast":true,"issues":[]}),
            "issues",
            1,
            100,
        )
        .unwrap();
        assert_eq!(last.next, None);
    }

    #[test]
    fn fixture_demo_query_filters_and_sorts_before_paging() {
        let raw = json!({"startAt":0,"total":4,"issues":[
            {"key":"DEMO-10","fields":{}},{"key":"OTHER-1","fields":{}},
            {"key":"DEMO-2","fields":{}},{"key":"DEMO-1","fields":{}}
        ]});
        let page = fixture_page(raw, "issues", 1, 1).unwrap();
        assert_eq!(page["total"], 3);
        assert_eq!(page["issues"][0]["key"], "DEMO-2");
    }

    #[test]
    fn fixture_special_files_do_not_block() {
        use std::ffi::CString;
        use std::os::unix::ffi::OsStrExt;
        let dir = tempfile::tempdir().unwrap();
        let name = CString::new(dir.path().join("search.json").as_os_str().as_bytes()).unwrap();
        // SAFETY: a valid owned pathname in this test's isolated directory.
        assert_eq!(unsafe { libc::mkfifo(name.as_ptr(), 0o600) }, 0);
        assert_eq!(
            read_fixture(dir.path(), "search.json").unwrap_err().kind,
            "fixture"
        );
    }

    #[test]
    fn raw_custom_numbers_are_not_rounded() {
        let raw =
            br#"{"key":"DEMO-1","fields":{"customfield_exact":123456789012345678901234567890}}"#;
        let issue: Value = serde_json::from_slice(raw).unwrap();
        assert_eq!(
            issue["fields"]["customfield_exact"].to_string(),
            "123456789012345678901234567890"
        );
        assert_eq!(issue_key(&issue).unwrap(), "DEMO-1");
    }

    #[test]
    fn malformed_or_nonprogressing_pages_never_complete() {
        for raw in [
            json!({"startAt":0,"maxResults":100,"total":1,"issues":[]}),
            json!({"startAt":1,"maxResults":100,"total":1,"issues":[{}]}),
            json!({"startAt":0,"maxResults":0,"total":0,"issues":[]}),
            json!({"startAt":0,"maxResults":100,"issues":[]}),
            json!({"startAt":0,"maxResults":1,"total":3,"issues":[{},{}]}),
            json!({"startAt":0,"maxResults":100,"total":1,"issues":[{},{}]}),
            json!({"startAt":0,"maxResults":100,"total":"1","issues":[{}]}),
            json!({"startAt":0,"maxResults":100,"total":1,"isLast":false,"issues":[{}]}),
            json!({"startAt":0,"maxResults":100,"total":2,"isLast":true,"issues":[{}]}),
            json!({"startAt":0,"maxResults":100,"total":1,"issues":[null]}),
            json!({"issues":[]}),
        ] {
            assert_eq!(
                Page::parse(raw, "issues", 0, 100).err().unwrap().kind,
                "pagination"
            );
        }
    }
}
