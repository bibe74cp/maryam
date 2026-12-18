# Design

## Context

The repository has the Maryam database and the warehouse core as SDK-style SQL projects (target `Sql160`, which SQL Server 2025 also runs), a tSQLt test suite, and `tests/Invoke-DbTests.ps1`, which builds, deploys and tests on a disposable LocalDB instance using Windows authentication. There is no Docker setup yet. Docker is installed on the development machine (the standalone `docker-compose` v5, which is the command the request names); the Docker daemon needs to be running for the verification tasks. See `proposal.md` for motivation and scope; the requirements are in the `database-container` spec.

## Goals / Non-Goals

**Goals:**

- `docker-compose up -d` from a clean checkout (plus a settings file) gives a running, fully deployed Maryam database on SQL Server 2025.
- The same command works again after a project change and applies the change without losing data.
- One command runs the same tSQLt suite in containers, with no effect on the development database.
- No credentials in the repository; the licence is accepted by the user, never for them.

**Non-Goals:**

- Production use, backups, high availability, a CI pipeline.
- Anything about client servers or the warehouse core deployment.

## Decisions

### 1. Four services around one tools image

- `sqlserver`: the development database, `mcr.microsoft.com/mssql/server:2025-latest`, with a named volume and a loopback port.
- `deploy`: one-shot; waits for `sqlserver`, builds and publishes the Maryam database, exits.
- `sqlserver-test`: a second, disposable SQL Server for the tests (profile `test`), with no published port and no volume.
- `tests`: one-shot (profile `test`); waits for `sqlserver-test`, then builds both projects and runs the suite against it.

`deploy` and `tests` use one **tools image** built from `docker/tools/Dockerfile`: the .NET SDK, `sqlpackage`, `sqlcmd` and PowerShell. The compose file is `docker-compose.yml` at the root, written so that both `docker-compose` and `docker compose` accept it. The tests run with `docker-compose run --rm tests`; `up -d` never starts the test services.

*Why:* keeping the server images unmodified, and the one-shot jobs re-runnable on their own (`docker-compose run --rm deploy`), is simpler than baking logic into a server image. A separate test server keeps tSQLt's instance-level change (CLR enabled) and its test databases away from the development database.
*Alternatives:* running the tests on the development server (a second database on the same instance would still change its CLR setting), or a custom SQL Server image that deploys on start (couples the two, and SQL Server images have no init hook).

`docker-compose up -d` returns once the containers are started, not when `deploy` has finished; completion is visible with `docker-compose ps -a` and `docker-compose logs deploy`, and the verification script waits for it.

### 2. The jobs build the projects from the repository at start

At start the `deploy` and `tests` scripts copy the projects from a read-only mount of the repository into a scratch directory, build there, and publish from there. A named volume caches NuGet packages so later runs are fast.

*Why:* a plain `docker-compose up -d` always deploys the current project, and the tests always test the current code. Baking the dacpac into the image would need `--build` after every change, and a forgotten flag would silently deploy an old schema. Building in a scratch copy also keeps `bin/` and `obj/` out of the host's working tree.
*Alternatives:* building on the host first (needs the SDK on the host, which this change is meant to avoid).

### 3. Publish is incremental and refuses data loss

`deploy` publishes with `sqlpackage` using the defaults that apply only differences, `BlockOnPossibleDataLoss=True` and no dropping of objects that are not in the project. The target database is created if it does not exist, with the collation of the project. The server, login and password are passed as separate parameters instead of a connection string, so special characters in the password need no quoting. A failed publish makes the script, and so the container, exit non-zero.

Two things found while implementing this shape the publish step. First, a publish to a fresh SQL Server 2025 container can take from about a minute and a half to more than ten minutes in its initialisation phase on a busy machine (a SQL Server 2022 container took about a minute on the same machine, and a plain 2025 container with no Compose involved showed the same slowness), so the script passes generous connection and command timeouts instead of letting sqlpackage give up after about ten minutes. Second, sqlpackage compared some check constraints as different after every publish and dropped and recreated them (those written with `IN (...)`, with `COLLATE`, or with `NOT LIKE`), which broke the "no change means no change" requirement; the constraints in `core/maryam-db` are now written in the form SQL Server stores them (`OR` chains in reverse order, `NOT col LIKE`, listed characters instead of `COLLATE` ranges), with a comment saying why.

### 4. Settings come from `.env`; each developer fills it in from the example

Compose reads `.env` automatically. `.env.example` is committed, and developers copy it to `.env` and set the values. It lists:

- `MSSQL_SA_PASSWORD` (required; SQL Server needs a complex password of at least 8 characters),
- `ACCEPT_EULA` (required; left empty in the example so the user types the acceptance),
- `MSSQL_PORT` (optional, default 1433),
- `MSSQL_DATABASE` (optional, default `Maryam`).

The compose file uses the `${VAR:?message}` form for the two required values, so compose stops with a clear message before creating anything when they are unset or empty. The SQL Server 2025 image starts whatever `ACCEPT_EULA` holds (checked with `N`), so the `sqlserver` service has an entrypoint that stops the container, with a message, before SQL Server starts unless the answer is `Y` or `YES`. The tools image installs Microsoft's `sqlcmd` package, which also needs the licence accepted, so the same `ACCEPT_EULA` value is passed to the image build as a build argument; nothing in the repository accepts a licence. `.env` is ignored by git.

*Alternatives:* Docker secrets (more machinery than a local development database needs), or a default password (a secret in the repository, and a trap if the setup is ever copied to a shared machine).

### 5. Loopback-only port, named volume, health check

The port is published as `127.0.0.1:${MSSQL_PORT:-1433}:1433`, so nothing on the network can reach it. Data lives in the named volume `maryam-sqldata` mounted at `/var/opt/mssql`. The health check makes `healthy` mean the server accepts logins, and `deploy` starts only on `service_healthy`.

The SQL Server 2025 image (checked on Ubuntu 24.04, running as the `mssql` user) does ship `sqlcmd` at `/opt/mssql-tools18/bin/sqlcmd`, although not on the `PATH`. The health check therefore runs that `sqlcmd` with a `SELECT 1` as the SA login, with no fallback needed. The `deploy` and `tests` scripts still retry their login for a short time before they publish, because a healthy server can be restarted by SQL Server during its first start.

### 6. SQL Server 2025, Developer edition, amd64

The server image is `mcr.microsoft.com/mssql/server:2025-latest` with `MSSQL_PID=Developer`, which is free for development and testing and not licensed for production. The services are pinned to `linux/amd64`; on ARM machines they run under emulation. The projects keep targeting `Sql160`, which SQL Server 2025 runs; moving them to the 2025 target platform is a separate change.

### 7. The tests run through the existing script

`tests/Invoke-DbTests.ps1` gains `-SqlUser` and `-SqlPassword` parameters (the password can also come from the `MSSQL_SA_PASSWORD` environment variable), used with `-Server`. Without them it keeps using Windows authentication, so the LocalDB run is unchanged. The tools image installs the classic `sqlcmd` (`mssql-tools18`), whose sessions start with `QUOTED_IDENTIFIER` off, unlike the `sqlcmd` used on Windows; filtered indexes need it on, so the script passes `-I` to `sqlcmd` in both environments. The `tests` service runs this script, inside the tools image, against `sqlserver-test`, so there is one suite and one script for both environments, including the warehouse core parity check. tSQLt needs CLR enabled on the instance and installs its assembly; both are changes on the disposable test server only.

*Alternatives:* a separate bash test runner for the container (two runners to keep in step), or running the suite on the development server (see decision 1).

### 8. A script verifies the container behaviour end to end

`tests/Test-DockerDatabase.ps1` exercises the spec scenarios against throwaway stacks, using its own Compose project name, port and settings file so it never touches a developer's running container: missing password, missing licence, first start, server version, reference data, idempotent restart, data kept across `down` and `up`, data lost after `down -v`, loopback binding, a different port, a failing deployment, the test command passing and failing, the development data left untouched, and no test data left after removal. A `.gitattributes` keeps `*.sh` on LF, and the Dockerfile also strips any CR, because a shell script with CRLF endings fails in the container.

## Risks / Trade-offs

- **`2025-latest` moves over time** → the projects target `Sql160`, so a newer cumulative update is expected to be compatible; pin an exact tag if a change in the image ever breaks the deployment.
- **tSQLt on SQL Server for Linux** → it ran on LocalDB 2025 on Windows; the Linux container is a new platform for it, and its CLR assembly loading is the thing to watch. A failure shows up immediately in the first container test run, and the task list leaves room to resolve it before anything else depends on it.
- **Two SQL Server instances at once** (development and test) need about 2 GB of memory each → the test server only runs while the tests do, and `down` removes it.
- **First start is slow** (image pulls of several GB, NuGet restore, and a first publish that took between about two and ten minutes on the development machine) → later starts take about a minute thanks to the images and the NuGet cache volume, and the publish timeouts are long enough for a busy machine.
- **The `sqlpackage` tool is installed unpinned** in the tools image, so a rebuild can bring a newer version → pin it if a newer version ever changes the comparison of constraints or breaks the publish.
- **Port 1433 may already be used** (for example by a local SQL Server) → the port is configurable, and the docs say so.
- **The SDK or `sqlpackage` versions may not match** the project's `Microsoft.Build.Sql` version → the Dockerfile pins the SDK major version, and the verification script catches a mismatch.
- **Apple Silicon and some ARM Windows machines** run the amd64 images under emulation, which is slower and sometimes unreliable → noted in the docs.
- **A password in `.env` is plain text on disk** → acceptable for a local development database, and the file is ignored by git.

## Open Questions

- Whether a CI pipeline should call `docker-compose run --rm tests` is left for a later change; nothing in this design prevents it.
