# Keep mskmac separate from ordinary Jira access

The user clarified that mskmac integration is a separately installable local
extension, not a prerequisite for the ordinary Jira module. The shared reader,
context operations and attachment-preview contract must work with a standard
Jira connection without mskmac. Retain mskmac behind an explicitly selected
adapter; never use it as an implicit fallback or embed its machine-specific
behavior in the common UI.

At the time of this decision, the access executable implemented only the local
mskmac transport and fixtures. The subsequent extraction added the shared core,
standard HTTPS executable and optional local executable; see the transport
contract for reviewed compatibility and verification limits. Preserve the
working local profile during any separately selected migration.
