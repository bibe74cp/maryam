# core-database-app-user Specification

## Purpose

Defines the least-privilege SQL Server user the web backend uses to reach the core Maryam database, so that the application never runs with administrator rights.

## Requirements

### Requirement: The backend connects as an application user
The system SHALL connect the web backend to the core database with a dedicated application user whose name and password come from the settings file, and SHALL NOT use `sa` for that connection.

#### Scenario: Backend login
- **WHEN** the stack is running
- **THEN** the backend's database sessions run as the application user, not as `sa`

#### Scenario: Application password missing
- **WHEN** the application password is not set in the settings file
- **THEN** the stack refuses to start and the message names the missing setting

### Requirement: The application user is provisioned by deployment
The deployment SHALL create the application login and database user when they do not exist, and SHALL set the login password to the one in the settings file on every run.

#### Scenario: First deployment
- **WHEN** the database is deployed to a new server
- **THEN** the application user exists and can sign in to the database

#### Scenario: Repeated deployment
- **WHEN** the deployment runs again with no changes
- **THEN** it succeeds and the application user and its data are unchanged

#### Scenario: Password changed
- **WHEN** the application password in the settings file is changed and the deployment runs
- **THEN** the application user signs in with the new password and no longer with the old one

#### Scenario: Existing database
- **WHEN** the deployment runs on a volume created before this change
- **THEN** the application user is created and existing data is kept

### Requirement: The application user has least privilege
The application user SHALL be able to run the procedures and read the configuration and metadata tables the backend uses, SHALL NOT be able to modify tables directly or read the application user and session tables, and SHALL NOT have server-level, database owner or schema-changing rights.

#### Scenario: Backend features work
- **WHEN** a user signs in, saves a connection and reads the topology through the web application
- **THEN** every operation succeeds with the application user

#### Scenario: Direct table writes
- **WHEN** the application user inserts into, updates or deletes from a table directly
- **THEN** the statement is denied

#### Scenario: Password hashes and session tokens
- **WHEN** the application user selects directly from the user or session tables
- **THEN** the statement is denied

#### Scenario: Administrative action
- **WHEN** the application user tries to create a table, create a login or read another database
- **THEN** the statement is denied
