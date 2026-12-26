# Tasks

## 1. Settings and provisioning

- [x] 1.1 Add `MARYAM_APP_USER` (default `maryam_app`) and an empty, required `MARYAM_APP_PASSWORD` to `.env.example` with explanations; pass both to `deploy` and map them to `DB_USER`/`DB_PASSWORD` for `backend` in `docker-compose.yml` using the existing `:?` pattern. Remove `DB_USER: sa` and the `sa` password from the backend.
- [x] 1.2 Add an idempotent provisioning script under `docker/tools/` and call it from `docker/tools/deploy.sh` as `sa` after the publish: create the login if missing, reset its password on every run, create the database user if missing, add it to the `app_backend` role. Quote names with `QUOTENAME` and keep the password out of the log.

## 2. Least-privilege role

- [x] 2.1 Add the `app_backend` role to `core/maryam-db` with `EXECUTE` on `app`, `cfg` and `meta` and `SELECT` on `cfg` and `meta`, no SELECT on `app` and no write grants. Add tSQLt coverage that the role can execute procedures and read `cfg`/`meta`, and is denied direct writes and reads of `app` tables; verify with `docker-compose run --rm tests`.

## 3. Backend

- [x] 3.1 Remove the `sa` default from `readDatabaseConfig` in `web/backend/src/config.ts`, fail startup with a clear message when user or password is missing, and update `config.test.ts`.

## 4. Verification and docs

- [x] 4.1 Extend `tests/Test-DockerDatabase.ps1` and `tests/Test-WebApplication.ps1`: the example lists the new settings with an empty password, a missing password stops startup, the backend session runs as the application user, sign-in, saving a connection and topology work, direct table writes, reads of `app` tables and admin actions are denied, redeploy keeps working and a changed password takes effect. Run both scripts.
- [x] 4.2 Update `docs/running-locally.md` and `docs/web-application.md` (settings table, remove the "backend connects as the `sa` login" note, password rotation by re-running `deploy`).
