# Spec Delta

## MODIFIED Requirements

### Requirement: Connections are recorded without secrets
The system SHALL record connections to a client's server and databases by engine, server, port, database, authentication method, login name and encryption options. For `Secret` authentication it SHALL store only an encrypted password value and SHALL NOT store plaintext passwords or other secrets. Passwords typed for operations SHALL be stored only when a save or successful-operation transition requires it.

#### Scenario: Record a connection
- **WHEN** a connection is recorded for a client's database using `Secret` authentication
- **THEN** it holds the engine, server, database, login name and encrypted credential, and no plaintext password or credential reference

#### Scenario: Secret supplied as value
- **WHEN** a user records a `Secret` connection with its password
- **THEN** the application encrypts it before it reaches the database, and the database never receives it in plaintext

#### Scenario: Password typed for a test
- **WHEN** a password is supplied for a test or schema operation that fails
- **THEN** no part of it is stored with the connection or its test result

### Requirement: Changing how a connection is reached clears its test result
The system SHALL clear the latest test result when any value used to reach the database changes. These values are the engine, server, port, database, authentication method, login name, encrypted credential and encryption options. Renaming the connection alone SHALL keep the result.

#### Scenario: Server changed
- **WHEN** the server or the database of a tested connection is changed
- **THEN** the connection becomes untested

#### Scenario: Rename only
- **WHEN** only the name of a tested connection is changed
- **THEN** its latest test result is kept

#### Scenario: Server renamed for the client
- **WHEN** a client's server is renamed and its connections move to the new name
- **THEN** the moved connections become untested
