# Optional project-scoped Jira profiles

The user requires Jira to be configured selectively per project, including
different Jira systems and projects with no Jira connection.

The editor owns explicit project-root to profile bindings. The most specific
canonical containing root wins, including disabled entries. Missing bindings
mean no integration. The access module remains independent of projects and
receives one explicit source/transport configuration per invocation.

Open panels and immutable context snapshots retain project and Jira source
identity. Changing the current project cannot reroute pending requests or
reinterpret an existing issue key. Profiles are trusted user configuration,
not automatically executed repository configuration.

A source label alone cannot change the existing fixed-origin transport.
Different Jira systems require appropriately configured supported transports.
