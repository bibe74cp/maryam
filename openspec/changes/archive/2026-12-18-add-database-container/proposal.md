# Proposal

## Why

The Maryam database needs a SQL Server to live on, and today that is whatever instance a developer happens to have: the test harness uses LocalDB, and nothing runs the actual Maryam database for day-to-day use. Setting one up by hand (install, create the database, publish the dacpac, add reference data) is slow, easy to get wrong and different on every machine, and the tSQLt tests only run where LocalDB exists. A Docker container started with `docker-compose up -d` gives every developer the same ready-to-use Maryam database in one command, and the same containers can run the tests.

## What Changes

- Add a `docker-compose.yml` at the repository root that runs **SQL Server 2025 in a container** and, on `docker-compose up -d`, **deploys the Maryam database** (the `core/maryam-db` project) into it, including its reference data (the DEV, QA and PROD environments).
- Deployment is **automatic and repeatable**: running `up` again applies only what changed in the project and keeps the existing data.
- Data is kept in a **named volume**, so it survives `docker-compose down` and restarts; only removing the volume deletes it.
- **Secrets and licence acceptance stay out of the repository**: the SA password and the acceptance of the SQL Server licence come from an untracked `.env` file, which each developer fills in starting from a committed `.env.example`. The stack refuses to start without them.
- The database is reachable from the host on a **configurable port, bound to localhost only**.
- **The tests run in containers too**: one command builds both SQL projects, deploys them to a separate, disposable SQL Server container and runs the whole tSQLt suite there, without touching the development database. The existing test script gains SQL authentication so the same tests run on LocalDB and in the container.
- Add documentation for running the database and the tests locally, and a script that verifies the container behaviour end to end.

Out of scope for this change (deferred):

- Production hosting of the Maryam database. The container is for local development and testing; it uses SQL Server Developer edition.
- Deploying the warehouse core into client warehouses, and anything on the clients' own servers.
- Backups, monitoring and high availability.
- A continuous-integration pipeline (the container test command is what a pipeline would call).

## Capabilities

### New Capabilities

- `database-container`: running the Maryam database as a Docker container started with one command, including automatic and repeatable deployment of the database project, persistence of its data, the handling of credentials and licence acceptance, and running the test suite in disposable containers.

### Modified Capabilities

None. The behaviour of the Maryam database itself (`client-registry`, `environment-topology`, `warehouse-metadata`) and of the warehouse core (`core-logging`) does not change.

## Impact

- **Repository:** new `docker-compose.yml`, a tools image definition and scripts under `docker/`, `.env.example`, `.dockerignore`, `.gitattributes` (to keep shell scripts on LF line endings), `.gitignore` entries, `docs/running-locally.md`, a verification script under `tests/`, a README update, and SQL-authentication support in `tests/Invoke-DbTests.ps1`.
- **Developer machines:** Docker with Compose is required to use the containers. It is optional for everyone else: the LocalDB-based test run keeps working.
- **Dependencies:** the SQL Server 2025 and .NET SDK container images, and `sqlpackage`, `sqlcmd` and PowerShell, which are installed in the tools image.
