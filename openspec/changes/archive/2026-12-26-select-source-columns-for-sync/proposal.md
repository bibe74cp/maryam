# Proposal

## Why

The metadata currently records whether a source column is a key, but not whether that column is selected for synchronization. A separate `IsSynchronized` flag lets users select useful non-key columns without changing key metadata or omitting discovered columns.

## What Changes

- Add a `BIT` `IsSynchronized` attribute to source-column metadata, independent of `IsKey`.
- Synchronize every discovered column. On first registration, default `IsSynchronized` to `True` for source primary-key columns and `False` for other columns.
- Show each column's saved `IsSynchronized` value in the browser; checking or unchecking a non-key column changes the value saved on synchronization. Primary-key columns remain checked and non-editable.
- Preserve existing `IsKey` semantics and keep omitted upstream columns in metadata.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `connection-schema-discovery`: Let users set per-column synchronization metadata while still synchronizing every discovered column.
- `warehouse-metadata`: Add and persist `IsSynchronized` independently of the existing `IsKey` attribute.

## Impact

Updates source-column database metadata and its synchronization procedure, the compatible-Source response, the schema browser and its synchronization request flow, and their tests. Synchronization continues to use fresh source definitions and retains the existing atomic and additive behavior. No new dependencies are expected.
