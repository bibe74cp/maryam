# Proposal

## Why

Connections currently keep only a credential reference and rely on a separate local Windows Credential Manager bridge, while tests and discovery may require users to supply passwords repeatedly. Persisting credentials as authenticated ciphertext in Maryam's database simplifies local operation while keeping plaintext out of database records, APIs, logs, and pages.

## What Changes

- Store `Secret` connection passwords in an encrypted database column using application-level AES-256-GCM; obtain the 32-byte key from the untracked `.env` configuration, never from the database or committed files.
- Require existing connections with legacy references to be re-entered. When a user supplies a password for a successful test or schema operation, encrypt and retain it for later operations; editing and saving a connection also stores its credential encrypted.
- Remove the local Windows Credential Manager UI, bridge, and reference-resolution flow. Continue to keep passwords out of API responses, logs, sessions, cookies, and rendered pages.
- Fail explicitly when the encryption key is missing or invalid, or when stored ciphertext cannot be decrypted.

## Capabilities

### New Capabilities

- `connection-credentials`: Store and use connection passwords as encrypted database values.

### Modified Capabilities

- `client-registry`: Secret-authenticated connections retain encrypted credentials rather than references.
- `connection-testing`: Saved encrypted credentials are used for tests; credentials supplied for a successful operation are retained encrypted.
- `connection-schema-discovery`: Discovery and synchronization use saved encrypted credentials and retain newly supplied credentials after success.
- `local-secret-vault`: Remove Windows Credential Manager secret management and reference resolution.
- `web-application`: Configure the encryption key locally and remove the Windows credential bridge dependency.
- `web-configuration-management`: Collect and save Secret credentials without ever displaying or returning their values.

## Impact

Affected areas include the `cfg.Connection` schema and procedures, connection persistence and operation routes in `web/backend`, connection wizard/edit and vault pages in `web/frontend`, Docker environment wiring, deployment/post-deployment behavior for existing connection rows, tests, and the connection and web-application documentation. Existing references cannot be transformed into passwords automatically; they require re-entry, with a supplied password retained only after a successful operation or an explicit connection save.
