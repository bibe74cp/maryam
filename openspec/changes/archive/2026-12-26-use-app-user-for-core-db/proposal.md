# Proposal

## Why

The web backend connects to the core Maryam database as `sa`, the SQL Server administrator. A bug or injection in the backend would run with full server rights. The docs already say a least-privilege login is "planned for when it has real data access", and the backend now has that access (users, sessions, connections, metadata).

## What Changes

- The backend connects to the core database with a dedicated application login and database user, not `sa`.
- `.env.example` lists the application user name and its password (`MARYAM_APP_USER`, `MARYAM_APP_PASSWORD`). The user name has a default; the password is empty and required, like the existing secrets.
- The `deploy` step, which still runs as `sa` because it must create schema, creates the login and the database user if they are missing, and keeps the password in sync with the settings file. It is idempotent.
- The application user gets only what the backend needs: execute on the stored procedures and read on the `cfg` and `meta` tables, with no table writes, no read of the `app` user/session tables and no server-level or db_owner rights.
- `docker-compose.yml` passes the application credentials to the backend instead of `DB_USER: sa` and the `sa` password. The backend default for `DB_USER` no longer falls back to `sa`.
- `sa` remains in use only for the server healthcheck, deployment and the tSQLt tests.
- Documentation (`docs/running-locally.md`, `docs/web-application.md`) is updated, including the note that the backend connects as `sa`.

## Capabilities

### New Capabilities
- `core-database-app-user`: the least-privilege application login/user of the core database, how it is provisioned, and what it may and may not do.

### Modified Capabilities
- `web-application`: the backend's database credentials come from the application user settings, not the `sa` password.
- `database-container`: the settings file also holds the application user name and password; deployment provisions that user.

## Impact

- `.env.example`, `docker-compose.yml`, `docker/tools/deploy.sh` (and `common.sh` if shared helpers are needed), a new provisioning SQL script run by `deploy`.
- `web/backend/src/config.ts` and its test; `docs/`.
- `tests/Test-DockerDatabase.ps1` and `tests/Test-WebApplication.ps1` (settings example checks, backend login), plus a check that the app user cannot read tables directly or act as admin.
- **BREAKING** for existing `.env` files: `MARYAM_APP_PASSWORD` becomes required. Existing volumes are upgraded by the next `deploy` run.
- Out of scope: the connections the application makes to client databases, and replacing `sa` for deployment and tests.
