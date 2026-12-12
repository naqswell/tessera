# Independent installation

Implementation and installation are separate actions. No component installs
another, edits shell settings or connects to Jira on startup.

## Access executable only

Build the `access/` crate with Rust:

```sh
cargo build --locked --release --manifest-path access/Cargo.toml
access/target/release/tessera-jira-access --help
access/target/release/tessera-jira-access --version
```

Use that executable by explicit path, or independently install it when desired:

```sh
cargo install --locked --path access
```

This installs only the standard HTTPS access executable. It does not install
Neovim, the plugin, a local helper or credentials. Source builds require sibling
`core/`; the installed binary is standalone. Configure the explicit
`server-dc-v2` compatibility profile, HTTPS URL and PAT as documented in
`access/README.md`. Fixture-mode use requires no remote transport.

## Optional local mskmac adapter

Install this executable only for an environment that uses the existing helper:

```sh
cargo install --locked --path mskmac
```

It shares `core/` at build time and produces the standalone
`tessera-jira-mskmac` binary. Select that command explicitly in the chosen
editor profile and configure `TESSERA_JIRA_MSKMAC` there. It does not install or
configure the helper, credentials or network connection.

An older locally installed `tessera-jira-access` may still be the pre-separation
helper-backed build. Do not replace it with the new standard executable while
keeping its old helper-only profile. Build the new optional adapter, explicitly
select it for that profile, and verify source identity/read behavior separately.

## Neovim plugin only

Use the directory `nvim/` as a native package or plugin-manager entry. Existing
plugin management remains the user's choice. The plugin has no third-party Lua
dependencies and does not build the access executable.

Configure `profiles` and explicit canonical `projects` as documented in
`nvim/README.md`. Each profile supplies a protocol-compatible command, stable
source identity, environment and initial JQL. Project paths and transport
settings belong in user configuration.

No project binding means no Jira integration. A `false` binding disables a
subtree. Loading the plugin or running setup does not make a request.

## Different Jira systems

Profiles separate project configuration and source identity. They can use
different compatible executables or separately configured supported command
transports. Standard access supports the explicit Server/Data Center REST-v2
profile; the optional local adapter supports the existing `mskmac jira-api`
contract. Jira Cloud is not yet supported.

The current `mskmac` implementation targets a fixed remote Jira. Giving that
same command two source names does not make it connect to two servers. Configure
the actual supported transports independently before assigning production
profiles. There is no automatic endpoint fallback or generic HTTP proxy.

## Optional local handoff draft module

Build `handoff/` independently when local draft preparation is desired:

```sh
cargo build --locked --release --manifest-path handoff/Cargo.toml
```

Enable it only on selected editor profiles through `handoff.command` and
`handoff.env`, as documented by the plugin. Installing it does not enable
delivery or require native Inbox. Without it, issue reading and context
preparation remain usable.

For the synthetic demo, build both debug executables and run
`TESSERA_UI_CORE=/path/to/tessera-ui-core sh scripts/demo.sh --with-handoff`.
See the [offline walkthrough](../README.md#build-and-offline-demo).
All draft/context files in that demo are
temporary and removed on exit.

## Removal and updates

Remove the plugin using its existing package mechanism, or remove only its
runtime-path entry. Remove the executable separately if no consumers need it.
Neither step deletes saved context under the Neovim state directory.

Updates are explicit source/build/package actions. There is no background
updater or login service. Keep prior binaries and configuration if rollback is
needed; no automatic settings migration runs.
