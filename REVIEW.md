# Agent: UX and implementation review

- A 35-cell start screen previously needed another page for an extra module.
  Pair compatible activity controls without hiding Changes, Review or Jira.
  At 20×12 forced Desktop left five cells after the activity rail. The host
  now collapses that rail below 35 columns. Native pointer checks assert
  a 20-cell panel and working Back after resize.
- The source, registry and panel are host-owned. Reading a retained Jira
  issue is a projection of its key and title, scoped to the same root.
  Agent has no access to Jira context bytes or delivery state. The editor
  adapter can use the existing Review assignment picker.
- Only the matching session contributes status and messages. No session
  inference from shell focus, no provider launch and no polling. A waiting
  state requires positive evidence from an adapter. UI callbacks check
  reader lifetime, tab change and revision before applying results.
- A changed assignment initially looked like an uncertain delivery. The
  preflight conflict now blocks submission and refreshes the recipient.
  Tested by rebinding between preview and submit: zero fixture POSTs.
  A separate lost-response exercise with the Rust runtime and local
  Inbox double produced identical requests on explicit retry and one
  logical message. Native acceptance is not agent acknowledgement.
- New runtime state is confined to existing capture metadata and receipts.
  Rust tests check unmatched assignments, opt-in capture, conflicting
  message bodies, retry identity and unchanged project bytes. No snapshot
  commit, new queue, background resend or shell input is involved.
- The mobile fixtures exercise real Neovim mouse input and mock delivery.
  Desktop fixtures exercise the registry and panel mouse controls. No
  physical phone or live provider was used.
