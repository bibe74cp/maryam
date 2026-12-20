# Spec Delta

## ADDED Requirements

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
