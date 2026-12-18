# Tasks

## 1. SQL Server 2025 container and settings

- [x] 1.1 Add `.env.example`, ignore `.env` in `.gitignore`, and add `.gitattributes` keeping `*.sh` on LF; verify `git check-ignore .env` reports it ignored and that `.env.example` has no password value
- [x] 1.2 Find out whether the `mcr.microsoft.com/mssql/server:2025-latest` image contains `sqlcmd`, and record the finding in `design.md` decision 5; verify by running the image and listing its tools
- [x] 1.3 Add `docker-compose.yml` with the `sqlserver` service (2025 image, Developer edition, amd64 platform, named volume, loopback-only port with `MSSQL_PORT` default 1433, health check as decided in 1.2) and the required-value checks for the password and the licence; verify that `docker-compose config` fails with the expected message when each required value is missing and succeeds with a complete `.env`
- [x] 1.4 Start only `sqlserver` and verify it becomes `healthy`, that `SELECT SERVERPROPERTY('ProductMajorVersion')` returns 17, and that a `sqlcmd` connection from the host to 127.0.0.1 on the configured port succeeds; verify with another port that it is reachable there, and with the licence answered `N` that SQL Server does not start

## 2. Tools image and deployment of the Maryam database

- [x] 2.1 Add `docker/tools/Dockerfile` (SDK image, `sqlpackage`, `sqlcmd`, PowerShell, line-ending strip, licence build argument) and `docker/tools/deploy.sh` (copy the mounted project, build, publish with the incremental, no-data-loss options, login retry if needed, non-zero exit on failure); verify the image builds
- [x] 2.2 Add the `deploy` service to `docker-compose.yml` (waits for `service_healthy`, read-only project mount, NuGet cache volume, no restart); verify `docker-compose up -d` on a clean stack ends with the `deploy` container exited with status 0 and the Maryam database containing its tables, procedures, views and the three environments
- [x] 2.3 Verify a second `docker-compose up -d` with no change leaves the database and its rows unchanged, and that a data-preserving project change is applied with existing rows kept
- [x] 2.4 Verify a project change that would lose data stops the deployment with a non-zero exit and an error that names the cause, with the data untouched, and that a failing deployment is visible in `docker-compose ps -a` and the `deploy` log

## 3. Tests in the container

- [x] 3.1 Add `-SqlUser` and `-SqlPassword` (and the `MSSQL_SA_PASSWORD` fallback) to `tests/Invoke-DbTests.ps1`, using SQL authentication for `sqlcmd` and `sqlpackage` when given; verify the LocalDB run still passes all tests unchanged
- [x] 3.2 Add the `sqlserver-test` service (profile `test`, no published port, no volume, health check) and the `tests` service (profile `test`, same tools image, read-only repository mount, scratch copy, runs `Invoke-DbTests.ps1` against `sqlserver-test`) with `docker/tools/run-tests.sh`; verify `docker-compose run --rm tests` runs every test of both projects and the parity check, and exits with status 0
- [x] 3.3 Verify a failing test makes `docker-compose run --rm tests` exit non-zero with the failing test named, and that after a run the development database keeps its rows, has no tSQLt objects, and has an unchanged CLR setting
- [x] 3.4 Verify `docker-compose --profile test down` removes the test containers and leaves no test database or volume behind, and that `docker-compose up -d` never starts the test services

## 4. End-to-end verification script

- [x] 4.1 Add `tests/Test-DockerDatabase.ps1`, running each check on a throwaway stack with its own project name, port and settings file; implement missing password, missing licence, first start, server version, reference data and idempotent restart, and verify the script passes for these
- [x] 4.2 Extend the script with data kept across `down` and `up`, data lost after `down -v`, loopback-only binding and a different port; verify the whole script passes and that it leaves no containers or volumes of its own behind
- [x] 4.3 Extend the script with a deployment that fails (a deliberately broken project copy), and with the container test command passing, failing and leaving the development data untouched; verify it sees the non-zero exit statuses and the errors in the logs

## 5. Documentation and integration

- [x] 5.1 Write `docs/running-locally.md` (prerequisites, copying `.env.example` to `.env` and the settings, `docker-compose up -d`, checking `ps -a` and the deploy log, connecting with `sqlcmd`, running the tests with `docker-compose run --rm tests`, `down` versus `down -v`, port conflicts, ARM note, Developer-edition scope) and verify every command in it runs as written
- [x] 5.2 Update the README repository layout and getting started with the Docker option and a link to the new doc; verify the links resolve
- [x] 5.3 Run `openspec validate add-database-container`, the LocalDB test suite (`tests/Invoke-DbTests.ps1`), `docker-compose run --rm tests` and `tests/Test-DockerDatabase.ps1` from a clean checkout, and verify all pass
