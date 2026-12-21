# client-registry Specification

## Purpose

Defines how clients, the server that hosts each client's databases and the connections used to reach them are recorded in the Maryam database, so that every other capability can refer to a single source of truth.

## Requirements

### Requirement: Clients are stored in the Maryam database
The system SHALL record each client in the Maryam database with a unique, stable identifier and a display name.

#### Scenario: Add a new client
- **WHEN** a client with an unused identifier is added
- **THEN** the client is stored and can be referenced by that identifier

#### Scenario: Duplicate client identifier
- **WHEN** a client is added with an identifier already in use
- **THEN** the addition is rejected and the error names the duplicated identifier

### Requirement: Client identifiers are safe for naming
The system SHALL restrict client identifiers to a format usable in SQL Server object names without quoting, and SHALL reject identifiers that do not conform.

#### Scenario: Invalid identifier
- **WHEN** a client is added with an identifier containing spaces or characters outside the allowed format
- **THEN** the addition is rejected and the error states the allowed format

### Requirement: One server per client
The system SHALL record exactly one server for each client, being the server on which that client's databases are deployed, and SHALL NOT allow the same server to be recorded for two clients.

#### Scenario: Client without a server
- **WHEN** a client's databases are described but the client has no server recorded
- **THEN** the description is rejected and the error identifies the client

#### Scenario: Server shared between clients
- **WHEN** a server already recorded for one client is recorded for another
- **THEN** the second recording is rejected and the error identifies both clients

### Requirement: Connections are recorded without secrets
The system SHALL record connections to a client's server and databases by engine, server, port, database, authentication method, login name and encryption options. It SHALL NOT store passwords or other secrets, including those typed to test a connection. Where a secret is needed it SHALL hold only a reference to where the secret is kept.

#### Scenario: Record a connection
- **WHEN** a connection is recorded for a client's database
- **THEN** it holds the engine, the server, the database and a reference to its credential, and no secret value

#### Scenario: Secret supplied as value
- **WHEN** a connection is recorded with a password in place of a reference
- **THEN** the recording is rejected

#### Scenario: Password typed for a test
- **WHEN** a password is supplied to test a connection
- **THEN** no part of it is stored with the connection or its test result

### Requirement: Maryam records, it does not provision
The system SHALL treat the recorded servers, databases and connections as descriptions of existing infrastructure. Recording them SHALL NOT create or change anything on the client's server. Testing a connection SHALL only read from the target.

#### Scenario: Record a database that does not exist yet
- **WHEN** a client database is recorded
- **THEN** only the Maryam database changes and no connection to the client's server is required

#### Scenario: Record a connection whose database is not reachable
- **WHEN** a connection is recorded for a database that does not exist yet or cannot be reached
- **THEN** it is stored, untested, and no connection to the client's server is attempted

#### Scenario: Test changes nothing on the target
- **WHEN** a connection is tested
- **THEN** nothing is created or changed on the client's server

### Requirement: Recorded clients, servers, connections and databases can be changed
The system SHALL allow an existing client, server, connection or client database to be changed through procedures that enforce the same rules as when it is added. A change that breaks a rule SHALL change nothing and report an error naming the offending value.

#### Scenario: Change a client
- **WHEN** the display name of a recorded client is changed to a valid value
- **THEN** the change is stored and the client keeps its identifier

#### Scenario: Change a client to an invalid identifier
- **WHEN** the identifier of a recorded client is changed to one already in use or to a value outside the allowed format
- **THEN** the change is rejected, nothing is changed, and the error names or describes the offending identifier

#### Scenario: Change a server name
- **WHEN** the server of a client is renamed to a name already recorded for another client
- **THEN** the change is rejected, nothing is changed, and the error identifies both clients

#### Scenario: Change a client database
- **WHEN** the name, role or environment of a recorded client database is changed to a value that breaks a client-registry rule
- **THEN** the change is rejected, nothing is changed, and the error identifies the offending value

#### Scenario: Change a connection
- **WHEN** the server, database, authentication method or credential reference of a recorded connection is changed
- **THEN** the same rules as when adding a connection apply, and a rejected change leaves the connection as it was

### Requirement: Recorded clients, servers, connections and databases can be removed
The system SHALL allow removing a recorded client, server, connection or client database only when no other recorded data references it, and SHALL refuse the removal otherwise with an error naming what still references it.

#### Scenario: Remove an unreferenced client
- **WHEN** a recorded client has no server, databases, connections or sources
- **THEN** the client is removed from the Maryam database

#### Scenario: Remove a client that is still referenced
- **WHEN** removal is requested for a client that still has a server, databases, connections or sources
- **THEN** the removal is refused, nothing is removed, and the error names what still references the client

#### Scenario: Remove a server that is still referenced
- **WHEN** removal is requested for a client's server while that client still has recorded databases
- **THEN** the removal is refused, nothing is removed, and the error says the client still has databases

#### Scenario: Remove a connection that is still referenced
- **WHEN** removal is requested for a connection still used by a recorded source
- **THEN** the removal is refused, nothing is removed, and the error names the referencing source

#### Scenario: Remove a client database
- **WHEN** removal is requested for a recorded client database
- **THEN** it is removed from the Maryam database, and only the Maryam database changes

### Requirement: Connections record their database engine
The system SHALL record for each connection the database engine it reaches. The engine SHALL be SQL Server or PostgreSQL. Any other value SHALL be rejected.

#### Scenario: Record a PostgreSQL connection
- **WHEN** a connection is recorded with the PostgreSQL engine and otherwise valid values
- **THEN** it is stored with the PostgreSQL engine

#### Scenario: Unsupported engine
- **WHEN** a connection is recorded or changed with an engine other than SQL Server or PostgreSQL
- **THEN** it is rejected, nothing is changed, and the error names the engine

#### Scenario: Existing connections
- **WHEN** the Maryam database is upgraded with connections already recorded
- **THEN** each of them becomes a SQL Server connection with encryption on and its other values unchanged

### Requirement: Authentication methods depend on the engine
The system SHALL allow `Integrated`, `Secret` and `ManagedIdentity` for SQL Server connections, and `Secret` and `ManagedIdentity` for PostgreSQL connections. It SHALL reject any other combination.

#### Scenario: Integrated on PostgreSQL
- **WHEN** a PostgreSQL connection is recorded or changed with the `Integrated` method
- **THEN** it is rejected, nothing is changed, and the error names the method and the engine

#### Scenario: Integrated on SQL Server
- **WHEN** a SQL Server connection is recorded with the `Integrated` method and no credential reference
- **THEN** it is stored

### Requirement: Connections record how to reach the database
The system SHALL record for each connection an optional port and whether encryption is used. It SHALL record whether the server certificate is trusted without validation. A port SHALL be a whole number from 1 to 65535. Without a port, the engine's default port applies.

#### Scenario: Port out of range
- **WHEN** a connection is recorded or changed with a port of 0 or above 65535
- **THEN** it is rejected, nothing is changed, and the error names the port

#### Scenario: Defaults
- **WHEN** a connection is recorded without stating a port or encryption options
- **THEN** it is stored without a port, with encryption on, and without trusting the server certificate blindly

### Requirement: User and password connections record the login name
The system SHALL record a login name for every `Secret` connection, and SHALL NOT record one for other methods. The login name is not a secret and may be shown.

#### Scenario: Secret without login name
- **WHEN** a `Secret` connection is recorded or changed without a login name, or with a blank one
- **THEN** it is rejected, nothing is changed, and the error names the connection

#### Scenario: Login name for another method
- **WHEN** an `Integrated` or `ManagedIdentity` connection is recorded with a login name
- **THEN** it is rejected and the error names the connection

### Requirement: A connection keeps its latest test result
The system SHALL keep for each connection the result of its latest test. The result holds when the test ran, whether it succeeded, the failure category and a message without secrets. A connection never tested SHALL show that it is untested.

#### Scenario: Result recorded
- **WHEN** a saved connection is tested
- **THEN** its latest test result is replaced by the outcome of that test

#### Scenario: New connection is untested
- **WHEN** a connection is recorded
- **THEN** it has no test result and is reported as untested

### Requirement: Changing how a connection is reached clears its test result
The system SHALL clear the latest test result when any value used to reach the database changes. These values are the engine, server, port, database, authentication method, login name, credential reference and encryption options. Renaming the connection alone SHALL keep the result.

#### Scenario: Server changed
- **WHEN** the server or the database of a tested connection is changed
- **THEN** the connection becomes untested

#### Scenario: Rename only
- **WHEN** only the name of a tested connection is changed
- **THEN** its latest test result is kept

#### Scenario: Server renamed for the client
- **WHEN** a client's server is renamed and its connections move to the new name
- **THEN** the moved connections become untested
