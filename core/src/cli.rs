use crate::{Backend, Error, OUTPUT_LIMIT, execute, read_request, response, validate_source_id};

pub fn run<T: crate::Transport>(
    name: &str,
    version: &str,
    adapter_help: &str,
    production: impl FnOnce() -> crate::Result<T>,
) {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    if args.len() == 1 && (args[0] == "--version" || args[0] == "version") {
        println!("{name} {version}");
        return;
    }
    if args.is_empty()
        || (args.len() == 1 && (args[0] == "--help" || args[0] == "-h" || args[0] == "help"))
    {
        println!(
            "{name}\n\nUsage: {name} request | --version | --help\n\nrequest: one version 1 JSON request on stdin (EOF required); one JSON response on stdout.\nOperations: capabilities, search, issue, context. All operations are read-only.\nTESSERA_JIRA_SOURCE_ID: required stable local identity label (not remote origin verification).\n{adapter_help}\nTESSERA_JIRA_FIXTURE_DIR: explicit offline fixture directory, with no production fallback.\nFixture search JQL: project = DEMO ORDER BY key ASC"
        );
        return;
    }
    if args.len() != 1 || args[0] != "request" {
        eprintln!("Unknown command; use --help");
        std::process::exit(2);
    }
    let source = std::env::var("TESSERA_JIRA_SOURCE_ID").ok();
    let source_id = validate_source_id(source.as_deref());
    let valid_source = source_id.as_ref().ok().copied();
    let result = source_id
        .and_then(|_| crate::install_signal_handlers())
        .and_then(|_| read_request())
        .and_then(|bytes| {
            crate::parse_request(&bytes)?;
            execute(&bytes, &Backend::from_env(production)?)
        });
    let mut value = response(result, valid_source);
    let mut bytes = serde_json::to_vec(&value).expect("JSON response");
    if bytes.len() > OUTPUT_LIMIT {
        value = response(
            Err(Error {
                kind: "output_limit",
                message: "Response exceeds 32 MiB".into(),
            }),
            valid_source,
        );
        bytes = serde_json::to_vec(&value).expect("JSON response");
    }
    bytes.push(b'\n');
    if crate::write_response(&bytes).is_err() {
        std::process::exit(1);
    }
    if value["ok"] != true {
        std::process::exit(1);
    }
}
