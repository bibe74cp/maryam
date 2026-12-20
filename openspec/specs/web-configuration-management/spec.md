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
The system SHALL provide a create page for Client, ClientDatabase, Connection and Server records whose fields match the stored attributes. A valid submission SHALL store the record and open its detail page or list; an invalid submission SHALL store nothing, keep the entered values and show the error naming the offending value.

#### Scenario: Create a valid record
- **WHEN** a signed-in user submits valid values on the create page of a client, client database, connection or server
- **THEN** the record is stored and the user is shown the new record

#### Scenario: Invalid values
- **WHEN** a signed-in user submits values that break a rule, such as a duplicate client code, a client code with forbidden characters, or a blank display name
- **THEN** nothing is stored, the form keeps the submitted values, and it shows the error naming the offending value

#### Scenario: Server already assigned
- **WHEN** a signed-in user tries to record a server for a client that already has one or with a server name used by another client
- **THEN** nothing is stored and the error names the client or server involved

#### Scenario: Choices offered as selectors
- **WHEN** a signed-in user creates a client database or a connection
- **THEN** the database role, environment and authentication method are chosen from the allowed values, and existing clients and servers are chosen from the stored records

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
The system SHALL pass every page submission for creating, changing or deleting a record to backend API endpoints that require a valid session and apply the same validation rules as direct SQL calls, and SHALL display the returned errors on the page. API responses SHALL NOT contain passwords or secret values; a stored credential reference is metadata and may be shown.

#### Scenario: Same rules as direct SQL
- **WHEN** data that violates a client-registry or environment-topology rule is submitted from a page
- **THEN** the backend rejects it with the rule's error message and the database is unchanged

#### Scenario: Unauthenticated API call
- **WHEN** a create, change or delete API endpoint is called without a valid session
- **THEN** it answers with status 401 and changes nothing

#### Scenario: No secrets are returned
- **WHEN** a connection record is listed or returned by an API endpoint
- **THEN** the response contains the authentication method and any stored credential reference, but never a password or secret value
