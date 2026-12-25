# Spec Delta

## MODIFIED Requirements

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
- **THEN** the values entered in every step, except any transient password, are still filled in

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
