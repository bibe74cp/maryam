# Spec Delta

## ADDED Requirements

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
