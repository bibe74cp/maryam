# Tasks

## 1. Atomic metadata synchronization

- [x] 1.1 Add `core/maryam-db/meta/Procedures/SyncSourceTables.sql` with validated JSON input, connection/Source revalidation and locking, atomic optional Source creation, non-destructive upserts and logical change counts; verify initial import, existing Source import and rejected cross-client/connection/type targets with a focused tSQLt test class under `tests/maryam-db`.
- [x] 1.2 Implement changed-only column refresh and collision-safe ordinal moves while retaining identifiers, absent metadata, landing scopes and existing key flags; verify repeated no-op sync, ordinal swaps, dropped-column conflicts, nullable-manual-key conflicts, overlength/collation conflicts, rollback and history behavior in the same tSQLt class.
- [x] 1.3 Document the procedure contract, non-deletion semantics and manual-conflict outcomes in `docs/warehouse-metadata.md`; verify the documented payload against the procedure tests and run `.\tests\Invoke-DbTests.ps1 -Target maryam-db` on the repository's dedicated disposable test instance.

## 2. External database discovery

- [x] 2.1 Add typed discovery contracts and injectable SQL Server/PostgreSQL adapters under `web/backend/src`, reusing installed drivers and existing connection configuration/credential helpers; verify adapter tests cover schema-qualified identity, primary keys, dropped-column ordinal gaps, type length/precision/scale, database defaults and exclusion of views/system tables.
- [x] 2.2 Add bounded discovery orchestration and sanitized explicit failures, extracting only narrowly needed shared connection helpers; verify missing credentials, ManagedIdentity without network access, permission/query failure, timeout cancellation and resource closure with focused service/adapter tests, and rerun affected existing connection-test tests.
- [x] 2.3 Add opt-in real-engine discovery coverage following `connection-test/integration.test.ts`, using uniquely named disposable fixture databases/schemas on isolated targets; verify both engines expose expected metadata, native types and visibility behavior, and document the opt-in commands and required permissions in `docs/web-application.md`.

## 3. Metadata API and orchestration

- [x] 3.1 Add a typed metadata store for compatible Source/table listing and a parameterized call to SyncSourceTables, wiring it into app/server construction using the existing database pool; verify store-boundary tests cover scoping, expected connection fields, payload binding and actual change-count mapping, then run backend `npm run typecheck`.
- [x] 3.2 Register the source-list, discovery and sync endpoints from the design behind the existing session guard; verify route tests cover 401/404, malformed and empty/duplicate selections, source-name collisions, invalid scope, incompatible Source and unsupported authentication without unintended external calls or writes.
- [x] 3.3 Implement sync-time fresh discovery, expected fingerprint/effective-database checks and procedure submission of backend-read columns only; verify route tests reject missing selected tables and stale targets, ignore/reject forged browser column definitions, propagate atomic conflicts and return exact added/updated counts without touching the latest test result.
- [x] 3.4 Verify request credentials cannot reach responses, rendered error payloads or logs using explicit sentinel credentials in failure-path tests; document all three endpoint payloads, result shapes and errors in `docs/web-application.md`, and run the focused backend discovery/store/route tests with existing `tsx --test` tooling.

## 4. Connection browser interface

- [x] 4.1 Add frontend discovery/source/sync types, backend-client methods and connection browser route helpers, including suitable bounded request timeouts; verify focused client/helper tests cover session forwarding, request shapes, result/error parsing and no credential retention.
- [x] 4.2 Add the detail-page Browse tables action and connection-scoped browser page, with separate browse/sync intents, source choice/creation, resolved database, visible-table caveat, schema groups, expandable columns and labeled per-table checkboxes; verify rendering/behavior tests cover same table names in different schemas, existing checked matches and selection reset on Source changes.
- [x] 4.3 Add new-table scope selection defaulting to COMMON, retained scopes for existing tables, disabled empty-selection save, fresh credential entry and success/no-change/error presentation; verify page/helper tests cover both scopes, unsupported authentication, empty catalogs, retry behavior with blank password fields and preserved existing connection-test actions.
- [x] 4.4 Update `docs/web-application.md`, `docs/warehouse-metadata.md` and the relevant README feature summary to explain the flow and its explicit additive-only semantics; verify instructions match the delivered UI, run focused frontend tests plus `npm run check` and `npm run build`.

## 5. End-to-end integration checks

- [x] 5.1 Extend the existing isolated web verification harness with a filterable schema-discovery scenario for SQL Server and PostgreSQL; verify browser/detail navigation, discovered columns, selecting multiple tables, creating/choosing a Source, import, identical repeat, changed-column refresh, both landing scopes, preservation of unchecked/absent metadata and unchanged latest-test results against actual persisted records.
- [x] 5.2 Run the new filtered web scenario using `.\tests\Test-WebApplication.ps1 -Only 'schema discovery'` on its throwaway stack; verify credential/permission failures and rollback leave no partial Source/table/column records, and record any environment blockers without modifying a shared development database.
