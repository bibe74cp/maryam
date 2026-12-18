# Design

## Context

The repository is greenfield: no code and no specs exist yet, so this change also sets the first layout. The target is SQL Server. Each client's databases live on a server specific to that client; Maryam itself only holds metadata about them. See `proposal.md` for the motivation and for what is out of scope (notably the rules for the production copies in the common Landing database, and provisioning).

Two kinds of things need a home:

- **Configuration and metadata** about clients, servers, connections, environments, sources, tables and columns. It is relational by nature and must be validated on entry.
- **Database objects** (the logging tables and procedures) that are identical in every client warehouse.

## Goals / Non-Goals

**Goals:**

- A single central Maryam database that is the only store of configuration and metadata, and that rejects invalid data through its own constraints and procedures.
- A logging core that deploys unchanged into every client warehouse.
- A clear, deterministic rule for where each source table lands.

**Non-Goals:**

- Creating client servers or databases, or deploying objects to them.
- Defining how the common Landing database is populated or sampled.
- Modelling layers beyond Landing.

## Decisions

### 1. All configuration lives in the Maryam database

Clients, servers, connections, environments and the source, table and column metadata are rows in tables of one central Maryam database. There are no configuration files in the repository.

*Why:* it is the single source of truth, constraints and foreign keys validate it on entry, and it needs no separate tooling to read or check.
*Alternatives:* YAML files in the repository (reviewable in a pull request, but needing a separate validator and a way to load them), or mirroring the metadata in files (rejected for now: one store only).

The Maryam database is organised in schemas:

- `cfg`: client, server, connection, database and environment.
- `meta`: source, source table, column.

### 2. Validation is done by the database

Rules from the specs are enforced with constraints (unique, check and foreign keys) wherever a constraint can express them, and in stored procedures otherwise. Changes to the metadata go through the stored procedures, which return errors that name the offending value.

*Why:* it is impossible to store data that breaks a rule, whatever the client of the database is.
*Alternatives:* a validator tool outside the database (rejected: a second place where the rules live).

### 3. Two SQL database projects under `core/`

The core is made of two SDK-style SQL database projects (`Microsoft.Build.Sql`), each building to a dacpac:

- the **Maryam database** (`cfg` and `meta`), deployed once;
- the **warehouse core** (`log` and the warehouse identity table), deployed into every client warehouse database.

*Why:* the two parts are deployed to different places, so they must be separate artifacts. One dacpac per part means the same artifact goes everywhere it belongs, which is what "identical across warehouses" asks for.
*Alternatives:* one project deployed to both places (would put the Maryam tables in every warehouse); one project per client (would defeat the shared core).

### 4. Each warehouse knows its own identity

The warehouse core contains a single-row table with the client identifier and the environment of the warehouse it is deployed in. The logging procedures read it to tag every execution, so callers do not pass it in.

*Why:* the same dacpac is deployed everywhere, so identity has to be data, not part of the build. It also removes parameters that could be passed wrongly.

### 5. Logging procedures log and re-raise

The error-logging procedure writes the error record and then re-throws the original error, so a logged failure still fails the caller. Executions and steps are linked by identifiers returned from the start procedures.

### 6. Landing layout and naming

Each client has one **common Landing database**, shared by DEV, QA and PROD, and each environment's warehouse database has a **`Landing` schema**. Each source table is marked as `COMMON` or `ENVIRONMENT`:

| Scope | Where it lands | Schema | Table name | Example |
| --- | --- | --- | --- | --- |
| `COMMON` | The client's common Landing database | the source name | `<schema>_<table>` | `CRM.dbo_Customers` |
| `ENVIRONMENT` | The environment's warehouse database | `Landing` | `<source>_<schema>_<table>` | `Landing.CRM_dbo_Orders` |

The rule is implemented once, as a function in the Maryam database that takes a table and an environment and returns the database, schema and table name. The names of the databases themselves (common Landing, DEV, QA and PROD warehouses) are not derived: they are recorded as data, with a uniqueness constraint per server.

*Why:* the common Landing holds one shared production copy, so it needs no environment in its name; environment tables sit in a schema of their own warehouse, so they must carry the source name in the table name to avoid collisions between sources.
*Alternatives:* a Landing database per environment (rejected by the requirements: a single shared Landing database), or deriving the database names (less flexible when the client already has a naming standard).

### 7. Connections never hold secrets

A connection records the server, database and authentication method, and a reference to where the credential is kept (for example, a secret in a vault). A check rejects values that look like a secret in place of a reference.

*Why:* the Maryam database is a store of metadata and must not become a store of credentials.
*Alternatives:* encrypted columns (puts key management inside the database and widens its sensitivity).

### 8. Metadata is audited with temporal tables

The metadata tables are system-versioned (temporal), so every change keeps the previous values with the time and, through a column holding the user, who made it.

*Why:* it gives an audit trail without writing audit code, and queries on past states come for free.
*Alternatives:* audit triggers or a log table written by the procedures (more code and easy to bypass).

### 9. Tests are written in T-SQL against a disposable SQL Server

Tests use tSQLt and run against a SQL Server instance that can be created and dropped freely (a local instance or a container). Each task that adds objects also adds their tests.

*Alternatives:* tests written in a general-purpose language (adds a second language to the project for no gain here).

## Risks / Trade-offs

- **The Maryam database becomes a single point of failure for configuration** → it is rebuilt from the SQL project, and regular backups are an operations matter for a later change.
- **A shared core means one bug reaches every client** → every core change is covered by tests and is rolled out through DEV, then QA, then PROD.
- **Production copies in the common Landing may expose sensitive data** → deliberately out of scope here; the proposal defers the rules, and nothing should be loaded into the common Landing until they exist.
- **Metadata held only in the database cannot be reviewed in a pull request** → the temporal tables give the history, and a file-based export can be added in a later change if wanted.
- **Landing table names can get long**, as the source, schema and table are joined → a limit check is part of the resolution function so that an over-long name is reported instead of truncated.

## Open Questions

- What is the preferred convention for naming the common Landing database and the warehouse databases (for example `<Client>_Landing`, `<Client>_DWH_<ENV>`)? Names are recorded as data, so any convention can be adopted without changing the design.
