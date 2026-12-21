# Spec Delta

## ADDED Requirements

### Requirement: Connections are created through a wizard
The system SHALL create connections through a wizard of four steps:
1. Client, name and engine.
2. Server, port, database and encryption options.
3. Authentication method, login name and credential reference.
4. Review, with an optional test and the save action.

Each step SHALL keep the values already entered when moving forward or back.

#### Scenario: Walk through the wizard
- **WHEN** a signed-in user completes the steps with valid values and saves on the review step
- **THEN** the connection is stored and the user is shown the new connection

#### Scenario: Go back without losing values
- **WHEN** a signed-in user returns to an earlier step of the wizard
- **THEN** the values entered in every step, except any password, are still filled in

#### Scenario: Choices follow the engine
- **WHEN** a signed-in user has chosen PostgreSQL in the first step
- **THEN** the authentication step offers only the methods allowed for PostgreSQL, and the port hint shows PostgreSQL's default port

#### Scenario: Invalid values on save
- **WHEN** a signed-in user saves values that break a connection rule
- **THEN** nothing is stored, the wizard shows the step holding the offending value with the error naming it, and the other values are kept

### Requirement: The wizard can test before saving
On the review step the wizard SHALL offer a test of the entered values. It SHALL ask for the password, or for `Integrated` the domain account and password, needed for that test. It SHALL show the outcome without storing anything.

#### Scenario: Successful test before saving
- **WHEN** a signed-in user tests the entered values with a correct password on the review step
- **THEN** the wizard shows success with the server version, stays on the review step and stores nothing

#### Scenario: Failed test before saving
- **WHEN** the test on the review step fails
- **THEN** the wizard shows the failure category and message, keeps every entered value except the password, and offers to go back to the steps to correct them

#### Scenario: Test result is saved with the connection
- **WHEN** a signed-in user saves a connection right after testing the same values on the review step
- **THEN** the stored connection's latest test result is the outcome of that test

### Requirement: A connection can be saved without a successful test
The system SHALL allow saving a connection that was not tested or whose test failed. It SHALL state that the connection is saved untested or with a failed test.

#### Scenario: Save without testing
- **WHEN** a signed-in user saves a connection on the review step without testing it
- **THEN** the connection is stored as untested and its detail page says it has not been tested

#### Scenario: Save after a failed test
- **WHEN** a signed-in user saves a connection whose test on the review step failed
- **THEN** the connection is stored with the failed result, and its detail page shows the failure

### Requirement: A saved connection can be tested from its page
The connection detail page SHALL show the latest test result and SHALL offer a "Test connection" action. The action SHALL ask for the credential the test needs, run the test on the stored values and show and store the outcome.

#### Scenario: Test from the detail page
- **WHEN** a signed-in user runs the test from a connection's detail page with the needed credential
- **THEN** the page shows the outcome and the latest test result is updated

#### Scenario: Latest result in the list
- **WHEN** a signed-in user opens the Connection list
- **THEN** each connection shows its engine and whether its latest test succeeded, failed or never ran

#### Scenario: Managed identity on the detail page
- **WHEN** a signed-in user opens the detail page of a `ManagedIdentity` connection
- **THEN** the page says that this authentication method cannot be tested yet

### Requirement: Password fields are never filled back
Every page that asks for a test password or domain account password SHALL show it as a password field. It SHALL NOT fill it back in after a submission, carry it to another step, or keep it in the session or in a cookie.

#### Scenario: Page shown again after a test
- **WHEN** a page with a test credential field is shown again after a test or an error
- **THEN** the password field is empty

## MODIFIED Requirements

### Requirement: New records can be created from pages
The system SHALL provide a create page for Client, ClientDatabase and Server records, and the connection wizard for Connection records, whose fields match the stored attributes. A valid submission SHALL store the record and open its detail page or list. An invalid submission SHALL store nothing, keep the entered values and show the error naming the offending value.

#### Scenario: Create a valid record
- **WHEN** a signed-in user submits valid values on the create page of a client, client database or server, or saves valid values in the connection wizard
- **THEN** the record is stored and the user is shown the new record

#### Scenario: Invalid values
- **WHEN** a signed-in user submits values that break a rule, such as a duplicate client code, a client code with forbidden characters, or a blank display name
- **THEN** nothing is stored, the form keeps the submitted values, and it shows the error naming the offending value

#### Scenario: Server already assigned
- **WHEN** a signed-in user tries to record a server for a client that already has one or with a server name used by another client
- **THEN** nothing is stored and the error names the client or server involved

#### Scenario: Choices offered as selectors
- **WHEN** a signed-in user creates a client database or a connection
- **THEN** the database role, environment, database engine and authentication method are chosen from the allowed values, and existing clients and servers are chosen from the stored records

#### Scenario: Secret refused in connection
- **WHEN** a signed-in user submits a connection with an authentication method of Secret and a credential reference that is not a reference in the required form
- **THEN** nothing is stored and the error is shown without repeating the submitted reference value

### Requirement: Changes go through authenticated backend endpoints
The system SHALL pass every page submission for creating, changing, deleting or testing a record to backend API endpoints. The endpoints SHALL require a valid session, apply the same validation rules as direct SQL calls, and return errors that the page displays. API responses SHALL NOT contain passwords or secret values. A stored credential reference, login name and test result are metadata and may be shown.

#### Scenario: Same rules as direct SQL
- **WHEN** data that violates a client-registry or environment-topology rule is submitted from a page
- **THEN** the backend rejects it with the rule's error message and the database is unchanged

#### Scenario: Unauthenticated API call
- **WHEN** a create, change, delete or test API endpoint is called without a valid session
- **THEN** it answers with status 401 and changes nothing

#### Scenario: No secrets are returned
- **WHEN** a connection record is listed or returned by an API endpoint, or a test outcome is returned
- **THEN** the response contains the engine, authentication method, login name, any stored credential reference and the latest test result, but never a password or secret value
