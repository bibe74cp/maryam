# web-application Specification

## Purpose

Defines the Maryam web application as a set of containers, a backend and a frontend, that start together with the Maryam database from the one `docker-compose.yml`, so that every developer gets the same working skeleton to build features on, with its configuration kept out of the repository.

## Requirements

### Requirement: One command starts the whole stack
The system SHALL extend the Compose definition at the repository root so that running `docker-compose up -d` starts the database, deploys the Maryam database, and starts the backend and the frontend, with no manual step other than the settings file the database already requires.

#### Scenario: First start
- **WHEN** the settings file is present and `docker-compose up -d` is run on a machine with no previous container, volume or image
- **THEN** the database, the backend and the frontend are running, and the frontend page can be opened in a browser on the host

#### Scenario: Nothing to install on the host
- **WHEN** the stack is started on a machine that has Docker with Compose but no Node.js
- **THEN** the backend and the frontend start and work

### Requirement: Startup follows the dependencies
The system SHALL start the backend only after the database is accepting connections and the Maryam database has been deployed successfully, and SHALL start the frontend only after the backend is ready to answer requests.

#### Scenario: Backend waits for the database
- **WHEN** the stack is started and the database is still starting or the deployment is still running
- **THEN** the backend is not started until the database is healthy and the deployment has finished successfully

#### Scenario: Deployment fails
- **WHEN** the deployment of the Maryam database fails
- **THEN** the backend and the frontend are not started, and the failure is visible in the status and the log of the deployment

#### Scenario: Frontend waits for the backend
- **WHEN** the backend is not yet ready
- **THEN** the frontend is not started until the backend reports itself healthy

### Requirement: The backend reports its health
The system SHALL provide a backend HTTP endpoint that reports whether the backend is running and whether the Maryam database answers a query, using the HTTP status to tell the two states apart and without exposing credentials or connection details.

#### Scenario: Everything is up
- **WHEN** the endpoint is requested while the backend is running and the database answers
- **THEN** it responds with a success status and a body that says the service and the database are both up

#### Scenario: Database unreachable
- **WHEN** the endpoint is requested while the database does not answer
- **THEN** it responds with an error status and a body that says the database is down, without the password, the connection string or the database error details

#### Scenario: Health used for readiness
- **WHEN** the backend container is still starting
- **THEN** it is not reported as healthy, and it is reported as healthy once the endpoint answers with success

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

### Requirement: Source changes show up without rebuilding
The system SHALL run the backend and the frontend from the source in the repository, so that editing a source file is reflected in the running container without rebuilding its image or restarting the stack.

#### Scenario: Frontend edit
- **WHEN** the text of the frontend home page is edited while the stack is running
- **THEN** the new text is shown when the page is reloaded, with no image rebuild

#### Scenario: Backend edit
- **WHEN** the backend source is edited while the stack is running
- **THEN** the running backend restarts by itself and answers with the new behaviour

### Requirement: Reachable from the host on configurable ports
The system SHALL publish the backend and the frontend on the host's loopback address only, on ports that can be set in the settings and that default to 3000 for the backend and 4321 for the frontend.

#### Scenario: Open from the host
- **WHEN** the stack is running
- **THEN** the frontend is reachable at 127.0.0.1 on its configured port and the backend health endpoint at 127.0.0.1 on its configured port

#### Scenario: Not exposed to the network
- **WHEN** the stack is running
- **THEN** neither port is published on any non-loopback address of the host

#### Scenario: Other ports
- **WHEN** different ports are set in the settings
- **THEN** the backend and the frontend are reachable on those ports instead

### Requirement: The frontend reaches the backend inside the stack
The system SHALL let the frontend call the backend by the backend's name on the stack's own network, so that it works whatever host port is published, and SHALL NOT make the backend reachable by the frontend through the host.

#### Scenario: Changed backend port
- **WHEN** the backend is published on a port other than the default and the home page is opened
- **THEN** the page still shows the state of the backend

### Requirement: Configuration comes from the settings file
The system SHALL supply the backend's database settings from the same untracked settings file as the database, using the application user name and password rather than the `sa` password, SHALL document every new setting in the committed example of that file, and SHALL NOT hold a password or any other secret in the repository or in an image.

#### Scenario: Same credentials as the database
- **WHEN** the settings file sets the application user name and password
- **THEN** the backend uses them to connect, the deployment creates that user with them, and no second copy of the password has to be maintained

#### Scenario: No secret in the repository or the images
- **WHEN** the repository files and the layers of the backend and frontend images are inspected
- **THEN** none of them holds the `sa` password or the application password

#### Scenario: New settings are documented
- **WHEN** the settings example is read
- **THEN** every setting added by the web application, including the application user name and password, is listed with its default and what it does

### Requirement: The backend can reach the host credential store through a local bridge
The Docker-based application SHALL use a separately configured host-side bridge to access Windows Credential Manager, without exposing the bridge to external networks or making the application health endpoint depend on it.

#### Scenario: Vault bridge is available
- **WHEN** the host-side credential bridge is configured and available
- **THEN** authenticated vault operations can use Windows Credential Manager through the backend

#### Scenario: Vault bridge is unavailable
- **WHEN** the Docker application starts or remains running without an available credential bridge
- **THEN** backend startup and health checks continue to work, while vault operations report an explicit unavailable-store error

#### Scenario: Bridge configuration is local
- **WHEN** the application is configured to connect to the host-side credential bridge
- **THEN** its endpoint and authentication configuration remain outside committed source files and container images

### Requirement: The stack can be stopped and restarted cleanly
The system SHALL let the whole stack be stopped and started again with the standard Compose commands, without losing database data and without leaving the web containers in a failed state.

#### Scenario: Stop and start
- **WHEN** `docker-compose down` is run and then `docker-compose up -d` is run again
- **THEN** the database keeps its data and the backend and the frontend are running again

#### Scenario: Dependencies installed once
- **WHEN** the stack is started a second time on the same machine
- **THEN** the backend and the frontend start without downloading their packages again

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
