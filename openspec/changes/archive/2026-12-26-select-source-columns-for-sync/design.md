# Design

## Context

See proposal.md for motivation and the spec deltas for user-visible and metadata behavior. The source-column table currently stores `IsKey` and its history; synchronization receives fresh column definitions and preserves existing `IsKey` values. The browser's compatible-Source response currently returns registered tables without their column attributes.

## Goals / Non-Goals

**Goals:**
- Persist `IsSynchronized` separately from source key membership and expose stored choices for registered columns.
- Keep sending every freshly discovered column through the existing atomic, additive synchronization path.
- Keep primary-key columns checked and read-only; allow users to edit synchronization choices for non-key columns.
- Preserve existing identifiers, table scopes, `IsKey` values, and audit behavior.

**Non-Goals:**
- Use `IsSynchronized` to omit columns from metadata discovery or storage.
- Change source key identification or existing `IsKey` behavior.
- Add a separate persistent preference store or a new synchronization endpoint.

## Decisions

- **Store `IsSynchronized` on source-column metadata.** Add a non-null `BIT` column to `meta.SourceColumn`, covered by its existing system-versioned history. Initialize existing rows from `IsKey` so already-known key columns remain selected and other columns begin unselected. When a newly discovered column is inserted, initialize the flag from fresh primary-key membership. Alternatives considered: keep the value only in browser state (would lose it across requests) or reuse `IsKey` (would conflate source key metadata with user synchronization preference).
- **Return persisted choices with each compatible Source.** Extend the existing source listing data to include registered columns and their `IsSynchronized` values. The browser uses those values for existing columns; columns that are newly discovered for the selected Source use the key-based initial default. This preserves a user's saved non-key choices rather than resetting them on every browse.
- **Send checked column identities, but synchronize all fresh definitions.** The form submits the identities of checked columns, not source definitions. The server resolves the identities against fresh discovery, rejects unknown or duplicate selections, and passes every freshly discovered column to metadata synchronization with an `IsSynchronized` value derived from the submitted selection. Enforce primary-key columns as checked regardless of manipulated form data. This keeps metadata definitions server-authoritative while allowing the user-controlled flag to change.
- **Keep `IsKey` independent and unchanged for matching columns.** Continue initializing new `IsKey` values from source primary-key discovery and retaining existing `IsKey` values, while updating `IsSynchronized` from the user's choice. Alternatives considered: make a checked column a key or overwrite `IsKey` from UI state, both of which alter the existing key contract.

## Risks / Trade-offs

- [Database and application versions can disagree about the new column] → Deploy the schema and application changes together and verify database project deployment plus full synchronization tests.
- [Persisted choices could be reset if registered-column state is incomplete] → Return saved flags for existing Source columns and default only columns not yet registered.
- [A forged request could attempt to uncheck a primary-key column or select an undiscovered one] → Validate checked identities against fresh discovery and enforce primary-key checked state on the server.
- [Temporal history schema changes can affect database deployment] → Exercise the database project deployment and verify `IsSynchronized` changes are represented in column history.

## Migration Plan

Add `IsSynchronized` to the source-column table and its temporal history. Backfill existing rows from `IsKey`, deploy the backend and frontend changes with the database schema, and verify existing Sources retain their key columns as synchronized. Rollback requires restoring the prior application and database project; no separate user preference store needs cleanup.
