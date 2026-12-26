# Spec Delta

## MODIFIED Requirements

### Requirement: New records can be created from pages
The system SHALL provide a create page for Client, ClientDatabase and Server records, and the connection wizard for Connection records, whose fields match the stored attributes. A valid submission SHALL store the record and open its detail page or list. An invalid submission SHALL store nothing, keep the entered non-secret values and show the error naming the offending value; password fields SHALL be cleared.

#### Scenario: Create a valid record
- **WHEN** a signed-in user submits valid values on the create page of a client, client database or server, or saves valid values in the connection wizard
- **THEN** the record is stored and the user is shown the new record

#### Scenario: Invalid values
- **WHEN** a signed-in user submits values that break a rule, such as a duplicate client code, a client code with forbidden characters, or a blank display name
- **THEN** nothing is stored, the form keeps the submitted non-secret values, clears passwords, and shows the error naming the offending value

#### Scenario: Server already assigned
- **WHEN** a signed-in user tries to record a server for a client that already has one or with a server name used by another client
- **THEN** nothing is stored and the error names the client or server involved

#### Scenario: Choices offered as selectors
- **WHEN** a signed-in user creates a client database or a connection
- **THEN** the database role, environment, database engine and authentication method are chosen from the allowed values, and existing clients and servers are chosen from the stored records

#### Scenario: Secret refused in connection
- **WHEN** a signed-in user submits a new `Secret` connection without a password
- **THEN** nothing is stored and the wizard asks for the password without echoing any submitted credential value

### Requirement: Changes go through authenticated backend endpoints
The system SHALL pass every page submission for creating, changing, deleting or testing a record to backend API endpoints. The endpoints SHALL require a valid session, apply the same validation rules as direct SQL calls, and return errors that the page displays. API responses SHALL NOT contain plaintext passwords, ciphertext or other secret values. A stored-credential indicator, login name and test result are non-secret metadata and may be shown.

#### Scenario: Same rules as direct SQL
- **WHEN** data that violates a client-registry or environment-topology rule is submitted from a page
- **THEN** the backend rejects it with the rule's error message and the database is unchanged

#### Scenario: Unauthenticated API call
- **WHEN** a create, change, delete or test API endpoint is called without a valid session
- **THEN** it answers with status 401 and changes nothing

#### Scenario: No secrets are returned
- **WHEN** a connection record is listed or returned by an API endpoint, or a test outcome is returned
- **THEN** the response contains the engine, authentication method, login name, credential-presence status and latest test result, but never a password or ciphertext

### Requirement: Existing records can be viewed and changed
The system SHALL provide a detail page and an edit page for every existing Client, ClientDatabase, Connection, Server and Environment record. A valid change SHALL be stored and shown; a change that breaks a rule SHALL change nothing, keep the entered non-secret values and show the error naming the offending value. Password fields SHALL be cleared after submission.

#### Scenario: Change a record
- **WHEN** a signed-in user submits valid changed values on the edit page of an existing record
- **THEN** the change is stored and the detail page shows the new values

#### Scenario: Invalid change
- **WHEN** a signed-in user submits a change that breaks a rule, such as a duplicate name or code or a forbidden value
- **THEN** nothing is changed, the form keeps the submitted non-secret values, clears passwords, and shows the error naming the offending value

#### Scenario: Record not found
- **WHEN** a signed-in user opens a detail or edit page for a record that does not exist
- **THEN** the application answers with the not-found page rather than an internal error

#### Scenario: Change the record a connection points to
- **WHEN** a signed-in user changes the server, database or authentication method of an existing connection
- **THEN** the same rules as when adding a connection apply and the result is either stored or reported as an error without change

#### Scenario: Keep an existing encrypted credential
- **WHEN** a signed-in user edits a connection that already has an encrypted password and leaves the replacement password blank
- **THEN** the existing encrypted password is retained without being returned to the page

#### Scenario: Replace a legacy credential
- **WHEN** a signed-in user saves an edited legacy `Secret` connection
- **THEN** the wizard requires a replacement password, stores it encrypted, and clears the legacy reference

### Requirement: Connections are created through a wizard
The system SHALL create connections through a wizard of four steps:
1. Client, name and engine.
2. Server, port, database and encryption options.
3. Authentication method and login name.
4. Review, with an optional test and the save action; a `Secret` password SHALL be entered only for the requested test or save.

Each step SHALL keep the values already entered except plaintext passwords, which SHALL NOT be carried between steps or requests.

#### Scenario: Walk through the wizard
- **WHEN** a signed-in user completes the steps with valid values and supplies the required `Secret` password on the review step
- **THEN** the connection is stored with its password encrypted and the user is shown the new connection

#### Scenario: Go back without losing values
- **WHEN** a signed-in user returns to an earlier step
- **THEN** the entered non-secret values remain filled in, and any password field is empty

#### Scenario: Choices follow the engine
- **WHEN** a signed-in user has chosen PostgreSQL in the first step
- **THEN** the authentication step offers only the methods allowed for PostgreSQL, and the port hint shows PostgreSQL's default port

#### Scenario: Select a local secret
- **WHEN** a signed-in user creates a `Secret` connection
- **THEN** the wizard requests the password as a password field on the review step and never shows it as a reference or fills it back in

#### Scenario: Invalid values on save
- **WHEN** a signed-in user saves values that break a connection rule
- **THEN** nothing is stored, the wizard shows the step holding the offending value with the error naming it, and retains only the non-secret values

### Requirement: The wizard can test before saving
On the review step the wizard SHALL offer a test of the entered values. It SHALL request a password for `Secret` authentication and a domain account and password for `Integrated` authentication. A test of an unsaved connection SHALL show the outcome without storing a connection, credential or test result.

#### Scenario: Successful test before saving
- **WHEN** a signed-in user tests the entered values on the review step with a valid `Secret` password
- **THEN** the wizard shows success with the server version, stays on the review step and stores no connection, credential or test result

#### Scenario: Failed test before saving
- **WHEN** the test on the review step fails
- **THEN** the wizard shows the failure category and message, keeps every entered non-secret value, and leaves transient password fields empty

#### Scenario: Test result is saved with the connection
- **WHEN** a signed-in user tests and then saves the same connection parameters, supplying the `Secret` password again for the save
- **THEN** the stored connection's latest test result is the outcome of that test and its password is stored encrypted

#### Scenario: Test without a selected local secret
- **WHEN** a signed-in user completes a test of an unsaved connection
- **THEN** the password field is empty and the user must enter the password again to save the connection

### Requirement: A saved connection can be tested from its page
The connection detail page SHALL show the latest test result and SHALL offer a "Test connection" action. For `Secret` authentication, the action SHALL use the saved encrypted password when available and otherwise request a password for a legacy connection; for SQL Server `Integrated` authentication it SHALL ask for the domain account and password. A supplied password SHALL be retained encrypted only after a successful test. The action SHALL show and store the outcome.

#### Scenario: Test from the detail page
- **WHEN** a signed-in user tests a connection with a saved encrypted `Secret` password
- **THEN** the page shows the outcome and updates the latest test result without asking the user to type or revealing the password

#### Scenario: Test from the detail page with a transient credential
- **WHEN** a signed-in user tests a legacy connection that has no encrypted password
- **THEN** the page asks for the password, uses it for the test, leaves the field empty after submission, and stores it encrypted only if the test succeeds

#### Scenario: Latest result in the list
- **WHEN** a signed-in user opens the Connection list
- **THEN** each connection shows its engine and whether its latest test succeeded, failed or never ran

#### Scenario: Managed identity on the detail page
- **WHEN** a signed-in user opens the detail page of a `ManagedIdentity` connection
- **THEN** the page says that this authentication method cannot be tested yet

### Requirement: Password fields are never filled back
Every page that asks for a connection password or domain account password SHALL show it as a password field. It SHALL NOT fill it back in after a submission, carry it to another step or request, or keep plaintext in the session or in a cookie.

#### Scenario: Page shown again after a test
- **WHEN** a page with a connection password field is shown again after a test, save or error
- **THEN** the password field is empty
