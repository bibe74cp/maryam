# Spec Delta

## MODIFIED Requirements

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
