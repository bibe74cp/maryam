# Tasks

## 1. Database: connection engine, reachability fields and test result

- [x] 1.1 Add the new columns, defaults and checks to `cfg.Connection` (`DatabaseEngine`, `Port`, `LoginName`, `RequiresEncryption`, `AllowUntrustedCertificate` and the four `LastTest*` columns, plus the engine/method, port, login-name and last-test consistency checks) in the `sqlpackage`-stable form, with explicit `IS NOT NULL` where a nullable column is compared. Fill `LoginName` for existing `Secret` rows in `Script.PostDeployment.sql` (a pre-deployment script cannot add the column: `sqlpackage` plans before it runs). Verify:
  - `docker-compose run --rm deploy` succeeds twice in a row on a database that already holds `Secret`, `Integrated` and `ManagedIdentity` connections.
  - A second deploy reports no constraint recreated.
  - tSQLt tests in `tests/maryam-db/030_Connection.test.sql` cover the defaults on existing rows and each new check.
- [x] 1.2 Extend `cfg.AddConnection` and `cfg.UpdateConnection` with `@DatabaseEngine`, `@Port`, `@LoginName`, `@RequiresEncryption` and `@AllowUntrustedCertificate` (optional where a default exists), with errors `51027` (engine), `51028` (method not allowed for the engine), `51029` (port) and `51080` (login name). Make `UpdateConnection` clear the `LastTest*` columns when any reachability value changes but not on a rename alone, and make `cfg.UpdateServer` clear them on the connections it moves. Verify with tSQLt tests for:
  - each error and its message naming the value
  - `Integrated` on PostgreSQL rejected
  - a rename keeping the result
  - a server, port, database, method, login or encryption change clearing it
  - a server rename clearing the moved connections
  - existing add and update tests still passing
- [x] 1.3 Add `cfg.ValidateConnection` (same checks as `AddConnection`, nothing written, via an always-rolled-back insert) and `cfg.RecordConnectionTest` (sets the `LastTest*` columns with an optional `@TestedTs` or `SYSUTCDATETIME()`, `51904` for a missing connection, `51083` for an invalid result). Verify with tSQLt tests that:
  - validation raises the same error numbers as add for every rule and leaves the table and the open transaction count unchanged
  - recording success and failure sets the right columns
  - a failure without a category is rejected
  - recording for a missing id raises `51904`
- [x] 1.4 Update `docs/clients-and-environments.md`: the new columns and engine values, the per-engine methods, the login name rule, the test-result columns and when they are cleared, the new procedures, error numbers `51027`–`51029`, `51080` and `51083`, and the placeholder login names written by the post-deployment script. Verify that each documented example runs against a freshly deployed test database and the numbers match the procedures.

## 2. Backend: connection tester

- [x] 2.1 Add the `pg` package (and `@types/pg`) to `web/backend/package.json` and the lockfile. Verify that `docker-compose run --rm --no-deps backend npm ci` succeeds and `npm run typecheck` passes.
- [x] 2.2 Implement `web/backend/src/connection-test/`:
  - the `ConnectionTarget`, `TestCredential` and `TestOutcome` types
  - the SQL Server adapter (`mssql`: user and password for `Secret`, `ntlm` for `Integrated`, encrypt and trust options, a single read-only version query, always closed)
  - the PostgreSQL adapter (`pg.Client`, ssl options, `SHOW server_version`, default database `postgres`, always closed)
  - default ports 1433 and 5432
  - 15 s connect and 10 s query timeouts, inside an outer 25 s abort race
  - the `ManagedIdentity` short-circuit

  Verify with unit tests that assert:
  - the driver configuration built for each engine, method and encryption combination, including NTLM
  - the default ports
  - the timeout race returning `Timeout` with a fake adapter that never resolves
  - the connection being closed on success and on failure
- [x] 2.3 Implement `categorize(engine, error)` and `sanitizeMessage(message, secrets)`, which replace every supplied secret, use fixed texts for known categories and cut to 400 characters. Verify with unit tests on recorded error shapes for each category of both engines (unreachable, login failed, database not found, timeout, TLS/certificate, other) and tests showing that a password embedded anywhere in a driver message never survives.

## 3. Backend: API

- [x] 3.1 Extend `ConfigurationStore`, the mssql store and `ConnectionRecord` with the new fields and `lastTest`, plus `validateConnection` and `recordConnectionTest`, and pass the new fields through `POST /api/connections` and `PUT /api/connections/:connectionId`. Verify with route tests using the fake store that the new fields round-trip, `lastTest` is `null` for a new connection, and errors `51027`–`51029` and `51080` map to 400 with the procedure message.
- [x] 3.2 Add `POST /api/connections/test` (validate, then test, answering 200 with the outcome and storing nothing) and `POST /api/connections/:connectionId/test` (404 when missing, test, record, answering with the outcome and the updated record). Add backend validation errors `51081` (credential missing for the method) and `51082` (credential fields not allowed for the method). Verify with route tests using a fake tester for:
  - 401 without a session and no tester call
  - 400 on a rule error with no tester call
  - 400 when a credential is missing
  - success and failure outcomes
  - the record call on saved tests only
  - `ManagedIdentity` returning `UnsupportedAuthentication` and being recorded for a saved connection
- [x] 3.3 Implement the per-session pending wizard result: an in-memory map keyed by session token hash holding the fingerprint of the non-secret parameters, the outcome and the time, written by the unsaved test, consumed by `POST /api/connections`, and valid for 15 minutes. Verify with tests that:
  - a matching save records the original outcome and time
  - changed values, an expired entry or another session's entry record nothing
  - the entry is removed after the save
  - the entry contains no password
- [x] 3.4 Add a leak test across the test endpoints that sends a distinctive password, makes the fake tester fail with a message containing it, and asserts the password appears in none of: the response body, the stored record passed to the store, the pending entry or the captured Fastify log output. Verify that `docker-compose run --rm --no-deps backend npm test` and `npm run typecheck` pass.
- [x] 3.5 Document the new fields, the `lastTest` shape, both test endpoints, the credential fields, the outcome categories, the error codes `51081` and `51082`, the time limit, and the fact that tests run from the backend container, in `docs/web-application.md`. Verify each documented route matches a registered route and each example body is accepted by the route tests.

## 4. Local PostgreSQL target

- [x] 4.1 Add a `postgres-test` service (`postgres:17`, profile `test`, no published port, password from `POSTGRES_TEST_PASSWORD` with a development default documented in `.env.example`) to `docker-compose.yml`, and describe it in `docs/running-locally.md`. Verify that `docker-compose config` is valid, `docker-compose --profile test up -d postgres-test` becomes healthy, and `docker-compose up -d` without the profile does not start it.
- [x] 4.2 Add an opt-in integration test in the backend (skipped unless `CONNECTION_TEST_TARGETS=1`) that runs the real tester against the development `sqlserver` (user and password, trusting its self-signed certificate) and `postgres-test` (user and password). It covers success with a version, a wrong password giving `LoginFailed`, a missing database giving `DatabaseNotFound`, an unknown host giving `Unreachable`, and SQL Server with an untrusted certificate giving `Encryption`. Verify it passes when run in the backend container on the Compose network with both targets up.

## 5. Frontend: connection wizard

- [x] 5.1 Extend `web/frontend/src/lib`:
  - `configuration.ts` and `backend-client.ts` gain the new fields, `lastTest`, `testUnsavedConnection` and `testSavedConnection`
  - `options.ts` gains the engine options, methods per engine and default port per engine
  - new `connection-wizard.ts` handles step parsing, hidden-value carry-over, the per-step light checks, the error-code-to-step mapping and `withoutTestCredential`

  Verify with unit tests for each helper, including that no password field ever appears in a carried or re-rendered value set and that PostgreSQL offers only `Secret` and `ManagedIdentity`.
- [x] 5.2 Replace `src/pages/connections/new.astro` with the four-step wizard:
  - Back and Next on every step.
  - Step 4 shows the summary, a credential form that fits the method (password; domain, user and password for `Integrated`; a "cannot be tested yet" note for `ManagedIdentity`), and the *Test connection* and *Save connection* actions.
  - Test outcome panels, and the untested or failed note before saving.
  - Rule errors re-rendered on the step that owns the field.

  Verify with `docker-compose run --rm --no-deps frontend npm run check` and `npm test`, and in the running stack by walking the wizard forward and back, testing against the development SQL Server, saving, and confirming the detail page shows the same result.
- [x] 5.3 Update the connection detail page (a "Latest test" section and a "Test connection" form posting to the same page and showing the result), the edit page (new fields and the note that reachability changes clear the result) and the list page (Engine and Latest test columns). Verify with `npm run check` and `npm test`, and in the running stack by testing a saved connection with a wrong and then a right password, editing its server and seeing it become untested, and confirming that the password field is empty every time a page is shown again.
- [x] 5.4 Document the wizard, the test on the detail page, the "password typed for each test, never stored" rule and the `Integrated` (NTLM) and `ManagedIdentity` behavior in `docs/web-application.md`, and update the README overview. Verify the documented routes exist under `web/frontend/src/pages` and the described flow matches the pages.

## 6. End-to-end verification

- [x] 6.1 Extend `tests/Test-WebApplication.ps1` so its throwaway stack also starts `postgres-test`, and add checks that sign in, then:
  - create a SQL Server connection through the wizard, test it before saving, save it, and see the success on its detail page
  - create a PostgreSQL connection, save it untested, test it from the detail page with a wrong and then a right password
  - check that no response body or container log contains the passwords used

  Verify the script passes with `./tests/Test-WebApplication.ps1 -Only connection` and in a full run.

## Workflow follow-up

- Archive the change after review with `/opsx:archive`, syncing the deltas into `client-registry`, `web-configuration-management` and the new `connection-testing` spec.
- Known issue outside this change: the check "every page carries the logo, the favicon and the theme toggle" of `tests/Test-WebApplication.ps1` expects `/_astro/logo-…` URLs, while the Astro dev server serves `/@fs/…`. It fails in a full run independently of this change and needs its own fix.
- Before any deployment outside a trusted network, plan the follow-ups recorded in the design: limiting which hosts and ports can be tested, rate-limiting tests, and resolving credential references.
