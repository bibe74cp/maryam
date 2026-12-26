# Connection Schema Discovery Specification

## Purpose

Lets signed-in users browse a saved database connection's tables and columns and explicitly synchronize selected tables into warehouse metadata.

## Requirements

### Requirement: Saved connections offer table discovery
The connection detail page SHALL offer a "Browse tables" action for SQL Server and PostgreSQL. Discovery SHALL read only visible user base tables and their columns from the connection's effective database, exclude system tables and views, and change neither the source database nor Maryam metadata or the latest connection test result.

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

### Requirement: Tables can be selected independently
The browser SHALL provide a labeled checkbox per schema-qualified table and SHALL allow selecting one or more tables across schemas. It SHALL show a synchronization checkbox for every discovered column. For a new table, `IsSynchronized` SHALL initially be true for every source primary-key column and false for every other column; primary-key columns SHALL remain checked and non-editable. For a registered table, the browser SHALL show the saved `IsSynchronized` values. Only Save / Sync SHALL persist changed values, and it SHALL synchronize all freshly discovered columns of each selected table. Changing a Source SHALL NOT persist table or column choices.

#### Scenario: Same table name in different schemas
- **WHEN** the browser lists sales.Orders and archive.Orders and the user checks only sales.Orders
- **THEN** only sales.Orders is included in the requested synchronization

#### Scenario: Existing and new tables
- **WHEN** a Source is chosen after discovery
- **THEN** its already registered visible tables are marked and initially checked, while other visible tables are unchecked
- **AND** switching Source rebuilds those initial table selections without storing changes

#### Scenario: First selection of a new table
- **WHEN** a user selects a table that is not yet registered in the chosen Source
- **THEN** every discovered column is shown with its synchronization choice initially true for primary-key columns and false for other columns
- **AND** primary-key columns are checked and cannot be unchecked
- **AND** a user may check or uncheck each non-key column independently

#### Scenario: Existing column synchronization choices
- **WHEN** a user selects a Source that already contains a discovered table
- **THEN** the browser shows the stored synchronization choice for each registered column
- **AND** newly discovered columns default to true if they are primary-key columns and false otherwise
- **AND** primary-key columns remain checked and non-editable

#### Scenario: Synchronize all columns with chosen flags
- **WHEN** the user saves a selected table after changing one or more non-key column choices
- **THEN** synchronization stores every freshly discovered column
- **AND** each column's `IsSynchronized` value reflects its checked state
- **AND** each column's `IsKey` value continues to describe source primary-key membership independently

#### Scenario: No table selected
- **WHEN** all tables are unchecked
- **THEN** Save / Sync is unavailable and a direct synchronization request with no selected tables is rejected without creating a Source

### Requirement: A synchronization targets a Source of the connection
The browser SHALL allow choosing an existing Source linked to the saved connection and its client or entering a name for a new Source. New Sources SHALL derive their client, connection and source type from the saved connection and SHALL be created only on successful Save / Sync.

#### Scenario: Choose an existing Source
- **WHEN** the user opens the Source selector
- **THEN** it lists only Sources for this connection and its client whose type matches the connection's database engine

#### Scenario: Create a Source with selected tables
- **WHEN** the user supplies a valid unused Source name and successfully synchronizes selected tables
- **THEN** the Source and selected table metadata are committed together

#### Scenario: Invalid Source target
- **WHEN** a request names another connection's Source, another client's Source, a mismatched source type or an already-used new Source name
- **THEN** it is rejected with a meaningful error and no metadata is changed

### Requirement: New tables have an explicit landing scope
For each new selected table the browser SHALL offer COMMON or ENVIRONMENT landing scope, initially COMMON. Existing registered tables SHALL retain their landing scope during synchronization.

#### Scenario: Choose scopes
- **WHEN** the user synchronizes two new tables, leaving one at COMMON and choosing ENVIRONMENT for the other
- **THEN** each is stored with its displayed chosen scope

#### Scenario: Refresh a registered table
- **WHEN** a registered ENVIRONMENT table is synchronized
- **THEN** it retains ENVIRONMENT rather than taking the default for new tables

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

### Requirement: Discovery endpoints are authenticated and failures are explicit
Source listing, discovery and synchronization endpoints SHALL require a valid session and return not-found for a missing connection. Each external metadata-read phase SHALL complete or abort within 30 seconds and close its resources. Permission, connectivity, timeout and unsupported-operation failures SHALL be shown without presenting partial discovery as a successful complete result.

#### Scenario: Missing session or connection
- **WHEN** an endpoint is called without a valid session, or with a valid session for a nonexistent connection
- **THEN** it answers 401 or 404 respectively and attempts no external connection or metadata write

#### Scenario: Failure or timeout
- **WHEN** a metadata query fails, lacks required permissions or exceeds its time limit
- **THEN** the operation reports a sanitized failure, closes external resources and commits no metadata
- **AND** the backend remains available and the connection's latest test result is unchanged
