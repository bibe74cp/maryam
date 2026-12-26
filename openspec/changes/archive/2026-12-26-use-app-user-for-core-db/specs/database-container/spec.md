# Spec Delta

## MODIFIED Requirements

### Requirement: Credentials come from an untracked settings file
The system SHALL read the SQL Server administrator password and the application user password from an untracked settings file, SHALL provide a committed example of that file that lists the application user name and password, and SHALL refuse to start when either password is not set.

#### Scenario: Missing password
- **WHEN** `docker-compose up -d` is run without the administrator password or the application password in the settings
- **THEN** it fails before starting any container, with a message that says which password must be set

#### Scenario: No secret in the repository
- **WHEN** the repository files are inspected
- **THEN** none of them holds a password, the example lists the passwords empty, and the real settings file is ignored by version control
