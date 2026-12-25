# web-configuration-management Specification

## Purpose

Defines the authenticated screens and backend endpoints through which the configuration records of clients, servers, client databases, connections and environments are listed, viewed, created, changed and deleted.

## Requirements

### Requirement: Configuration records can be browsed
A signed-in user SHALL be able to open a list page for Client, ClientDatabase, Connection, Server and Environment records. Each list SHALL show the existing records with their identifying fields and SHALL offer a link to create a record where creation is allowed and links to open each record.

#### Scenario: Lists show existing records
- **WHEN** a signed-in user opens the Client, ClientDatabase, Connection or Server list
- **THEN** the page lists every stored record of that kind with its identifying fields and a link to its detail page

#### Scenario: Empty list
- **WHEN** a signed-in user opens a list of a kind that has no records yet
- **THEN** the page loads without error, says there are no records, and still offers the link to create one

#### Scenario: Environment list order
- **WHEN** a signed-in user opens the Environment list
- **THEN** the three environments are listed in ascending sort order with their code and display name

#### Scenario: Navigation
- **WHEN** a signed-in user views any page of the application
- **THEN** the page offers links to the five lists, shows the signed-in username and offers a sign-out action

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

### Requirement: Existing records can be viewed and changed
The system SHALL provide a detail page and an edit page for every existing Client, ClientDatabase, Connection, Server and Environment record. A valid change SHALL be stored and shown; a change that breaks a rule SHALL change nothing, keep the entered values and show the error naming the offending value.

#### Scenario: Change a record
- **WHEN** a signed-in user submits valid changed values on the edit page of an existing record
- **THEN** the change is stored and the detail page shows the new values

#### Scenario: Invalid change
- **WHEN** a signed-in user submits a change that breaks a rule, such as a duplicate name or code or a forbidden value
- **THEN** nothing is changed, the form keeps the submitted values, and it shows the error naming the offending value

#### Scenario: Record not found
- **WHEN** a signed-in user opens a detail or edit page for a record that does not exist
- **THEN** the application answers with the not-found page rather than an internal error

#### Scenario: Change the record a connection points to
- **WHEN** a signed-in user changes the server, database or authentication method of an existing connection
- **THEN** the same rules as when adding a connection apply and the result is either stored or reported as an error without change

### Requirement: Records can be deleted only when unreferenced
The system SHALL offer a delete action with a confirmation step for Client, ClientDatabase, Connection and Server records, and SHALL refuse the deletion while other records still reference the record, showing an error that names what still references it and changing nothing.

#### Scenario: Delete an unreferenced record
- **WHEN** a signed-in user confirms deletion of a record that nothing references
- **THEN** the record is removed and no longer appears in its list

#### Scenario: Delete a referenced client
- **WHEN** a signed-in user tries to delete a client that still has a server, databases, connections or sources
- **THEN** the deletion is refused, nothing is removed, and the error names what still references the client

#### Scenario: Delete a referenced server
- **WHEN** a signed-in user tries to delete the server of a client that still has recorded databases
- **THEN** the deletion is refused, nothing is removed, and the error says the client still has databases

#### Scenario: Delete a referenced connection
- **WHEN** a signed-in user tries to delete a connection still used by a source
- **THEN** the deletion is refused, nothing is removed, and the error names the referencing source

#### Scenario: Deletion needs confirmation
- **WHEN** a signed-in user opens a delete action but does not confirm it
- **THEN** nothing is deleted

### Requirement: The Environment page only edits the fixed environments
The Environment pages SHALL list the existing DEV, QA and PROD environments and SHALL allow changing only their display name and sort order. The system SHALL NOT offer creating or deleting environments from the web application.

#### Scenario: Fixed environment set
- **WHEN** a signed-in user opens the Environment list or an Environment detail page
- **THEN** exactly the existing DEV, QA and PROD environments are shown and no create or delete action is offered

#### Scenario: Change an environment
- **WHEN** a signed-in user submits a new display name and an unused sort order for an environment
- **THEN** the change is stored and shown, and the environment codes remain DEV, QA and PROD

#### Scenario: Sort order already taken
- **WHEN** a signed-in user submits a sort order already used by another environment
- **THEN** nothing is changed and the error names the sort order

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

### Requirement: Connections are created through a wizard
The system SHALL create connections through a wizard of four steps:
1. Client, name and engine.
2. Server, port, database and encryption options.
3. Authentication method, login name and credential reference, with local vault references selectable for `Secret` authentication.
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

#### Scenario: Select a local secret
- **WHEN** a signed-in user configures a `Secret` connection and selects an existing local vault secret
- **THEN** the saved connection contains its non-secret reference and never the secret value

#### Scenario: Invalid values on save
- **WHEN** a signed-in user saves values that break a connection rule
- **THEN** nothing is stored, the wizard shows the step holding the offending value with the error naming it, and the other values are kept

### Requirement: The wizard can test before saving
On the review step the wizard SHALL offer a test of the entered values. It SHALL use a selected local vault secret for `Secret` authentication, or ask for a transient password when no local secret is selected; for `Integrated` it SHALL ask for the domain account and password. It SHALL show the outcome without storing anything.

#### Scenario: Successful test before saving
- **WHEN** a signed-in user tests the entered values on the review step with a selected local vault secret
- **THEN** the wizard shows success with the server version, stays on the review step and stores no connection or test result

#### Scenario: Failed test before saving
- **WHEN** the test on the review step fails
- **THEN** the wizard shows the failure category and message, keeps every entered non-secret value, and leaves transient password fields empty

#### Scenario: Test result is saved with the connection
- **WHEN** a signed-in user saves a connection right after testing the same values on the review step
- **THEN** the stored connection's latest test result is the outcome of that test

#### Scenario: Test without a selected local secret
- **WHEN** a signed-in user tests `Secret` authentication without selecting a local secret
- **THEN** the wizard asks for a transient password, uses it for that test only, and does not store or refill it

### Requirement: A connection can be saved without a successful test
The system SHALL allow saving a connection that was not tested or whose test failed. It SHALL state that the connection is saved untested or with a failed test.

#### Scenario: Save without testing
- **WHEN** a signed-in user saves a connection on the review step without testing it
- **THEN** the connection is stored as untested and its detail page says it has not been tested

#### Scenario: Save after a failed test
- **WHEN** a signed-in user saves a connection whose test on the review step failed
- **THEN** the connection is stored with the failed result, and its detail page shows the failure

### Requirement: A saved connection can be tested from its page
The connection detail page SHALL show the latest test result and SHALL offer a "Test connection" action. For `Secret` authentication, the action SHALL resolve the configured local vault reference when available and otherwise ask for a transient password; for SQL Server `Integrated` authentication it SHALL ask for the domain account and password. The action SHALL show and store the outcome.

#### Scenario: Test from the detail page
- **WHEN** a signed-in user runs the test from a connection page whose `Secret` reference resolves to a local vault secret
- **THEN** the page shows the outcome and the latest test result is updated without asking the user to type or revealing the secret

#### Scenario: Test from the detail page with a transient credential
- **WHEN** a signed-in user tests a connection whose credential reference is not available in the local vault
- **THEN** the page asks for the required transient credential, uses it for that test only, and leaves the field empty after submission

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
