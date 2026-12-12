use serde_json::json;
use std::path::PathBuf;
use tessera_jira_handoff::{execute, source_id, wire};

fn main() {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    if args.len() == 1 && args[0] == "--version" {
        println!("tessera-jira-handoff {}", env!("CARGO_PKG_VERSION"));
        return;
    }
    if args.is_empty() || (args.len() == 1 && (args[0] == "--help" || args[0] == "-h")) {
        println!(
            "tessera-jira-handoff request | --help | --version\nOperations: capabilities, draft. Saves locally; never sends.\nRequires TESSERA_JIRA_SOURCE_ID. One JSON request on stdin (EOF required).\nState: XDG_STATE_HOME/tessera/jira/handoff-drafts, or HOME/.local/state."
        );
        return;
    }
    if args.len() != 1 || args[0] != "request" {
        eprintln!("Unknown command; use --help");
        std::process::exit(2);
    }
    let source = std::env::var("TESSERA_JIRA_SOURCE_ID").ok();
    let valid_source = source_id(source.as_deref()).ok();
    let result = source_id(source.as_deref()).and_then(|source| {
        wire::install_signals()?;
        let bytes = wire::read_request()?;
        let root = std::env::var_os("XDG_STATE_HOME")
            .map(PathBuf::from)
            .or_else(|| std::env::var_os("HOME").map(|p| PathBuf::from(p).join(".local/state")))
            .unwrap_or_default();
        execute(&bytes, source, &root)
    });
    let ok = result.is_ok();
    let response = match result {
        Ok(data) => json!({"schema_version":1,"source_id":valid_source,"ok":true,"data":data}),
        Err(message) => {
            json!({"schema_version":1,"source_id":valid_source,"ok":false,"error":{"kind":"handoff_error","message":message}})
        }
    };
    let mut bytes = serde_json::to_vec(&response).expect("JSON envelope");
    bytes.push(b'\n');
    if wire::write_response(&bytes).is_err() || !ok {
        std::process::exit(1);
    }
}
