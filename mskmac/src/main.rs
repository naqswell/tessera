mod transport;

use std::{ffi::OsString, time::Instant};
use tessera_jira_core::{Result, Transport};

struct Mskmac(OsString);

impl Transport for Mskmac {
    fn get(&self, path: &str, deadline: Instant, cap: usize) -> Result<Vec<u8>> {
        transport::run(&self.0, path, deadline, cap)
    }
    fn adapter(&self) -> &'static str {
        "mskmac-jira-api"
    }
    fn profile(&self) -> &'static str {
        "rest-v2-command"
    }
}

fn main() {
    tessera_jira_core::cli::run(
        "tessera-jira-mskmac",
        env!("CARGO_PKG_VERSION"),
        "TESSERA_JIRA_MSKMAC: executable path (default: mskmac); invoked only by this optional adapter.",
        || {
            Ok(Mskmac(
                std::env::var_os("TESSERA_JIRA_MSKMAC").unwrap_or_else(|| "mskmac".into()),
            ))
        },
    );
}
