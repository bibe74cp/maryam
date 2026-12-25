# Proposal

## Why

Connections can currently be configured and tested, but registering their tables and columns requires manual metadata procedure calls. Browsing the connected database and explicitly importing selected tables will make that metadata easier to establish and refresh without destructive changes.

## What Changes

- Add a "Browse tables" button to a saved connection's detail page, with SQL Server and PostgreSQL discovery of user tables grouped by schema and expandable column definitions.
- Provide table checkboxes and an explicit "Save / Sync" action. Import all discovered columns of each checked table; column-level selection is out of scope.
- Let the user choose a Source belonging to this connection or enter a name to create one during synchronization.
- Use the existing `meta.Source`, `meta.SourceTable.SchemaName` and `meta.SourceColumn` model, not a new SourceSchema entity.
- Offer COMMON or ENVIRONMENT landing scope for new tables, defaulting to COMMON; preserve existing table scope and manually maintained key flags.
- Add or update selected table metadata transactionally through procedures. Preserve unchecked tables, missing tables and missing columns; do not perform background synchronization or delete metadata.
- Reuse per-request credential entry and established driver settings, time bounds and sanitized errors. Browsing and synchronization must not change the connection's latest test result.

## Capabilities

### New Capabilities

- `connection-schema-discovery`: Authenticated discovery of a saved connection's tables and columns, source selection/creation, and explicit synchronization of checked tables.

### Modified Capabilities

- `warehouse-metadata`: Atomic, non-destructive synchronization of selected discovered tables and columns into the existing per-client metadata, preserving identities, audit history and manually maintained attributes.

## Impact

- Frontend: connection detail action, connection-scoped browser page, backend-client methods and focused UI/helper tests.
- Backend: discovery adapters using existing `mssql` and `pg` dependencies, authenticated discovery/source-list/synchronization endpoints and metadata-store operations.
- Database: a synchronization procedure in the Maryam project's `meta` schema, with tSQLt coverage; existing tables and procedure interfaces remain compatible.
- Documentation: connection browsing and metadata synchronization instructions, including credentials, permissions and non-deletion semantics.
- No source database data or schema changes, new SourceSchema table, additional database engines, scheduled jobs, or general-purpose metadata CRUD screens.
