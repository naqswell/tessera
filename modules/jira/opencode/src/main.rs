use serde_json::json;
use tessera_jira_opencode::{Config, execute, source_id, wire};

fn main() {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    if args.len() == 1 && args[0] == "--version" {
        println!("tessera-jira-opencode {}", env!("CARGO_PKG_VERSION"));
        return;
    }
    if args.is_empty() || (args.len() == 1 && (args[0] == "--help" || args[0] == "-h")) {
        println!(
            "tessera-jira-opencode request | --help | --version\nOperations: capabilities, prepare, send, retry, show.\nPrepare validates read-only; Send explicitly submits; Retry only reuses unconfirmed requests.\nRequires TESSERA_JIRA_SOURCE_ID; network operations require explicit loopback URL and password.\nOne JSON request on stdin, terminated by EOF. See README for configuration and limits."
        );
        return;
    }
    if args.len() != 1 || args[0] != "request" {
        eprintln!("Unknown command; use --help");
        std::process::exit(2);
    }
    let config = Config::from_env();
    let result = wire::install_signals()
        .and_then(|_| wire::read_request())
        .and_then(|bytes| execute(&bytes, &config));
    let ok = result.is_ok();
    let response = match result {
        Ok(data) => {
            json!({"schema_version":1,"source_id":source_id(Some(&config.source_id)).ok(),"ok":true,"data":data})
        }
        Err(e) => {
            json!({"schema_version":1,"source_id":source_id(Some(&config.source_id)).ok(),"ok":false,"error":{"kind":e.kind,"message":e.message}})
        }
    };
    let mut bytes = serde_json::to_vec(&response).expect("JSON envelope");
    bytes.push(b'\n');
    if wire::write_response(&bytes).is_err() || !ok {
        std::process::exit(1);
    }
}
