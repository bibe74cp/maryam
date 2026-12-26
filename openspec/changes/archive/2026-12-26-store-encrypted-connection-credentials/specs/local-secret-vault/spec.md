# Spec Delta

## REMOVED Requirements

### Requirement: Local secrets can be managed
The system SHALL provide authenticated operations to list, create, replace and delete named secrets in the local vault, with deletion refused while a secret is referenced by a saved connection.

#### Scenario: List secrets
- **WHEN** a signed-in user opens the local vault
- **THEN** the system shows each saved secret's non-secret name and reference, but never its value

#### Scenario: Create or replace a secret
- **WHEN** a signed-in user submits a name and a secret value to create or replace a local secret
- **THEN** the secret is stored under that name and the response confirms only non-secret metadata
- **AND** the secret value is not shown again after submission

#### Scenario: Delete an unused secret
- **WHEN** a signed-in user confirms deletion of a secret that no saved connection references
- **THEN** the secret is removed from the local vault and no longer appears in the list

#### Scenario: Refuse deletion of a referenced secret
- **WHEN** a signed-in user tries to delete a secret referenced by one or more saved connections
- **THEN** the deletion is refused and the response identifies the affected connections without disclosing the secret value

#### Scenario: Vault operation fails
- **WHEN** the operating-system credential store or its local bridge cannot complete an operation
- **THEN** the system reports an explicit failure and does not report that the operation succeeded

**Reason**: Connection passwords are stored as encrypted values in the Maryam database instead of being managed as named Windows Credential Manager secrets.
**Migration**: Use the connection wizard or edit page to re-enter each legacy connection password. Existing operating-system secrets are not migrated automatically and may be removed after their connections no longer depend on them.

### Requirement: Secret values remain private
The system SHALL keep local secret values in Windows Credential Manager and SHALL NOT persist them in Maryam's database, sessions, cookies, application files, page responses, logs or returned metadata.

#### Scenario: Secret is saved
- **WHEN** a secret is created or replaced
- **THEN** only Windows Credential Manager retains the value, and Maryam's database contains no copy

#### Scenario: Secret value is submitted or resolved
- **WHEN** a secret value crosses the application boundary for storage or an operation
- **THEN** it is not written to logs, included in an error, returned by an API, rendered in a page, or retained in a session or cookie

#### Scenario: Unauthenticated vault access
- **WHEN** a caller lists, creates, replaces, deletes or resolves a local secret without a valid Maryam session
- **THEN** the request is rejected without changing or revealing any secret

**Reason**: The Windows-vault storage model is replaced by application-encrypted credential storage; plaintext confidentiality requirements are specified by the `connection-credentials` capability.
**Migration**: Do not copy old secret values into the database by an automated bridge. Re-enter each password through a connection save or a successful connection operation.

### Requirement: Local secret references can be resolved for an operation
The system SHALL resolve a local vault reference only for the duration of an authorized connection operation and SHALL report an explicit error when the reference is unknown or its value cannot be retrieved.

#### Scenario: Resolve an existing local reference
- **WHEN** an authorized connection operation uses a reference to an existing local secret
- **THEN** the operation receives the secret value without returning it to the caller

#### Scenario: Resolve a missing local reference
- **WHEN** an authorized connection operation uses a local reference that is not present in the vault
- **THEN** the operation fails explicitly without attempting the external database connection or revealing a secret value

**Reason**: Connection operations use saved encrypted credentials or request a password for a legacy connection instead of resolving a local reference.
**Migration**: Legacy references remain non-secret metadata only until the connection is edited or a successful operation stores its replacement password encrypted.
