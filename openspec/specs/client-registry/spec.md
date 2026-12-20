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
The system SHALL record connections to a client's server and databases by server, database and authentication method, and SHALL NOT store passwords or other secrets; where a secret is needed it SHALL hold only a reference to where the secret is kept.

#### Scenario: Record a connection
- **WHEN** a connection is recorded for a client's database
- **THEN** it holds the server, the database and a reference to its credential, and no secret value

#### Scenario: Secret supplied as value
- **WHEN** a connection is recorded with a password in place of a reference
- **THEN** the recording is rejected

### Requirement: Maryam records, it does not provision
The system SHALL treat the recorded servers, databases and connections as descriptions of existing infrastructure, and recording them SHALL NOT create or change anything on the client's server.

#### Scenario: Record a database that does not exist yet
- **WHEN** a client database is recorded
- **THEN** only the Maryam database changes and no connection to the client's server is required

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
