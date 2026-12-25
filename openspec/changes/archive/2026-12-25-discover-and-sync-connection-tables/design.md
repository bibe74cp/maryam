# Design

## Context

See [proposal.md](proposal.md) for motivation and scope.

- The Astro connection detail page, `web/frontend/src/pages/connections/[connectionId]/index.astro`, already posts credentials through its server-side backend client. It has no metadata browser.
- Fastify registers authenticated configuration and connection-test routes in `web/backend/src/app.ts`. ConfigurationStore has no Source or table-discovery operations.
- `connection-test/sqlserver.ts` and `connection-test/postgres.ts` provide driver configuration and bounded, closed-per-operation connections using existing `mssql` and `pg` dependencies. `connection-fields.ts` and `connection-test/categorize.ts` already provide credential parsing and error sanitization.
- The database has Source -> SourceTable -> SourceColumn; schema is a field on SourceTable, not a separate entity. Sources can share a connection. SourceType is not currently constrained to match the connection engine.
- SourceTable requires LandingScope. SourceColumn has unique names and ordinal positions per table, positive ordinals, and disallows nullable keys. Existing UpdateSourceColumn updates one row at a time; it cannot safely express every ordinal swap or an entire import transaction.
- Metadata uses temporal tables and database-user attribution. Preserve that existing attribution model; application-user auditing is not introduced here.

## Goals / Non-Goals

**Goals:**
- Keep the new flow within existing authenticated SSR, typed client/store and SQL-procedure boundaries.
- Import current server-read definitions, without treating browser-submitted column data as authoritative.
- Preserve existing metadata identities and constraints, and give explicit errors where non-deletion prevents a faithful refresh.

**Non-Goals:**
- A new SourceSchema entity, schema migrations on source systems, general Source CRUD pages, scheduled jobs, or retained external credentials.
- Deleting absent metadata, automatically detecting renames, changing existing landing scopes, or replacing manual warehouse key choices with upstream primary keys.
- Expanding ManagedIdentity or engine support; connection-test behavior and stored latest-test results remain unchanged.

## Decisions

### 1. A connection-scoped browser page

Add a "Browse tables" action to the connection detail page and a sibling `tables.astro` page under the same connection-id directory. Keep discovery and Save / Sync as distinct POST intents, not additions to the existing test POST.

Use schema groups, table checkboxes and accessible expandable column lists. Display the resolved database, visibility caveat, source selector, and per-new-table scope selectors defaulting to COMMON. Existing registered tables are initially checked for the selected Source and show their retained scope. Changing Source reinitializes matching/check state; no write happens until Save / Sync. All columns of a checked table are included.

Use the existing Astro -> backend client -> API path and standard error/unauthorized/not-found presentation. Discovery data can live in the rendered page for interaction; do not introduce a database/session snapshot store. If non-secret form state is carried across a POST, treat it only as presentation state, escape it normally, and never trust it for persistence. Password fields are always empty after submission.

Alternative: putting browsing in the existing detail POST mixes test and synchronization behavior and makes test-result preservation harder to reason about.

### 2. Narrow, typed endpoints

Add routes behind the existing auth guard:

| Route | Request / response |
| --- | --- |
| `GET /api/connections/:connectionId/sources` | Returns compatible Sources and their registered table identities/scopes; scoped by connection and client. |
| `POST /api/connections/:connectionId/schema` | Accepts operation credentials. Returns a non-secret connection fingerprint, effective database name and discovered tables with columns. |
| `POST /api/connections/:connectionId/schema/sync` | Accepts expected connection fingerprint, expected database, existing Source id OR new Source name, selected schema/table pairs with new-table landing scopes, and fresh credentials. Returns Source identity and added/updated table/column counts. |

Discovery output uses explicit fields: `schemaName`, `tableName`, and `columns` containing `columnName`, `dataType`, `isNullable`, `ordinalPosition`, `isPrimaryKey`. Selection identities are tuples, not delimiter-concatenated names. Sync requests do not accept authoritative column definitions or client/connection/type overrides.

Validate malformed/duplicate selections, incompatible source targets, empty selection and invalid scopes before external access. Return standard field/not-found errors and explicit conflict responses for stale state or metadata conflicts. Reject unsupported authentication without network access. Runtime-validate adapter results rather than casting unknown driver values into domain types.

Reuse `connectionFingerprint` to detect connection edits since browsing. Re-read all selected definitions with the supplied credential, require the same effective database, and reject any selected table missing from the fresh result. Use that result for the procedure payload. Revalidate the connection parameters and Source association during the commit transaction to prevent a connection edit during external discovery from applying data to a different target.

Alternative: trusting browser-sent columns permits stale or invented metadata. Caching credentials or full discovery results server-side introduces unnecessary lifecycle and invalidation machinery.

### 3. Read-only engine discovery with shared connection policy

Introduce a small discovery service with injectable SQL Server and PostgreSQL adapters, following connection-testing's test seams. Reuse existing driver-configuration, credential-validation, sanitization and timeout helpers; extract a narrowly shared connection-lifecycle helper only where needed, while leaving version-test outputs unchanged.

- SQL Server: read `sys.tables`, `sys.schemas`, `sys.columns`, `sys.types` and primary-key index metadata; exclude Microsoft-shipped objects. Resolve the effective database with `DB_NAME()`.
- PostgreSQL: read `pg_catalog` relations, namespaces, attributes, types and primary-key constraints; include ordinary and partitioned user tables, exclude system namespaces, views and dropped columns. Use `current_database()` and `format_type` for native type formatting.
- Preserve exact identifier spelling. Render SQL Server length (`nvarchar` byte lengths converted to characters), MAX, decimal precision/scale and temporal scale correctly; keep PostgreSQL native type representation, including arrays and domains where exposed.
- Preserve native positive column ordinals, including gaps left by dropped columns. Do not invent dense positions or conflate a unique index with primary-key membership.
- Query only metadata visible to the supplied account, with no business-row reads or DDL/DML. Never interpolate selected names into query text; use fixed catalog queries or bound parameters. Use a consistent read-only catalog snapshot where multiple statements are required.
- Bound each external phase to the existing 25-second overall timeout (within the 30-second contract), cancel on timeout and close resources on success, error or cancellation. Use the existing longer backend-client request timeout for discovery; allow a bounded additional metadata-commit interval for sync.
- Use categorized, sanitized connection failures and explicit permission/metadata-query failures. Log operation, connection id, outcome and duration only, never raw credential-bearing exceptions or bodies. Do not call RecordConnectionTest.

Alternative: a generic ORM/introspection dependency duplicates installed driver capabilities and can normalize away required engine details.

### 4. A single atomic metadata synchronization procedure

Add `meta.SyncSourceTables` in the SQL database project. Accept the saved ConnectionId and expected connection parameters, existing SourceId or new SourceName, and a typed/validated JSON batch containing selected tables, scopes and server-discovered columns. The backend binds values with `mssql`; it never emits dynamic SQL for source identifiers.

Inside one XACT_ABORT/TRY-CATCH transaction:

1. Validate payload shape and original string lengths before conversion to bounded SQL types; reject unsupported names/types or duplicates under Maryam's collation.
2. Lock and revalidate the saved connection and expected fields, derive client and engine from it, and verify an existing Source's client/connection/type or create one through AddSource.
3. Use suitable transaction/range locks for the affected Source and metadata identities so concurrent imports cannot create duplicates or overwrite a mismatched target.
4. Validate final table/column definitions before changing rows, retaining absent columns and existing IsKey/LandingScope values. Report conflicts, rather than deleting records, truncating values or silently changing keys.
5. Add missing tables and columns through existing AddSourceTable/AddSourceColumn where practical. Update only differing discovery-owned attributes. The new procedure is the controlled boundary for coordinated ordinal changes not expressible through single-column updates.
6. For moved columns, reserve a collision-free positive temporary ordinal range above both existing and final positions, move only affected columns there, and then apply final positions inside the same transaction. Check integer capacity first and fail explicitly if no range is representable. Never disable constraints or temporal history; never delete/reinsert existing rows.
7. Return Source id and counts of actual inserts/changed definitions, excluding temporary moves from reported counts. Commit together; roll back and rethrow mapped errors on any failure.

No update is issued for unchanged definitions. Existing temporal behavior and ModifiedBy triggers remain authoritative; temporary moves can create additional within-transaction history versions, so report changes by final logical definitions rather than raw affected-row counts.

Alternative: one API call per table/column permits partial imports. Naive sequential updates can violate unique ordinal constraints during swaps, while replacing rows loses identities/history.

### 5. Preserve rather than pretend to mirror

The user chose additive/updating synchronization, not deletion. Unchecked or absent tables and absent columns remain stored, and renames appear as new names. Consequently a dropped column whose old ordinal conflicts with a new column, or a now-nullable manually marked key, can block a refresh. Return the table/column and reason and require deliberate existing metadata maintenance before retrying.

This is intentional, not an instruction to add a removal UI or silently reorder retained columns. Preserve other Sources and clients. A source schema whose case-sensitive names collide under Maryam's collation is rejected rather than conflated.

## Risks / Trade-offs

- **Metadata visibility is account-dependent** -> Label results as visible tables; propagate query permission failures; never infer deletions from absence.
- **External schema changes after re-read** -> Save the fresh read-only snapshot, not an eternal consistency guarantee; the next explicit sync refreshes it. Missing selected tables fail before writes.
- **Two credential prompts** -> Explain that discovery and Save / Sync are separate operations; do not trade away credential non-retention for convenience.
- **Large catalogs** -> Use set-based reads, expandable table sections and the existing hard timeout. Never silently truncate; if transport limits are exceeded, return an explicit failure instead of a partial-success result. Pagination is not added speculatively.
- **Native types exceed metadata capacity or collide under collation** -> Validate before SQL conversion and reject the whole batch with an actionable error.
- **Concurrent connection/Source edits** -> Compare the browser fingerprint before external access and lock/recheck expected parameters and Source association during commit.

## Migration Plan

1. Publish the additive database procedure before deploying backend routes that call it. Keep current table definitions and existing procedure signatures unchanged.
2. Deploy backend endpoints/store and then the browser page/detail action. Existing create/edit/test/delete flows remain available.
3. Validate targeted tSQLt and adapter/route/client tests, backend typecheck, frontend check/build, and an isolated SQL Server/PostgreSQL browse/import/repeat/refresh flow.
4. Roll back by removing the new UI/routes; the unused procedure can remain until a later database publish. Already imported metadata remains valid and is not deleted automatically.
