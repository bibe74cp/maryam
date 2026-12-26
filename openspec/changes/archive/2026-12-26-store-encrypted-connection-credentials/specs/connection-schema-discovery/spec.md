# Spec Delta

## MODIFIED Requirements

### Requirement: Saved connections offer table discovery
The connection detail page SHALL offer a "Browse tables" action for SQL Server and PostgreSQL. Discovery SHALL read only visible user base tables and their columns from the connection's effective database, exclude system tables and views, and change neither the source database nor Maryam metadata except that a password supplied for a legacy `Secret` connection SHALL be encrypted and saved after discovery succeeds; the latest connection test result SHALL remain unchanged.

#### Scenario: Browse either supported engine
- **WHEN** a signed-in user browses a saved SQL Server or PostgreSQL connection with valid credentials
- **THEN** the browser shows the effective database and its visible user tables grouped by schema
- **AND** expanding a table shows its column names, data types including applicable length or precision and scale, nullability, ordinal positions and primary-key membership

#### Scenario: Empty database
- **WHEN** discovery succeeds but no user tables are visible to the supplied account
- **THEN** the browser shows an explicit empty state rather than a failure or a claim that inaccessible tables do not exist

#### Scenario: Default database
- **WHEN** the saved connection does not specify a database
- **THEN** discovery uses the same default database as connection testing and displays its resolved name

#### Scenario: Legacy password retained after successful discovery
- **WHEN** a user supplies a password for a legacy `Secret` connection and discovery succeeds
- **THEN** the password is saved only as authenticated ciphertext and discovery does not change source data, synchronized metadata, or the latest test result

### Requirement: Synchronization is explicit and uses current discovery
Only Save / Sync SHALL persist discovered metadata. The backend SHALL re-read selected tables from the saved connection using its encrypted password for `Secret` authentication or fresh per-request credentials for other supported methods, reject missing selected tables or a changed effective database, and synchronize the current definitions rather than trusting submitted column definitions. An explicitly supplied `Secret` password SHALL be saved encrypted only after Save / Sync succeeds. Unchecking a table SHALL NOT delete or disable it.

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

#### Scenario: Supplied credential retained only after sync success
- **WHEN** Save / Sync uses a supplied password for a legacy `Secret` connection
- **THEN** the password is encrypted and retained only if the synchronization succeeds, and remains unretained if it fails

### Requirement: Discovery credentials are transient
Discovery and Save / Sync SHALL use the saved encrypted password for `Secret` authentication when available, or request a password for a legacy connection. A newly supplied password SHALL be retained encrypted only after the operation succeeds. Plaintext credentials SHALL NOT be cached between operations, logged, returned or filled back into forms. `Integrated` authentication SHALL request credentials for each operation. ManagedIdentity SHALL be reported as unsupported without attempting a connection.

#### Scenario: Separate discovery and synchronization requests
- **WHEN** a user discovers tables and then synchronizes them for a connection with a saved encrypted password
- **THEN** each operation decrypts and uses the password without exposing it, and no plaintext password is retained between requests

#### Scenario: Secret reference is missing or unavailable
- **WHEN** a `Secret` connection has no saved encrypted password and discovery or synchronization is requested without a password
- **THEN** the operation asks for a password and makes no external connection until one is supplied

#### Scenario: Integrated authentication
- **WHEN** a user discovers or synchronizes tables for a SQL Server `Integrated` connection
- **THEN** the operation requests the domain, Windows user name and password for that request only

#### Scenario: Target error contains a credential
- **WHEN** discovery or synchronization fails with a target error that contains a supplied or decrypted password or account
- **THEN** the displayed error, response and logs contain none of those credential values

#### Scenario: Unsupported authentication
- **WHEN** a ManagedIdentity connection's browser is opened or its discovery endpoint is called
- **THEN** it explains that schema discovery does not support this method yet and attempts no external connection
