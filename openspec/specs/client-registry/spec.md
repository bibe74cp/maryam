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
