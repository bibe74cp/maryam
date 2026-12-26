# Tasks

## 1. Persist synchronization flags in metadata

- [x] 1.1 Add the non-null `IsSynchronized` BIT to source-column metadata and temporal history, backfill existing rows from `IsKey`, and update `meta.SyncSourceTables` to receive and save every discovered column with its independent synchronization flag. Preserve existing `IsKey` values, default new flags from source primary-key membership, and audit flag changes. Add tSQLt coverage for defaults, flag updates, retained `IsKey`, and history; verify with `./tests/Invoke-DbTests.ps1`.

## 2. Carry saved and submitted choices through the backend

- [x] 2.1 Extend compatible-Source metadata to return registered columns and their saved flags, and update synchronization validation to resolve checked column identities against fresh discovery while passing all fresh column definitions and derived flags to the metadata procedure. Add focused route and store tests for persisted flags, defaults, forged selections, and key enforcement; verify with `npm test` and `npm run typecheck` from `web/backend`.

## 3. Edit synchronization choices in the browser

- [x] 3.1 Render per-column `IsSynchronized` checkboxes from saved flags or key-based defaults; keep primary-key columns checked and read-only, and let non-key checkbox changes persist only through Save / Sync. Add frontend tests for first-time defaults, saved values, Source changes, and form submission; verify with `npm test` and `npm run check` from `web/frontend`.

## 4. Verify the full synchronization flow

- [x] 4.1 Extend SQL Server and PostgreSQL application integration coverage to prove every discovered column is stored, key columns default synchronized, optional flags can be changed and retained on later browse, and `IsKey` remains independent. Verify with `./tests/Test-WebApplication.ps1`.
