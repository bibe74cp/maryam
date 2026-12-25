# Spec Delta

## MODIFIED Requirements

### Requirement: Synchronization is explicit and uses current discovery
Only Save / Sync SHALL persist discovered metadata. The backend SHALL re-read selected tables from the saved connection using a freshly resolved local vault secret for `Secret` authentication or fresh per-request credentials for other supported methods, reject missing selected tables or a changed effective database, and synchronize the current definitions rather than trusting submitted column definitions. Unchecking a table SHALL NOT delete or disable it.

#### Scenario: Save selected tables
- **WHEN** Save / Sync succeeds for checked tables
- **THEN** their current metadata is committed and the browser reports counts of added and changed tables and columns, including a no-change outcome on an identical repeat
- **AND** no background refresh is scheduled

#### Scenario: Table removed after browsing
- **WHEN** a checked table is no longer visible when Save / Sync re-reads the database
- **THEN** the operation fails explicitly and no metadata is committed

#### Scenario: Default database changed
- **WHEN** Save / Sync resolves a different effective database from the one displayed when the user selected tables
- **THEN** synchronization is refused and the user is told to browse again

### Requirement: Discovery credentials are transient
Discovery and Save / Sync SHALL resolve the configured local vault reference for `Secret` authentication without requesting or exposing its password; other supported authentication methods SHALL request their credentials for each operation. Credentials SHALL NOT be cached between operations, logged, returned or filled back into forms. ManagedIdentity SHALL be reported as unsupported without attempting a connection.

#### Scenario: Separate discovery and synchronization requests
- **WHEN** a user discovers tables and then synchronizes them
- **THEN** each operation obtains its own credential from the local vault or from transient form input, and every transient password field is empty after submission

#### Scenario: Secret reference is missing or unavailable
- **WHEN** a Secret-authenticated connection has no local vault reference or its reference cannot be resolved
- **THEN** the operation asks for a transient password when allowed, or reports an explicit missing-secret error without attempting a connection

#### Scenario: Integrated authentication
- **WHEN** a user discovers or synchronizes tables for a SQL Server Integrated connection
- **THEN** the operation requests the domain, Windows user name and password for that request only

#### Scenario: Target error contains a credential
- **WHEN** discovery or synchronization fails with a target error that contains a supplied or vault-resolved password or account
- **THEN** the displayed error, response and logs contain none of those credential values

#### Scenario: Unsupported authentication
- **WHEN** a ManagedIdentity connection's browser is opened or its discovery endpoint is called
- **THEN** it explains that schema discovery does not support this method yet and attempts no external connection
