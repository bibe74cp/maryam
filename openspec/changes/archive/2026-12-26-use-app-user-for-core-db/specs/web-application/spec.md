# Spec Delta

## MODIFIED Requirements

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
