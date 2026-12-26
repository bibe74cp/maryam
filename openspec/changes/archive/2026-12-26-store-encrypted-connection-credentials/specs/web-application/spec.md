# Spec Delta

## MODIFIED Requirements

### Requirement: Configuration comes from the settings file
The system SHALL supply the backend's database settings and connection-credential encryption key from the same untracked settings file as the database, SHALL document every new setting in the committed example of that file, and SHALL NOT hold a password or encryption key in the repository or in an image.

#### Scenario: Same credentials as the database
- **WHEN** the settings file sets the database password
- **THEN** the backend uses it to connect, and no second copy of the password has to be maintained

#### Scenario: No secret in the repository or the images
- **WHEN** the repository files and the layers of the backend and frontend images are inspected
- **THEN** none of them holds a database password or connection-credential encryption key

#### Scenario: New settings are documented
- **WHEN** the settings example is read
- **THEN** every setting added by the web application is listed with its default and what it does

#### Scenario: Encryption key is passed to the backend
- **WHEN** the local settings file provides a valid credential encryption key
- **THEN** the backend receives it through its runtime environment without embedding it in source files or image layers

## REMOVED Requirements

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

**Reason**: Connection passwords are stored encrypted in Maryam's database, so the application no longer accesses a host-side credential store.
**Migration**: Remove the bridge settings and host helper from local setup; configure the application encryption key in the untracked settings file instead.
