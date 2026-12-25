# connection-testing Specification

## Purpose

Lets a signed-in user prove that a connection reaches the real SQL Server or PostgreSQL database it describes, before or after saving it, without the credential used for the test ever being stored.

## Requirements

### Requirement: A connection can be tested against its database
The system SHALL test a connection by opening a connection from the backend to the described server, port and database with the described engine, authentication and encryption options, running a read-only query that changes nothing on the target, and closing the connection.

#### Scenario: Reachable SQL Server database
- **WHEN** a SQL Server connection with valid parameters and a correct login and password is tested
- **THEN** the test reports success with the server's product version and nothing on the target server is changed

#### Scenario: Reachable PostgreSQL database
- **WHEN** a PostgreSQL connection with valid parameters and a correct login and password is tested
- **THEN** the test reports success with the server's product version and nothing on the target server is changed

#### Scenario: No database named
- **WHEN** a connection without a database name is tested
- **THEN** the test connects to the engine's default database for the login and reports the outcome for the server

### Requirement: Unsaved parameters can be tested
The system SHALL allow testing connection parameters that have not been saved, and such a test SHALL NOT store or change any record.

#### Scenario: Test during creation
- **WHEN** a signed-in user tests parameters entered in the connection wizard before saving
- **THEN** the outcome is shown and no connection and no test result is stored

#### Scenario: Invalid unsaved parameters
- **WHEN** unsaved parameters that break a connection rule, such as an authentication method not allowed for the engine, are tested
- **THEN** no connection is attempted and the error names the offending value

### Requirement: A saved connection can be tested
The system SHALL allow testing a saved connection using its stored parameters, and SHALL store the outcome as the connection's latest test result.

#### Scenario: Test a saved connection
- **WHEN** a signed-in user tests a saved connection
- **THEN** the outcome is shown and stored as the latest test result with the time of the test

#### Scenario: Test of a missing connection
- **WHEN** a test is requested for a connection that does not exist
- **THEN** the answer is not-found and nothing is attempted or stored

### Requirement: The credential for a test is supplied for that test only
For `Secret` authentication the system SHALL use a configured local vault reference when it resolves successfully; otherwise it SHALL require the password to be supplied with each test. For SQL Server `Integrated` authentication it SHALL require a domain account and password for each test. A credential SHALL be used only for that test.

#### Scenario: Password required
- **WHEN** a `Secret` connection has no resolvable local vault reference and is tested without a password
- **THEN** no connection is attempted and the error says a password is needed for the test

#### Scenario: Test with a local reference
- **WHEN** a saved `Secret` connection with a resolvable local vault reference is tested without a password in the request
- **THEN** the system retrieves and uses the referenced password for that test without asking the user to supply it

#### Scenario: Integrated tested with a domain account
- **WHEN** a SQL Server `Integrated` connection is tested with a domain, user name and password
- **THEN** the test authenticates to the server with that Windows account and reports the outcome

#### Scenario: Credential not kept
- **WHEN** a test completes, successfully or not
- **THEN** the test credential is not retained in the test result, session, request cache or application file, and any transient credential must be supplied again for a later test

### Requirement: Test credentials never leak
The system SHALL NOT copy a credential used for a test into a database, session, cookie, application file, log, response or page. A credential intentionally stored in the local operating-system credential store SHALL remain only in that store.

#### Scenario: Failed test with a password
- **WHEN** a test fails after a transient or vault-resolved password was used
- **THEN** the response, the stored result, the logs and the re-shown form contain no part of the password

#### Scenario: Error message from the target server
- **WHEN** the target server's error text would include the supplied or resolved credential
- **THEN** the reported message omits it

#### Scenario: Local vault remains the only persistent copy
- **WHEN** a local vault secret is used for a connection test
- **THEN** no copy of its value is added to Maryam's database or test result

### Requirement: Failures are categorized
A failed test SHALL report one category with a short message that names no secret. The categories are: unreachable server, login failed, database not found, timeout, encryption or certificate problem, unsupported authentication, or other.

#### Scenario: Unknown host
- **WHEN** a connection whose server name does not resolve or does not accept connections on the port is tested
- **THEN** the test fails with the unreachable-server category

#### Scenario: Wrong password
- **WHEN** a connection is tested with a wrong password
- **THEN** the test fails with the login-failed category

#### Scenario: Missing database
- **WHEN** a connection naming a database that does not exist on the server is tested
- **THEN** the test fails with the database-not-found category

#### Scenario: Untrusted certificate
- **WHEN** a connection with encryption on and the server certificate not trusted is tested against a server with a self-signed certificate
- **THEN** the test fails with the encryption-or-certificate category

### Requirement: A test is bounded in time
The system SHALL abort a test that has not finished within a fixed time limit of at most 30 seconds, and report a timeout.

#### Scenario: Server does not answer
- **WHEN** a connection is tested against an address that accepts no answer within the time limit
- **THEN** the test ends with the timeout category within the limit and the backend keeps serving other requests

### Requirement: Managed identity connections are not tested yet
The system SHALL answer a test of a `ManagedIdentity` connection with the unsupported-authentication category without attempting a connection. If the connection is saved, it SHALL store that outcome.

#### Scenario: Test a managed identity connection
- **WHEN** a `ManagedIdentity` connection is tested
- **THEN** no connection is attempted and the outcome says this authentication method cannot be tested yet

### Requirement: Testing requires a signed-in user
The test endpoints SHALL require a valid session.

#### Scenario: Unauthenticated test
- **WHEN** a test endpoint is called without a valid session
- **THEN** it answers with status 401 and attempts no connection
