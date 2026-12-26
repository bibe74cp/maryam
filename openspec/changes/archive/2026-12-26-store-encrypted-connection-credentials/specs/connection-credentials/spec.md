# Spec Delta

## Purpose

Defines how Maryam stores, retrieves, and transitions database connection passwords without exposing plaintext outside an authorized operation.

## ADDED Requirements

### Requirement: Secret connection credentials are stored encrypted
The system SHALL persist passwords for saved `Secret` connections only as authenticated ciphertext in the Maryam database, and SHALL decrypt them only for an authorized connection operation.

#### Scenario: Save a Secret connection
- **WHEN** a signed-in user saves a `Secret` connection with a password
- **THEN** the Maryam database stores ciphertext and never stores the password in plaintext
- **AND** connection records and API responses contain no password or ciphertext

#### Scenario: Use a saved credential
- **WHEN** an authorized test, discovery, or synchronization operation uses a saved `Secret` connection
- **THEN** the operation uses the decrypted password without returning or retaining plaintext beyond that operation

#### Scenario: Non-Secret authentication
- **WHEN** a connection uses `Integrated` or `ManagedIdentity` authentication
- **THEN** the system stores no Secret password for that connection

### Requirement: Credential encryption requires a valid application key
The system SHALL require a valid 32-byte encryption key supplied through local, untracked application configuration and SHALL report missing or invalid key configuration explicitly without exposing key material.

#### Scenario: Key is missing or invalid
- **WHEN** the backend starts with a missing or invalid credential encryption key
- **THEN** startup fails with an actionable error that contains no key material

#### Scenario: Stored credential cannot be decrypted
- **WHEN** an authorized operation encounters ciphertext that cannot be authenticated or decrypted with the configured key
- **THEN** the operation fails explicitly, does not attempt the external database connection, and does not expose ciphertext or plaintext

### Requirement: Legacy credential references transition without automatic conversion
The system SHALL retain existing connection records that have only a credential reference and require a password before using them as Secret connections.

#### Scenario: Successful operation supplies a legacy credential
- **WHEN** a user supplies a password for a legacy connection and its test, discovery, or synchronization operation succeeds
- **THEN** the system encrypts and stores that password for future operations

#### Scenario: Failed operation supplies a legacy credential
- **WHEN** a user supplies a password for a legacy connection and its operation fails
- **THEN** the password is used only for that operation and is not stored

#### Scenario: Explicitly save a legacy connection
- **WHEN** a user edits and saves a legacy Secret connection with a replacement password
- **THEN** the system stores the password encrypted and the connection no longer depends on its legacy reference
