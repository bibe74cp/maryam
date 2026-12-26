# Maryam

**Build, deploy and maintain data warehouse and data integration projects, on the Microsoft stack and beyond.**

> **Status:** active development. The current implementation is a local-development foundation for warehouse configuration and metadata management; it does not yet build or run data pipelines. A first public release is targeted for **May 12th, 2027**.

## Why "Maryam"?

Maryam is named after [Maryam Mirzakhani](https://en.wikipedia.org/wiki/Maryam_Mirzakhani) (1977–2017), the Iranian mathematician who, in 2014, became the first woman to be awarded the Fields Medal, for her work on the geometry and dynamics of Riemann surfaces and their moduli spaces.

The planned first public release date, **May 12th**, is [Women in Mathematics Day](https://may12.womeninmaths.org/), which marks her birthday. Naming a data tool after a mathematician is a small way to remember that data work, at its core, is about structure, rigor and care.

## What Maryam is today

Maryam is a SQL Server-centred control and metadata application for teams that manage data warehouse environments. It provides a central **Maryam database** for client configuration and source metadata, a shared **warehouse core** for warehouse identity and load logging, and a web application for managing and exploring that configuration.

### Available now

- **Client and environment registry:** records each client's server, a common Landing database, and separate warehouse databases for the fixed `DEV`, `QA` and `PROD` environments. Database names are recorded, not created or inferred by Maryam.
- **Connection management:** records SQL Server and PostgreSQL connection settings, authentication options and the latest test result. `Secret` passwords saved for later use are encrypted by the backend; a password is never returned to the UI or API. SQL Server and PostgreSQL connections can be tested.
- **Warehouse source metadata:** records sources, tables, columns and whether each table lands in the common Landing database or an environment warehouse. The metadata catalog recognises SQL Server, PostgreSQL, MongoDB, Azure and Salesforce source types, but live connection testing and schema discovery currently support only SQL Server and PostgreSQL.
- **Explicit schema discovery and sync:** for a saved SQL Server or PostgreSQL connection, users can browse visible tables and synchronize selected discovered definitions into metadata. Sync is atomic and non-destructive: it does not delete tables or columns missing from discovery.
- **Warehouse identity and logging:** the same warehouse-core SQL project can be deployed to each client warehouse. It records warehouse identity and load executions, steps and errors; it does not run the loads itself.
- **Authenticated web UI:** a TypeScript/Fastify backend and Astro/Tailwind frontend provide sign-in, health status, pages for managing registry records, and a table-browser workflow for source metadata. User accounts are administered through a backend command-line tool.
- **Local development and tests:** Docker Compose starts the SQL Server 2025 development database, deploys the Maryam database and starts the web application. Database tests run against a separate disposable SQL Server; a PostgreSQL test container is available for connection and discovery checks.

### What it does not do yet

Maryam records configuration and metadata; it does not provision client infrastructure or databases, copy source data, create Landing tables, execute ETL/ELT pipelines or transformations, or deploy warehouse changes to client environments. Monitoring, data-quality checks and broader pipeline build/deployment workflows are future scope, not current features. The local Windows Credential Manager vault is specified in OpenSpec but is not implemented.

## Data model at a glance

The **Maryam database** is the central registry. Its `cfg` schema holds clients, their recorded server, connections and environment databases; `meta` holds source/table/column definitions and landing rules; `app` holds web-application users and sessions. Maryam stores connection test outcomes and encrypted saved `Secret` credentials, but not clients' operational data.

The intended client topology is three warehouse databases (one per environment) and one common Landing database; the registry can be incomplete while it is being configured. For a source table, `COMMON` resolves to a schema and table in that common database; `ENVIRONMENT` resolves to the `Landing` schema in each environment's warehouse. These are metadata-based destinations: Maryam does not populate them.

The separate **warehouse-core** SQL project is deployed as the same dacpac to each warehouse. Its identity distinguishes the client and environment, while its `log` objects capture execution, step and error history for work run by other processes.

## Repository layout

| Path | What it holds |
| --- | --- |
| `core/maryam-db/` | SQL database project for the central registry, source metadata, application users and sessions. |
| `core/warehouse-core/` | SQL database project for warehouse identity and execution logging, deployed consistently to each client warehouse. |
| `web/backend/` | TypeScript/Fastify API, SQL Server and PostgreSQL connection operations, authentication and command-line user management. |
| `web/frontend/` | Astro/Tailwind web application, including sign-in and configuration pages. |
| `docker-compose.yml`, `docker/`, `.env.example` | Local development stack, SQL project deployment/test tooling and environment-variable template. |
| `tests/` | tSQLt suites for both SQL projects and scripts for running them and checking the Docker/web setup. |
| `docs/` | Guidance for [clients and environments](docs/clients-and-environments.md), [warehouse metadata](docs/warehouse-metadata.md), [warehouse-core logging](docs/core-logging.md), [running locally](docs/running-locally.md) and [the web application](docs/web-application.md). |
| `openspec/` | Current behavioral specifications and proposed changes used to guide development. |

## How it is developed

Maryam is developed with AI assistance under human direction and review. The project uses [OpenSpec](https://github.com/Fission-AI/OpenSpec) to make proposed behavior and implementation tasks explicit:

- `openspec/specs/` describes behavior that is part of the current specification.
- `openspec/changes/` contains proposals, design notes, specification deltas and task lists for work in progress.
- Completed changes are archived and their specifications synchronized with the current behavior.

The usual flow is to propose a change, review its artifacts, implement the agreed tasks, then archive the completed change. Code and generated changes are expected to be understandable, tested and consistent with the specifications.

## Roadmap

The current milestone is to establish the registry, metadata model, web interface, warehouse logging foundation and repeatable local test setup. The broader build/deploy/maintain vision is still being shaped; additional milestones have not yet been committed. The first public release is targeted for **May 12th, 2027**.

## Getting started

### With Docker

Requirements: Docker with Compose. Copy `.env.example` to `.env` and set its required values, including the SQL Server and application-user passwords, `ACCEPT_EULA=Y` after reading the SQL Server licence, and a 64-character hexadecimal `CONNECTION_CREDENTIAL_ENCRYPTION_KEY` for saved connection passwords. The web application and its required encryption key start with the database.

```powershell
docker-compose up -d              # SQL Server, database deployment, backend and frontend
docker-compose run --rm tests     # the whole tSQLt suite on a disposable SQL Server
```

Open the web application at <http://127.0.0.1:4321>. See [running locally](docs/running-locally.md) for settings, data persistence and troubleshooting, and [the web application](docs/web-application.md) for its API and pages. The optional PostgreSQL test target is started separately; it is not part of the default stack.

Create a sign-in account with:

```powershell
docker-compose exec backend npm run user -- create alice
```

The command asks for the password twice without echoing it. See [managing accounts](docs/web-application.md#managing-accounts-from-the-command-line) for other commands.

### With LocalDB (Windows)

Requirements: the .NET SDK, `sqlpackage`, `sqlcmd`, PowerShell 7 and SQL Server LocalDB (or another disposable SQL Server instance).

Build both SQL projects and run their tests:

```powershell
./tests/Invoke-DbTests.ps1
```

The script uses a dedicated LocalDB instance named `MaryamTests`, so the test framework's instance-level settings do not touch a real server. Use `-Target maryam-db` or `-Target warehouse-core` to run one project, and `-Server` to use another instance.

## Contributing

The project is still in early development. Please discuss proposed contributions with the maintainers before starting substantial work.

## License

To be decided before the first public release.

## Author

Created by Alberto Turelli ([CodicePlastico](https://www.codiceplastico.com)) and colleagues.
