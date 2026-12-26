# Spec Delta

## MODIFIED Requirements

### Requirement: The credential for a test is supplied for that test only
For `Secret` authentication the system SHALL use a saved encrypted password when available and SHALL require a password for a legacy connection that has no saved password. A password supplied for a saved connection SHALL be retained encrypted only after a successful test. For SQL Server `Integrated` authentication it SHALL require a domain account and password for each test. Plaintext credentials SHALL be used only for the operation.

#### Scenario: Password required
- **WHEN** a `Secret` connection has no saved encrypted password and is tested without a password
- **THEN** no connection is attempted and the error says a password is needed for the test

#### Scenario: Test with a local reference
- **WHEN** a legacy `Secret` connection has only a local credential reference and is tested without a password in the request
- **THEN** the system asks the user to re-enter the password instead of resolving the reference

#### Scenario: Legacy credential retained after success
- **WHEN** a user tests a saved `Secret` connection with no encrypted password and the test succeeds
- **THEN** the system stores the supplied password encrypted for future operations

#### Scenario: Credential not kept
- **WHEN** a test of a saved `Secret` connection fails after the user supplied its password
- **THEN** the password is used only for that test and is not stored

#### Scenario: Integrated tested with a domain account
- **WHEN** a SQL Server `Integrated` connection is tested with a domain, user name and password
- **THEN** the test authenticates to the server with that Windows account and reports the outcome without retaining those credentials

### Requirement: Test credentials never leak
The system SHALL NOT copy a plaintext credential used for a test into a test result, session, cookie, application file, log, response or page. A password explicitly saved for a `Secret` connection MAY be persisted only as authenticated ciphertext in the Maryam database.

#### Scenario: Failed test with a password
- **WHEN** a test fails after a transient or decrypted password was used
- **THEN** the response, the stored result, the logs and the re-shown form contain no part of the password

#### Scenario: Error message from the target server
- **WHEN** the target server's error text would include the supplied or decrypted credential
- **THEN** the reported message omits it

#### Scenario: Local vault remains the only persistent copy
- **WHEN** a successful test retains a supplied `Secret` password
- **THEN** only authenticated ciphertext is stored in the Maryam database and no password value is exposed by the test result or connection response
