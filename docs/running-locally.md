# Running the database locally with Docker

The Maryam database can run as a SQL Server 2025 container, started with one command, with its schema deployed and its data kept between runs. The same containers can run the whole test suite on a disposable SQL Server.

This is for local development and testing: the container runs SQL Server **Developer edition**, which is not licensed for production use. Maryam only records metadata about clients' servers; it does not deploy anything to them.

## Requirements

- Docker with Compose (`docker-compose` or `docker compose`). Docker must be running.
- About 2 GB of free memory for the database, and another 2 GB while the tests run.
- Internet access the first time, to pull the images (several GB) and restore the .NET packages. Later runs use the caches.
- On Apple Silicon and other ARM machines the images run under emulation, which is slower and sometimes unreliable.

## Settings

Copy `.env.example` to `.env` and fill it in. `.env` holds the password, is ignored by git, and must never be committed.

| Setting | Required | Meaning |
| --- | --- | --- |
| `MSSQL_SA_PASSWORD` | yes | Password of the `sa` login. SQL Server rejects weak passwords: use at least 8 characters, with upper and lower case letters, digits and symbols. |
| `MARYAM_APP_USER` | no | Name of the application login the web backend uses instead of `sa`, default `maryam_app`. The `deploy` job creates it. |
| `MARYAM_APP_PASSWORD` | yes | Password of the application login, with the same strength rules as the `sa` password. Changing it and running `deploy` again sets the new password. |
| `ACCEPT_EULA` | yes | Set it to `Y` once you have read the [SQL Server licence](https://go.microsoft.com/fwlink/?linkid=857698). Nothing in this repository accepts it for you. |
| `MSSQL_PORT` | no | Port on this machine, default `1433`. Change it if another SQL Server already uses 1433. |
| `MSSQL_DATABASE` | no | Name of the Maryam database, default `Maryam`. |
| `POSTGRES_TEST_PASSWORD` | no | Password of the `postgres` user of the `postgres-test` container (see [A PostgreSQL target for connection tests](#a-postgresql-target-for-connection-tests)). Its default is for local development only. |

If a password or the licence answer is missing, `docker-compose up -d` stops with a message before it starts anything. A licence answer other than `Y` keeps SQL Server from starting.

## Start the database

```powershell
docker-compose up -d
```

This starts SQL Server and then a one-shot `deploy` job that builds `core/maryam-db` from this repository and publishes it. To start only the database, name the services: `docker-compose up -d sqlserver deploy`. The web backend and frontend start with the rest of the stack: see [the web application](web-application.md). `up -d` returns when the containers have started; any service that depends on `deploy` completing successfully makes it wait until the deployment has finished. Check on it with:

```powershell
docker-compose ps -a            # sqlserver should be "running (healthy)", deploy "exited (0)"
docker-compose logs deploy      # the build and the publish
```

The first start takes several minutes: images and packages are downloaded, and SQL Server 2025's first publish can take from a couple of minutes to ten or more on a busy machine. Later starts take about a minute.

The database is published on `127.0.0.1` only, so it is not reachable from the network. Connect with any client, for example `sqlcmd`:

```powershell
sqlcmd -S 127.0.0.1,1433 -U sa -P "<your password>" -C -d Maryam -Q "SELECT EnvironmentCode FROM cfg.Environment"
```

### Deploying again

Run `docker-compose up -d` again after changing `core/maryam-db`, or run only the deployment with `docker-compose run --rm deploy`. It applies only the differences and keeps the data. A change that would lose data (for example dropping a column that holds values) is refused: `deploy` exits with a non-zero status and its log says why, for example `Rows were detected. The schema update is terminating because data loss might occur.`

If you change the scripts under `docker/tools`, add `--build` so the tools image is rebuilt.

## Where the data lives

The database files are in the named volume `maryam-sqldata`.

| Command | Effect on the data |
| --- | --- |
| `docker-compose stop` / `docker-compose down` | Kept. The next `up -d` finds it. |
| `docker-compose down -v` | **Deleted**, together with the NuGet cache. The next `up -d` creates the database again from the project. |

## Run the tests

```powershell
docker-compose run --rm tests
```

This starts a separate, disposable SQL Server (`sqlserver-test`), builds both SQL projects, and runs the whole tSQLt suite there with the same script as the LocalDB run (`tests/Invoke-DbTests.ps1`), including the warehouse core parity check. It exits with status 0 when everything passes and with a non-zero status when any test fails; the report names the failing tests.

The test server has no published port and no volume, so the tests do not touch the development database, its data or its server settings. When you are done, remove the test server:

```powershell
docker-compose --profile test down
```

Set `TEST_TARGET` to `maryam-db` or `warehouse-core` to run only one project. Running the tests on LocalDB instead (Windows) is described in the README.

## A PostgreSQL target for connection tests

The web application can test that a connection reaches its database (see [web-application.md](web-application.md#testing-connections)). The development SQL Server (`sqlserver`) is the local SQL Server target. For PostgreSQL there is a separate container, `postgres-test`, in the same `test` profile, so `docker-compose up -d` never starts it:

```powershell
docker-compose --profile test up -d postgres-test
```

It runs the official `postgres:17` image with no published port and no volume: only the other containers on the Compose network reach it, as `postgres-test` on port 5432, and its data goes away with the container. Sign in as user `postgres` with the password from `POSTGRES_TEST_PASSWORD` (default `Maryam-Dev-Postgres-1`), to database `postgres`. It does not offer TLS, so a connection to it needs `requiresEncryption` off; with encryption on, the test answers `Encryption`. `docker-compose --profile test down` removes it with the test SQL Server.

## Checking the container setup itself

```powershell
./tests/Test-DockerDatabase.ps1
```

This exercises the behaviour described here (settings checks, first start, repeatable deployment, persistence, port binding, failing deployment, the test command) on a throwaway stack with its own project name and port, so it does not disturb a running development database. It takes a while. It reads the licence answer from `ACCEPT_EULA` in your environment or `.env` and stops if it is not `Y`. Use `-Only` to run some checks, for example `-Only 'port', 'persist'`.

## Troubleshooting

- **`port is already allocated`** or the container does not start: another program uses the port. Set `MSSQL_PORT` in `.env`.
- **`required variable ... is missing a value`**: fill in `.env` as described above.
- **The deploy job exited with a non-zero status**: read `docker-compose logs deploy`. The last lines name the cause.
- **A shell script fails with `bad interpreter` or `\r`**: a script was saved with Windows line endings. `.gitattributes` keeps `*.sh` on LF; re-checkout the file.
- **Start from scratch**: `docker-compose down -v` then `docker-compose up -d`.
