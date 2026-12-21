# Spec Delta

## MODIFIED Requirements

### Requirement: The application is used after signing in
The system SHALL require a signed-in user to open the home page and the configuration pages, and SHALL offer a signed-in user navigation between the home page and each configuration list together with a sign-out action. The backend health endpoint SHALL remain reachable without a session so readiness checks keep working.

#### Scenario: Visitor is sent to the login page
- **WHEN** a visitor without a valid session opens the home page or any configuration page
- **THEN** the browser is redirected to the login page, and after signing in the visitor reaches the page first requested

#### Scenario: Signed-in navigation
- **WHEN** a signed-in user views a page of the application
- **THEN** the page shows the Maryam logo, a light/dark theme toggle, links to the home page and to the Client, ClientDatabase, Connection, Environment and Server lists, the signed-in username and a sign-out action

#### Scenario: After signing out
- **WHEN** a user signs out and then opens the home page or a configuration page
- **THEN** the browser is redirected to the login page again

#### Scenario: Health stays public
- **WHEN** the backend health endpoint is requested without a session
- **THEN** it answers as before, so the container readiness check keeps working
