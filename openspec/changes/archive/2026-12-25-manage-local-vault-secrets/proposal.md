# Proposal

## Why

Connections currently store only a credential reference, while connection tests and schema operations ask users to re-enter passwords. Maryam has no screen to maintain the local secrets those references are meant to identify, so users cannot manage credentials in one place and reuse them safely.

## What Changes

- Add an authenticated local vault screen to create, replace, list and delete named secrets without displaying saved values again.
- Store secret values in Windows Credential Manager, accessed through a separately run Node.js host helper so the existing Docker-based application can use it. Windows is the initial supported host platform.
- Let users select a vault secret when configuring a Secret-authenticated connection and resolve the reference for connection tests and schema browse/synchronization. Keep transient credential entry available where a connection has no saved reference.
- Keep secret values out of Maryam's database, page responses, logs, sessions and cookies; expose only non-secret vault metadata and references.

## Capabilities

### New Capabilities

- `local-secret-vault`: Authenticated management and secure local storage of named secrets, including reference lookup for connection operations.

### Modified Capabilities

- `web-configuration-management`: Add the vault management page and select saved secret references in connection configuration.
- `connection-testing`: Resolve a configured local secret reference for connection tests while preserving transient credentials for unconfigured cases.
- `connection-schema-discovery`: Resolve the configured secret reference for browse and synchronization operations.
- `web-application`: Integrate host OS credential-store access with the existing Docker-based local application lifecycle.

## Impact

The backend needs authenticated vault API routes and a native credential-store integration; the frontend needs a vault management screen, navigation and connection reference selection. Connection testing and schema discovery need to resolve credentials from references without exposing values. Docker Compose and local-development documentation will need to account for the host-side bridge. No database schema change is intended for secret values.
