## Context

Today `docker-compose.yml` gives the backend `DB_USER: sa` and the `sa` password, and `config.ts` defaults `DB_USER` to `sa`. The `deploy` one-shot publishes the dacpac as `sa` and runs before the backend starts. The backend only calls `app.*`, `cfg.*` and `meta.*` stored procedures and views (see `core/maryam-db`). tSQLt tests and the server healthcheck use `sa` and are not changed.

## Goals / Non-Goals

**Goals:** backend runs as a least-privilege user; the user and password come from `.env`; works on new and existing volumes.

**Non-Goals:** changing how `deploy`, tests or healthcheck authenticate; credentials for client databases; role-based access per web user.

## Decisions

- **Settings**: `MARYAM_APP_USER` (default `maryam_app`) and `MARYAM_APP_PASSWORD` (required, empty in `.env.example`) are added to `.env.example`. Compose requires the password with the existing `:?` pattern for `deploy` and `backend`, and maps them to `DB_USER`/`DB_PASSWORD`. Assumption: the example lists the password key empty, as for the other secrets, instead of committing a value.
- **Provisioning outside the dacpac**: a login lives at server level and a password cannot live in the repository, so `deploy.sh` runs a small idempotent `sqlcmd` script (new file under `docker/tools/`) as `sa` after the publish: `CREATE LOGIN` if missing, `ALTER LOGIN ... WITH PASSWORD` every run, `CREATE USER` in the target database if missing. The user name and password are passed as `sqlcmd` variables and quoted with `QUOTENAME`; the password is never echoed to the log. Alternative considered: a contained database user or post-deployment SQLCMD variables in the dacpac; rejected because it ties the password to the project and changes the dacpac deployment settings.
- **Permissions in the project**: a database role `app_backend` is defined in `core/maryam-db` with `GRANT EXECUTE` on the schemas `app`, `cfg` and `meta` and `GRANT SELECT` on the schemas `cfg` and `meta` (the backend reads those tables directly; all writes go through procedures). No SELECT on `app` (password hashes, session tokens) and no write grants; this was confirmed with the user because the backend's direct reads make a no-table-access rule unworkable. The provisioning script adds the user to that role. Because the role lives in the dacpac, a permission change deploys with the database. Which views/procedures the backend actually touches is confirmed in implementation by grepping the backend SQL calls.
- **Backend default**: `DB_USER` no longer defaults to `sa`; a missing `DB_USER` or `DB_PASSWORD` fails at startup with a clear message. Unit tests in `config.test.ts` are adjusted.
- **Existing volumes**: nothing to migrate; the next `deploy` creates the login and user. The `.env` needs the new password.
- **Isolated tests**: the web application test and integration tests that sign in with `sa` as a test subject (the `loginName: 'sa'` fixtures) are about client connections and stay as they are; the SQL Server integration test that reuses `MSSQL_SA_PASSWORD` is not part of the core connection and stays.

## Risks / Trade-offs

- A procedure using dynamic SQL or cross-schema table access can fail under the missing table grants → verified by running the web application test suite as the application user; fix with ownership chaining (same owner) or `EXECUTE AS` only where needed.
- Password rotation requires re-running `deploy`; documented.
- SQL Server password policy rejects weak passwords → document the same rule as for `sa`.
