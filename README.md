# Maryam

**Build, deploy and maintain data warehouse and data integration projects, on the Microsoft stack and beyond.**

> **Status:** early design. Work started in December 2026. The first public release is planned for **May 12th, 2027**. Nothing described below should be read as already implemented unless it says so.

## Why "Maryam"?

Maryam is named after [Maryam Mirzakhani](https://en.wikipedia.org/wiki/Maryam_Mirzakhani) (1977–2017), the Iranian mathematician who, in 2014, became the first woman to be awarded the Fields Medal, for her work on the geometry and dynamics of Riemann surfaces and their moduli spaces.

The first public version of this project will be released on **May 12th**, the [Women in Mathematics Day](https://may12.womeninmaths.org/), which marks her birthday. Naming a data tool after a mathematician is a small way to remember that data work, at its core, is about structure, rigor and care.

## What is this?

Maryam is a toolkit and a set of conventions for teams that build and run **data warehouses** and **data integration pipelines**. It is meant to take a project from first source connection to long-term maintenance without every team reinventing the same plumbing.

The primary target is the **Microsoft data stack**, with **SQL Server** as the warehouse and the central engine. Data is expected to come from many places, not only SQL Server.

### Intended sources

| Source | Notes |
| --- | --- |
| SQL Server | The home turf, both as a source and as the target |
| PostgreSQL | Relational source |
| MongoDB | Document source, which needs flattening and schema inference |
| Azure | Azure data services and storage |
| Salesforce | SaaS / CRM source |

More sources can be added over time. Adding a new one should be a contained, well-documented task.

### Intended scope

The project is organised around the three verbs in its tagline:

- **Build:** define sources, staging, transformations and warehouse models in a consistent, reviewable and repeatable way.
- **Deploy:** move changes across environments (dev, test, production) predictably, with versioned artifacts and no manual drift.
- **Maintain:** keep the warehouse healthy over time through monitoring, data quality checks, schema change handling, documentation and lineage.

The exact shape of each area (CLI, libraries, templates, project scaffolding, or a mix) is still to be decided and will be documented here as it firms up.

## Principles

- **Condensed experience.** The project distils more than 25 years of hands-on data work: the patterns that held up, and the mistakes worth not repeating.
- **Boring where it matters.** Warehouses should be reliable, auditable and easy to reason about. Cleverness is reserved for places where it pays off.
- **Everything as code.** Definitions, deployments and checks live in version control and can be reviewed like any other change.
- **Source-agnostic by design.** SQL Server is the center of gravity, but no source should be a special case in the core model.
- **Built for teams.** The tool should help colleagues work on the same project consistently, and make onboarding straightforward.

## How it is developed

Maryam is developed **mostly with AI assistance**, guided by the author's long experience in data engineering. The human role is to set direction, define the standards and review the result. Contributions and generated code are held to the same bar: they must be understandable, tested and consistent with the principles above.

### Spec-driven development with OpenSpec

The project follows a **spec-driven workflow** using [OpenSpec](https://github.com/Fission-AI/OpenSpec). Changes start as written proposals and specs, and the AI implements them only after they have been reviewed and agreed.

- `openspec/specs/` holds the current specifications: what the system does today.
- `openspec/changes/` holds proposed changes, each with its proposal, design notes, spec deltas and task list. Completed changes are archived once merged into the specs.
- `openspec/config.yaml` holds the project context and rules that guide every proposal.

A typical change goes through these steps:

1. Propose it with `/opsx:propose "your idea"` in Claude Code.
2. Review and refine the generated proposal, specs and tasks.
3. Implement the tasks.
4. Archive the change, so the specs reflect the new behaviour.

Because the specs are the source of truth, the repository documents what Maryam does and why, in a form that humans and AI assistants can both work from.

## Roadmap

| Milestone | Target |
| --- | --- |
| Project kickoff and README | December 2026 |
| Architecture and scope decisions | To be defined |
| First public release | **May 12th, 2027** |

A more detailed roadmap will follow once the architecture is settled.

## Repository layout

| Path | What it holds |
| --- | --- |
| `core/maryam-db/` | The **Maryam database** (SQL database project): all configuration and metadata, in the `cfg` schema (clients, servers, connections, environments, databases) and the `meta` schema (sources, tables, columns, where each table lands). Deployed once. |
| `core/warehouse-core/` | The **warehouse core** (SQL database project): the warehouse identity and the logging objects. The same dacpac is deployed into every client warehouse. |
| `web/backend/`, `web/frontend/` | The **web application**: a Node.js backend and an Astro frontend styled with Tailwind CSS, each in its own container. The backend has a health endpoint, sign-in with sessions, a user management script and the configuration API; the frontend has a login page and requires signing in before any other page, the home page shows whether the backend and the database are up, and pages manage the configuration records. Connections to SQL Server and PostgreSQL databases are created through a wizard and can be **tested** from the backend, before or after saving, with a password typed for each test and never stored. A saved SQL Server or PostgreSQL connection can also browse visible tables and explicitly synchronize selected definitions into warehouse metadata without deleting absent tables or columns. |
| `docker-compose.yml`, `docker/`, `.env.example` | The Maryam database as a SQL Server 2025 container, with its deployment job and a disposable SQL Server for the tests, a PostgreSQL container to try connection tests against, plus the web backend and frontend. Settings go in `.env`, copied from `.env.example`. |
| `tests/` | tSQLt tests for both projects, `Invoke-DbTests.ps1`, which builds, deploys to a disposable SQL Server and runs them, and `Test-DockerDatabase.ps1` and `Test-WebApplication.ps1`, which check the container setup. |
| `docs/` | How to use what exists: [clients and environments](docs/clients-and-environments.md), [warehouse metadata](docs/warehouse-metadata.md) and [warehouse core logging](docs/core-logging.md) [running the database in Docker](docs/running-locally.md) and [the web application](docs/web-application.md). |
| `openspec/` | The specifications and the changes that drive development. |

Maryam only **records metadata** about each client's servers and databases. Each client's databases are deployed on a server of their own, and each has a common Landing database (a shared copy of production data) plus a `Landing` schema in every environment's warehouse.

## Getting started

### With Docker

Requirements: Docker with Compose. The optional Windows local vault also requires Node.js 24 or later on the host. Copy `.env.example` to `.env`, set the SQL Server password and accept the SQL Server licence there, then:

```powershell
docker-compose up -d              # SQL Server 2025 with the Maryam database deployed (127.0.0.1:1433), the backend (127.0.0.1:3000) and the web page (http://127.0.0.1:4321)
docker-compose run --rm tests     # the whole tSQLt suite, on a disposable SQL Server
```

See [running the database in Docker](docs/running-locally.md) for the settings, how data is kept, and troubleshooting, and [the web application](docs/web-application.md) for the backend and frontend. To start only the database: `docker-compose up -d sqlserver deploy`.

The web application requires a session for every page and backend route except the login page and `/health`. Create an account with:

```powershell
docker-compose exec backend npm run user -- create alice
```

It asks for the password twice without echoing it; see [the web application](docs/web-application.md#managing-accounts-from-the-command-line) for the other commands (`passwd`, `enable`, `disable`) and the piped form used by scripts.

### With LocalDB (Windows)

Requirements: the .NET SDK, `sqlpackage`, `sqlcmd`, PowerShell 7 and SQL Server LocalDB (or another disposable SQL Server instance).

Build both SQL projects and run all the tests:

```powershell
./tests/Invoke-DbTests.ps1
```

The script uses a dedicated LocalDB instance named `MaryamTests`, because the test framework needs instance-level settings that must not touch a real server. Use `-Target maryam-db` or `-Target warehouse-core` to run one project, and `-Server` to use another instance. Deploying to client servers is not part of this version.

## Contributing

The project is at too early a stage to accept external contributions. This section will be updated as the structure and workflow take shape.

## License

To be decided before the first public release.

## Author

Created by Alberto Turelli ([CodicePlastico](https://www.codiceplastico.com)) and colleagues.
