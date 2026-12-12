mod transport;

fn main() {
    tessera_jira_core::cli::run(
        "tessera-jira-access",
        env!("CARGO_PKG_VERSION"),
        "TESSERA_JIRA_URL: explicit HTTPS Jira origin, optionally a simple context path.\nTESSERA_JIRA_PROFILE: server-dc-v2 (required for production).\nTESSERA_JIRA_TOKEN: Server/Data Center personal access token (environment only).\nTESSERA_JIRA_MSKMAC is ignored by this executable.",
        transport::Https::from_env,
    );
}
