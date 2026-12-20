# web-authentication Specification

## Purpose

Defines how the Maryam web application identifies its users: accounts stored with hashed passwords in the Maryam database, sign-in and sign-out, server-side sessions, and how requests without a valid session are refused.

## Requirements

### Requirement: User accounts are stored in the Maryam database
The system SHALL store each web user account in the Maryam database with a username unique regardless of letter case, a password hash, whether the account is active and when it was created, and SHALL NOT store the password itself anywhere.

#### Scenario: Create a user account
- **WHEN** an account is created with an unused username and a valid password
- **THEN** the account is stored and the user can sign in with that username and password

#### Scenario: Duplicate username
- **WHEN** an account is created with a username already in use, whatever the letter case
- **THEN** the creation is rejected and the error names the username

#### Scenario: Inactive account
- **WHEN** a user with an inactive account tries to sign in with the right password
- **THEN** the sign-in is refused with the same generic message as a wrong password

### Requirement: Passwords are stored only as salted hashes
The system SHALL store each password only as a hash produced by a deliberately slow, salted password-hashing function with a distinct random salt per password, SHALL compare passwords against the stored hash in constant time, and SHALL NOT write a password or a password hash to a log or an API response.

#### Scenario: Passwords are hashed
- **WHEN** an account is created with a password, and another account is created with the same password
- **THEN** neither the account data nor the database holds the password in clear text, and the two stored hashes are different

#### Scenario: Passwords and hashes are never returned
- **WHEN** an API response or an error message concerns a user account or a sign-in attempt
- **THEN** it contains neither the password nor the password hash

#### Scenario: Minimum password length
- **WHEN** an account is created or its password changed with a password shorter than 12 characters
- **THEN** the change is rejected and the error states the minimum length

#### Scenario: Wrong password
- **WHEN** a sign-in is attempted with an unknown username or a wrong password
- **THEN** the attempt is refused with the same generic message, and no password or hash is logged

### Requirement: Accounts are managed from the command line
The system SHALL provide a command-line script in the backend container that creates a user, sets a user's password, and enables or disables a user, and SHALL NOT provide self-registration or account-management pages in the web application.

#### Scenario: Create an account from the command line
- **WHEN** the script is run to create a user and a valid password is entered without being echoed
- **THEN** the account is created and the user can sign in

#### Scenario: Change a password from the command line
- **WHEN** the script sets a new password for an existing user
- **THEN** the new password can sign in and the old password can no longer sign in

#### Scenario: Disable an account from the command line
- **WHEN** the script disables an existing user
- **THEN** that user can no longer sign in and their existing sessions stop working

#### Scenario: No self-registration
- **WHEN** a visitor without a session opens the application
- **THEN** no page or endpoint lets them create or manage an account

### Requirement: Users sign in and sign out
The system SHALL provide a login page, a backend endpoint that verifies the username and password, and a sign-out action. A successful sign-in SHALL create a server-side session identified by a random token, set the token in an HttpOnly, SameSite=Lax cookie, and take the user to the page they were trying to open or the home page; sign-out SHALL invalidate the session and clear the cookie.

#### Scenario: Successful sign-in
- **WHEN** a user enters a valid username and password of an active account on the login page
- **THEN** a session is created, the session cookie is set with HttpOnly and SameSite=Lax, and the user is taken to the requested page or the home page

#### Scenario: Wrong credentials
- **WHEN** a user enters an unknown username or a wrong password on the login page
- **THEN** the page shows a single generic error that does not say which part was wrong and no session is created

#### Scenario: Sign out
- **WHEN** a signed-in user signs out
- **THEN** the session is invalidated, the cookie is cleared, and a later request with the old cookie is refused

### Requirement: Sessions expire and are stored hashed
The system SHALL give each session a lifetime of 8 hours by default, configurable through the settings, SHALL store only a hash of the session token in the Maryam database, and SHALL refuse an expired, revoked or unknown token.

#### Scenario: Expired session
- **WHEN** the lifetime of a session has passed
- **THEN** a request using its token is refused and the user has to sign in again

#### Scenario: Token is not stored in usable form
- **WHEN** the session records are read
- **THEN** they hold only hashes of the tokens, so no stored value can be replayed as a session cookie

#### Scenario: Account disabled
- **WHEN** a user's account is disabled
- **THEN** all sessions of that user are invalidated

### Requirement: Unauthenticated requests are refused
The system SHALL require a valid session for every frontend page except the login page and for every backend endpoint except health and login. A page request without a valid session SHALL be redirected to the login page remembering the requested page, and an API request without a valid session SHALL be answered with status 401.

#### Scenario: Page without a session
- **WHEN** a page other than the login page is requested without a valid session cookie
- **THEN** the browser is redirected to the login page, and after signing in it returns to the page it originally requested

#### Scenario: API without a session
- **WHEN** a backend API endpoint other than health and login is requested without a valid session
- **THEN** it answers with status 401 and changes nothing

#### Scenario: Public endpoints
- **WHEN** the login page is opened or the backend health endpoint is requested without a session
- **THEN** the request is answered normally
