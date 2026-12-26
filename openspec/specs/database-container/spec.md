# database-container Specification

## Purpose

Defines how the Maryam database and its tests run as Docker containers started with a single command, so that every developer gets the same ready-to-use database with its schema deployed, its data kept between runs and its credentials kept out of the repository, and can run the whole test suite without touching it.

## Requirements

### Requirement: One command starts a ready database
The system SHALL provide a Compose definition at the repository root such that running `docker-compose up -d` starts a SQL Server 2025 container with the Maryam database deployed and ready to use, with no manual step other than providing the settings file.

#### Scenario: First start
- **WHEN** the settings file is present and `docker-compose up -d` is run on a machine with no previous container or volume
- **THEN** a SQL Server container starts, the Maryam database is created with all its tables, procedures and views, and the database accepts connections

#### Scenario: Server version
- **WHEN** the container is running
- **THEN** the server reports SQL Server 2025 (major version 17)

#### Scenario: Reference data is present
- **WHEN** the database has been deployed by the container
- **THEN** the environments DEV, QA and PROD are present

### Requirement: Deployment is repeatable and keeps data
The system SHALL deploy the database project on every start so that it applies only the differences between the project and the database, and SHALL NOT remove existing data to do so.

#### Scenario: Start again with no changes
- **WHEN** `docker-compose up -d` is run again and the database project has not changed
- **THEN** the deployment completes without changing the database or its data

#### Scenario: Start again after a project change
- **WHEN** the database project has changed in a way that preserves data and `docker-compose up -d` is run again
- **THEN** the change is applied and the existing rows are still present

#### Scenario: Change that would lose data
- **WHEN** the database project has changed in a way that would lose data
- **THEN** the deployment stops with an error that says so and the data is left untouched

### Requirement: Data survives restarts
The system SHALL keep the database files in a named volume, so that stopping or removing the containers does not delete the data, and only explicitly removing the volume does.

#### Scenario: Stop and start
- **WHEN** a row is added, `docker-compose down` is run and then `docker-compose up -d` is run again
- **THEN** the row is still there

#### Scenario: Remove the volume
- **WHEN** `docker-compose down -v` is run and then `docker-compose up -d` is run
- **THEN** the database is created again from the project, without the earlier rows

### Requirement: Credentials come from an untracked settings file
The system SHALL read the SQL Server administrator password and the application user password from an untracked settings file, SHALL provide a committed example of that file that lists the application user name and password, and SHALL refuse to start when either password is not set.

#### Scenario: Missing password
- **WHEN** `docker-compose up -d` is run without the administrator password or the application password in the settings
- **THEN** it fails before starting any container, with a message that says which password must be set

#### Scenario: No secret in the repository
- **WHEN** the repository files are inspected
- **THEN** none of them holds a password, the example lists the passwords empty, and the real settings file is ignored by version control

### Requirement: Licence acceptance is explicit
The system SHALL start SQL Server only when the user has accepted its licence in the settings file, and SHALL NOT accept it on the user's behalf.

#### Scenario: Licence setting missing
- **WHEN** `docker-compose up -d` is run and the settings leave the licence acceptance empty
- **THEN** it fails before starting any container, with a message that says the licence must be accepted

#### Scenario: Licence not accepted
- **WHEN** the settings give a licence answer other than acceptance
- **THEN** SQL Server does not start, and the database is not deployed

### Requirement: Reachable from the host on a configurable port
The system SHALL publish the SQL Server port on the host's loopback address only, using a port that can be set in the settings and that defaults to 1433.

#### Scenario: Connect from the host
- **WHEN** the container is running
- **THEN** a client on the same machine can connect to 127.0.0.1 on the configured port with the administrator login

#### Scenario: Not exposed to the network
- **WHEN** the container is running
- **THEN** the port is not published on any non-loopback address of the host

#### Scenario: Another port
- **WHEN** a different port is set in the settings
- **THEN** the database is reachable on that port instead

### Requirement: Readiness and failures are visible
The system SHALL report the database container as healthy only when it accepts connections, and SHALL make a failed deployment visible through a non-zero exit status and a log message that names the cause.

#### Scenario: Health
- **WHEN** the SQL Server container is still starting
- **THEN** it is not reported as healthy, and it is reported as healthy once it accepts connections

#### Scenario: Deployment failure
- **WHEN** the deployment fails
- **THEN** the deployment container exits with a non-zero status and its log names the error

### Requirement: The test suite runs in disposable containers
The system SHALL provide a single command that builds the SQL projects, deploys them to a separate disposable SQL Server container and runs the whole tSQLt test suite there, reporting the result per project and ending with a non-zero exit status when any test fails.

#### Scenario: All tests pass
- **WHEN** the test command is run on a clean checkout with the settings file present
- **THEN** every test of the Maryam database and of the warehouse core runs, the warehouse core parity check runs, and the command exits with status 0

#### Scenario: A test fails
- **WHEN** the test command is run and a test fails
- **THEN** the report names the failing test and the command exits with a non-zero status

### Requirement: Tests never touch the development database
The system SHALL run the tests on a SQL Server instance of their own, with no published port and no persistent volume, so that running them changes neither the development database, its data nor its server settings.

#### Scenario: Development data is untouched
- **WHEN** the development database holds rows and the test command is run
- **THEN** the rows are still there afterwards, and the test framework is not installed in the development database

#### Scenario: Nothing is left behind
- **WHEN** the test containers are removed
- **THEN** no test database or test data remains in any volume
