# Spec Delta

## MODIFIED Requirements

### Requirement: The frontend shows the state of the backend
The system SHALL provide a frontend home page, styled with the project's UI library, that shows signed-in users whether the backend and the database are up, obtained from the backend health endpoint.

#### Scenario: Backend and database up
- **WHEN** the home page is opened by a signed-in user while the backend and the database are up
- **THEN** the page shows that the backend and the database are up

#### Scenario: Backend or database down
- **WHEN** the home page is opened by a signed-in user while the backend is unreachable or reports the database down
- **THEN** the page still loads and shows which part is down, instead of failing with an error page

#### Scenario: Styled by the UI library
- **WHEN** the home page is opened by a signed-in user
- **THEN** its appearance comes from the UI library's styles, and a style class used by the page is present in the delivered stylesheet

## ADDED Requirements

### Requirement: The application is used after signing in
The system SHALL require a signed-in user to open the home page and the configuration pages, and SHALL offer a signed-in user navigation between the home page and each configuration list together with a sign-out action. The backend health endpoint SHALL remain reachable without a session so readiness checks keep working.

#### Scenario: Visitor is sent to the login page
- **WHEN** a visitor without a valid session opens the home page or any configuration page
- **THEN** the browser is redirected to the login page, and after signing in the visitor reaches the page first requested

#### Scenario: Signed-in navigation
- **WHEN** a signed-in user views a page of the application
- **THEN** the page shows links to the home page and to the Client, ClientDatabase, Connection, Environment and Server lists, the signed-in username and a sign-out action

#### Scenario: After signing out
- **WHEN** a user signs out and then opens the home page or a configuration page
- **THEN** the browser is redirected to the login page again

#### Scenario: Health stays public
- **WHEN** the backend health endpoint is requested without a session
- **THEN** it answers as before, so the container readiness check keeps working
