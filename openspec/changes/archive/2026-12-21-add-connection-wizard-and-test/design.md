# Design

## Context

See `proposal.md` for the motivation, and the deltas under `specs/` (`connection-testing`, `client-registry`, `web-configuration-management`) for the required behavior.

Current state that shapes the approach:

- **`cfg.Connection`** holds:
  - `ConnectionName`, `ServerName` and an optional `DatabaseName`.
  - `AuthenticationMethod`, one of `Secret`, `ManagedIdentity` or `Integrated`.
  - `CredentialRef`, required exactly for `Secret` and checked to look like `scheme://path`.

  Writes go only through `cfg.AddConnection` and `cfg.UpdateConnection`. They throw errors in the `5102x` block that name the offending value. `cfg.UpdateServer` moves a client's connections to the new server name.
- **Constraints** are written in the `sqlpackage`-stable form: `OR` instead of `IN`, and no character ranges. The deploy is incremental and fails on data loss.
- **Free error numbers:** `51027`–`51029` are free in the connection block. `51030`–`51073` are used by other areas, and `51080` onwards is free.
- **`meta.Source.SourceType`** already spells the engines `SQL Server` and `PostgreSQL`.
- **Backend:** Fastify on Node 24 in a `node:24-slim` Linux container, with `mssql` 12 (tedious) for the Maryam database and the default Fastify logger, which does not log request bodies. Routes take an injected `ConfigurationStore` and map `51xxx` to 400 and `519xx` to 404 (`api-errors.ts`).
- **Frontend:** Astro SSR pages with server-side form handling and no client-side framework. Helpers live in `src/lib` with unit tests. Connection pages are under `src/pages/connections/`.
- **Decisions already made with the user:**
  - Passwords are typed for each test and never stored.
  - `Integrated` is tested through NTLM with a typed domain account.
  - `ManagedIdentity` is kept but cannot be tested.
  - A test is optional before saving.

## Goals / Non-Goals

**Goals:**

- One test path, `testConnection(parameters, credential)`, shared by the unsaved test, the saved test and the save-after-test in the wizard. Each engine gets its own driver adapter behind one interface.
- Connection rules stay in SQL. The backend runs the same validation before a test of unsaved values by calling a validating procedure, so the test and the save can never disagree.
- A credential exists only for the length of one HTTP request in the backend, and only as a form field in one frontend submission.
- A wizard that works without JavaScript, carries non-secret values between steps, and is testable through `src/lib` helpers.

**Non-Goals:**

- Connection pooling to target databases: every test opens one connection and closes it.
- Resolving `CredentialRef`, Kerberos, `ManagedIdentity` token acquisition.
- Allow-listing target hosts or rate-limiting tests (see Risks).
- A test history table: only the latest result is kept.

## Decisions

### Data model: new columns on `cfg.Connection`

Names follow the project's PascalCase style and the `database-naming` rules (`Requires`/`Allow` for yes/no values, `Ts` for date and time, readable status text with a `CHECK`). The engine values reuse the spelling of `meta.Source.SourceType`.

| Column | Type | Rule |
| --- | --- | --- |
| `DatabaseEngine` | `VARCHAR(20) NOT NULL`, default `'SQL Server'` | `'SQL Server'` or `'PostgreSQL'` |
| `Port` | `INT NULL` | `NULL` or 1–65535 |
| `LoginName` | `NVARCHAR(128) NULL` | Not blank and present exactly when `AuthenticationMethod = 'Secret'` |
| `RequiresEncryption` | `BIT NOT NULL`, default `1` | SQL Server `encrypt`; PostgreSQL `ssl` |
| `AllowUntrustedCertificate` | `BIT NOT NULL`, default `0` | SQL Server `trustServerCertificate`; PostgreSQL `rejectUnauthorized = false` |
| `LastTestedTs` | `DATETIME2(0) NULL` (UTC) | |
| `LastTestStatus` | `VARCHAR(10) NULL` | `'Succeeded'` or `'Failed'`; `NULL` means untested |
| `LastTestFailureCategory` | `VARCHAR(30) NULL` | One of `Unreachable`, `LoginFailed`, `DatabaseNotFound`, `Timeout`, `Encryption`, `UnsupportedAuthentication`, `Other`; present exactly when the status is `Failed` |
| `LastTestMessage` | `NVARCHAR(400) NULL` | Server version on success, sanitized message on failure |

There are two more table-level checks:

- `CK_Connection_Engine_AuthenticationMethod` rejects `Integrated` with `PostgreSQL`.
- A check ties `LastTestedTs` and `LastTestStatus`: both are present or both are absent.

Existing rows deploy through the defaults: SQL Server, encryption on, untested, no port. Existing `Secret` rows have no `LoginName`, which would break the new rule. `Script.PostDeployment.sql` fills `LoginName` from `ConnectionName` for those rows, a placeholder the user can correct, and prints how many rows it filled. This works because of the order of a `sqlpackage` publish: it adds the columns, creates new checks `WITH NOCHECK`, runs the post-deployment script, and only then checks existing data against the new checks (`WITH CHECK CHECK CONSTRAINT`). The fill is idempotent: once filled, no row matches again.

*Rejected during implementation:* a pre-deployment script that adds and fills the column. `sqlpackage` computes its plan before the pre-deployment script runs, so the plan still holds `ALTER TABLE ... ADD [LoginName]`, which fails once the script has added the column.

Every check that compares a nullable column spells out `IS NOT NULL` (for example `[AuthenticationMethod] = 'Secret' AND [LoginName] IS NOT NULL AND LEN(...) > 0`). A comparison with `NULL` is unknown, and a `CHECK` lets an unknown result pass, so without it a `Secret` row with no login, or a test time with no status, would be accepted. *Alternative:* allow a `NULL` login for `Secret`. That would make every saved `Secret` connection untestable until edited, and it weakens the rule for every future row.

*Alternatives considered:*
- A separate `cfg.ConnectionTest` history table: more than the spec needs. It can be added later without changing the columns' meaning.
- A JSON column of driver options: opaque to constraints and to the pages.
- An engine lookup table: the engines are fixed by code, since each needs a driver, so a `CHECK` is the right tool.

### Procedures

- `cfg.AddConnection` and `cfg.UpdateConnection` gain `@DatabaseEngine`, `@Port`, `@LoginName`, `@RequiresEncryption` and `@AllowUntrustedCertificate`. Parameters are optional where a default exists, so existing callers and tests keep working.
- `cfg.UpdateConnection` clears the `LastTest*` columns when any reachability value changes, using a null-safe comparison of old and new values. A rename alone keeps them.
- `cfg.UpdateServer` clears them on the connections it moves.
- New errors, all naming the offending value:

  | Number | Meaning |
  | --- | --- |
  | `51027` | Unknown engine |
  | `51028` | Method not allowed for the engine |
  | `51029` | Port out of range |
  | `51080` | `LoginName` missing, blank or present when not allowed |
  | `51083` | `RecordConnectionTest`: invalid test result |

  The existing `51023` stays as it is.
- New `cfg.ValidateConnection` takes the same parameters as `AddConnection` without writing anything. It runs the same checks by attempting the insert inside a transaction that is always rolled back, so the rules have one implementation, and rethrows the mapped error. The backend calls it before testing unsaved values.
- New `cfg.RecordConnectionTest` (`@ConnectionId`, `@Succeeded`, `@FailureCategory`, `@Message`, optional `@TestedTs`) sets the `LastTest*` columns, with `SYSUTCDATETIME()` when `@TestedTs` is left out. The save after a wizard test passes the original time of the test (see the pending result below). It answers `51904` for a missing connection and `51083` for an invalid result: a failure without a known category, or a success with one.

*Alternative:* duplicate the rules in TypeScript for the unsaved test. That is rejected because it creates two places where the rules can drift. The rollback approach costs one round-trip to the Maryam database, which is negligible next to a network connection test.

### Backend: the connection tester

`web/backend/src/connection-test/` exposes:

```ts
testConnection(target: ConnectionTarget, credential: TestCredential | undefined, options?: { timeoutMs }): Promise<TestOutcome>
```

- `ConnectionTarget` holds the non-secret parameters.
- `TestCredential` is one of:
  - `{ kind: 'password'; password }` for `Secret`, used with the stored `LoginName`.
  - `{ kind: 'windows'; domain; userName; password }` for `Integrated`.
- `TestOutcome` is `{ succeeded: true; serverVersion }` or `{ succeeded: false; category; message }`.

Behavior:

- `ManagedIdentity` short-circuits to `UnsupportedAuthentication`.
- A missing credential is a validation error (400) rather than an outcome, so nothing is stored for it.

**Adapters:**

- **SQL Server:** `new sql.ConnectionPool({ server, port, database, options: { encrypt, trustServerCertificate }, connectionTimeout, requestTimeout, pool: { max: 1 } })`.
  - Authentication is `default` (user and password) for `Secret`, and `ntlm` with `{ domain, userName, password }` for `Integrated`.
  - The query is `SELECT CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(128)), @@VERSION`, which reads only.
  - The pool is always closed in `finally`.
  - Without a database, SQL Server uses the login's default database.
- **PostgreSQL:** a new `pg` dependency (`pg.Client`), with `ssl` set to `false` or to `{ rejectUnauthorized: !allowUntrusted }` and `connectionTimeoutMillis`, then `SHOW server_version`.
  - Without a database, the client connects to `postgres`, recorded as the engine default in the docs. The spec's "engine default" scenario relies on that.
  - The client is closed in `finally`.
- **Missing database on SQL Server:** SQL Server answers a missing database with error 4060 followed by the generic login failure 18456, and tedious keeps only the last one, so the driver reports just `ELOGIN` "Login failed". After an `ELOGIN` on a named database, the SQL Server adapter therefore opens a second connection with the same credential and no database, runs no query, and closes it. If that login works, the adapter raises error 4060 and the test answers `DatabaseNotFound`; otherwise it stays `LoginFailed`. The probe reads nothing and stays inside the same time limit.
- **Default ports:** 1433 and 5432, applied by the adapter when `Port` is `NULL`. The frontend shows the same values as hints.

**Time limit:** both drivers get a 15 s connect timeout and a 10 s query timeout. An outer `AbortSignal.timeout(25_000)` race guarantees the 30 s bound from the spec even when a driver hangs. Each test uses its own connection, so the event loop and other requests are unaffected.

**Failure categorization** is a pure function `categorize(engine, error)`, tested with recorded error shapes:

| Category | SQL Server (tedious) | PostgreSQL |
| --- | --- | --- |
| `Unreachable` | `ESOCKET` / `ENOTFOUND` / `ECONNREFUSED` | `ENOTFOUND` / `ECONNREFUSED` / `EHOSTUNREACH` |
| `LoginFailed` | `ELOGIN` with number 18456 | SQLSTATE `28P01` / `28000` |
| `DatabaseNotFound` | number 4060, raised by the adapter after its probe (see below) | SQLSTATE `3D000` |
| `Timeout` | `ETIMEOUT` | our abort, or a connect timeout |
| `Encryption` | TLS / certificate errors (`DEPTH_ZERO_SELF_SIGNED_CERT`, `SELF_SIGNED_CERT_IN_CHAIN`, `UNABLE_TO_VERIFY_LEAF_SIGNATURE`, `CERT_HAS_EXPIRED`, `ERR_TLS_*`, tedious `EENCRYPT`) | the same TLS errors, and `The server does not support SSL connections` |

Anything else is `Other`.

**Sanitizing:** the message is the driver's message, cut to 400 characters. Every occurrence of the supplied password, and of the domain user for `Integrated`, is replaced with `***` before it leaves the module. For known categories a fixed text replaces the driver message, for example "Login failed for user 'x'." becomes "The server refused the login." with the login name, which is not secret. The `Other` category keeps the sanitized driver message, since it is what helps a user diagnose.

**Logging:** the tester logs only the connection id or `unsaved`, the engine, the category and the duration. Never the target error object, which can carry config. The test routes set `logLevel` so request bodies are never logged, which is the Fastify default already. A route test asserts that the password does not appear in the captured log output.

*Alternatives considered:*
- `msnodesqlv8` for real Windows integrated authentication: Windows-only, and the backend runs on Linux.
- Kerberos via keytab: deferred by the user.
- One generic ODBC driver: native dependencies, and no PostgreSQL parity in the container.

### Backend: endpoints

All endpoints are behind the existing session guard.

- **`POST /api/connections/test`**
  - Body: the unsaved fields (`clientCode`, `connectionName`, `databaseEngine`, `serverName`, `port`, `databaseName`, `authenticationMethod`, `loginName`, `credentialRef`, `requiresEncryption`, `allowUntrustedCertificate`), plus `password`, and `domain` and `windowsUserName` for `Integrated`.
  - Runs `cfg.ValidateConnection`, then the tester, and answers `200` with `{ outcome, testedTs }`. Rule errors answer `400` through the existing mapping.
  - Stores nothing in the database. It records a *pending result* (see the next section).
- **`POST /api/connections/:connectionId/test`**
  - Body: only the credential fields.
  - Loads the connection (`404` when missing), tests it, calls `cfg.RecordConnectionTest`, and answers `200` with `{ outcome, testedTs, connection }`: the outcome and the updated record.
- **Changes to the existing connection endpoints**
  - `GET /api/connections` and `GET /api/connections/:connectionId` return the new fields and `lastTest: { testedTs, status, failureCategory, message } | null`.
  - `POST` and `PUT` accept the new fields.

A `port` that is not a whole number is refused by the backend with `400` and code `51029`, in the procedure's wording, since it cannot be passed as an `INT`; a whole number out of range still reaches the procedure. A missing credential, or one given for the wrong method, answers `400` with a backend validation code in a new non-SQL range. It reuses the `{ error, code }` shape; the codes are `51081` and `51082`, kept in the connection block for consistency. `ConfigurationStore` gains `validateConnection` and `recordConnectionTest`.

### Save after a wizard test: a pending result held server-side

The spec says a connection saved right after testing the same values keeps that test result. The password is not kept, so the save cannot re-test, and the client must not be trusted to report an outcome.

The backend keeps an in-memory map keyed by session token hash, holding at most one entry per session:

```
{ fingerprint: SHA-256 of the canonical JSON of the non-secret parameters, outcome, testedTs }
```

- The unsaved test writes it.
- The entry's time comes from the pending store's own clock, the same one its 15-minute age is measured on.
- `POST /api/connections` reads and deletes it. When the fingerprint of the saved values matches and the entry is less than 15 minutes old, the backend calls `cfg.RecordConnectionTest` with the original outcome and time right after the insert.
- Nothing secret is in the entry. A backend restart loses the entry, and the connection is then saved as untested, which is acceptable and honest.

*Alternatives considered:*
- An HMAC-signed token round-tripped through the form: needs a new signing secret in `.env`.
- Re-testing on save, which needs the password again.
- Trusting a hidden field: forgeable.

### Frontend: the wizard

**Routes**

- `/connections/new` is replaced by `/connections/new` with a `step` (1–4) carried in the form. It is one page that renders the current step.
- Non-secret values from earlier steps travel as hidden inputs. The password fields are rendered only on step 4, as `type="password"` and `autocomplete="off"`, and never have a `value`.

**Buttons:** each step has *Back* and *Next*. Step 4 has *Test connection* and *Save connection*.

**Next:** client-side `required` attributes plus a light server check (`src/lib/connection-wizard.ts`): engine chosen, server not blank, port numeric. The SQL rules run on *Test* (via `ValidateConnection`) and on *Save*.

**Errors:** when the backend answers a rule error, the page maps the error code to the step that owns the field and re-renders that step with the message:

| Codes | Step |
| --- | --- |
| `51021`, `51026` | 1 |
| `51024`, `51029` | 2 |
| `51022`, `51023`, `51028`, `51080` | 3 |
| `51027` | 1 |

**Choices by engine:** step 3 shows only the methods allowed for the chosen engine, from `options.ts`. The fields shown depend on the method:

| Method | Fields |
| --- | --- |
| `Secret` | login name and credential reference |
| `Integrated` | nothing stored; step 4 asks for domain, user and password |
| `ManagedIdentity` | nothing; step 4 says it cannot be tested |

**Review step:** shows a summary of every value. After a test, it shows the outcome as a success or failure panel with the category label and message, and keeps *Save* available. When *Save* follows a failed test or no test, a sentence above the button says the connection will be saved untested or with the failed result.

**Detail page** (`/connections/[id]`):

- Adds a "Latest test" section: untested, succeeded with time and version, or failed with time, category and message.
- Adds a "Test connection" form with the credential fields that fit the method, which posts to the same page. On POST the page calls `/api/connections/:id/test` and re-renders with the result.

**Edit page:** keeps the single-form layout with the new fields. It notes that changing how the connection is reached clears the latest test result.

**List page:** adds Engine and Latest test columns.

**Helpers and tests:** the parsing of the wizard and test forms, the code-to-step mapping and the option lists are pure functions in `src/lib` with unit tests, following `crud-forms.ts`. `withoutCredentialRef` keeps its behavior, and a new `withoutTestCredential` drops the password fields from every re-rendered value set.

*Alternatives considered:*
- Separate URLs per step with values in the session: adds server state for no gain.
- A client-side island: the project deliberately has no client framework.

### Local targets for verification

- **SQL Server:** the development SQL Server (`sqlserver`) is the SQL Server target, with `sa` and the `.env` password, encryption on and `AllowUntrustedCertificate` set, since its certificate is self-signed.
- **PostgreSQL:** a `postgres-test` service in the `test` profile, from the official `postgres:17` image, with no published port and a password from `.env` (`POSTGRES_TEST_PASSWORD`, documented in `.env.example`, with a dev-only default). The backend reaches it on the Compose network. `tests/Test-WebApplication.ps1` starts it in its throwaway stack.
- **NTLM:** cannot be verified locally without a domain. Unit tests assert the tedious configuration built for `Integrated`, and the docs say it was exercised only against configuration.

## Risks / Trade-offs

- **[Risk] The test endpoints let any signed-in user make the backend open TCP connections to arbitrary hosts and ports, a form of SSRF.** → Only signed-in users, who already have full rights in this app, can call them. Each test runs one connection with a hard time limit, and outcomes are reduced to categories. Restricting hosts and ports and rate-limiting are recorded as follow-ups before any deployment outside a trusted network.
- **[Risk] A driver error message echoes secret material.** → Every supplied secret is replaced before the message is stored or returned, fixed texts are used for known categories, and tests assert the password never appears in the response, the stored row or the log.
- **[Risk] The password passes through the Astro server and the backend in clear over HTTP on the Compose network and loopback.** → This matches the current development-only posture, since login passwords travel the same way. TLS termination is already a deferred production concern.
- **[Risk] Placeholder login names on existing `Secret` rows could be mistaken for real ones.** → The post-deployment script fills them from the connection name and prints the count, and the docs tell users to review them. In development there are few or no such rows.
- **[Trade-off] The pending wizard result lives in backend memory.** → It is lost on restart and not shared across instances. The worst case is that a connection is saved as untested, which the page states.
- **[Trade-off] `ValidateConnection` uses an insert that is always rolled back.** → It takes locks briefly and consumes an identity value. Both are acceptable at this scale, and it keeps one source of truth for the rules.
- **[Risk] Client servers may be unreachable from the Docker network** because of corporate DNS or a VPN on the host. → The `Unreachable` category plus the docs explain that tests run from the backend container, not from the user's browser.

## Migration Plan

1. Deploy the database change: the schema adds the new columns with their defaults, the new checks and the new and changed procedures; the post-deployment script fills `LoginName` for existing `Secret` rows; then the new checks are verified against existing data. The incremental deploy keeps data.
2. Deploy the backend with the new endpoints and the `pg` dependency. The `node_modules` volume reinstalls because `package-lock.json` changes.
3. Deploy the frontend wizard.

Rollback: revert the application and redeploy the previous database project. Dropping the new columns would be refused by the data-loss guard, so a rollback keeps the columns, and the old procedures simply ignore them. The `CHECK` tied to `LoginName` must then be dropped by hand for the old `AddConnection` to keep inserting `Secret` rows. This is documented as the rollback note.

## Open Questions

- ~~Should `LastTestMessage` on success keep the full `@@VERSION` text or only the product version number?~~ Resolved: the first line of `@@VERSION` (product name and version) for SQL Server, `PostgreSQL <server_version>` for PostgreSQL.
