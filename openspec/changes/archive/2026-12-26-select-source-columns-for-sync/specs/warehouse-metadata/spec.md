# Spec Delta

## MODIFIED Requirements

### Requirement: Columns are described
The system SHALL hold, for each table, its columns with name, data type, nullability, position, key membership and synchronization selection. `IsKey` SHALL continue to represent source-table key membership, while `IsSynchronized` SHALL independently indicate whether a column is selected for synchronization.

#### Scenario: Columns of a table
- **WHEN** a table is described with its columns
- **THEN** each column is stored with name, data type, nullability and position
- **AND** its key membership and synchronization selection are stored independently

#### Scenario: Duplicate column
- **WHEN** a table is described with two columns of the same name
- **THEN** the description is rejected and the error names the column and the table

### Requirement: Synchronization preserves metadata identities and manual attributes
Synchronization SHALL match tables by Source, schema and name and columns by table and name. Existing row identifiers, table landing scopes and column `IsKey` values SHALL be retained. New columns SHALL initialize `IsKey` from discovered primary-key membership and `IsSynchronized` to true for primary-key columns and false for other columns. Synchronization SHALL process every discovered column and apply the submitted `IsSynchronized` choices without changing `IsKey`. Matching columns SHALL refresh data type, nullability and ordinal position only when these values differ.

#### Scenario: Update an existing definition
- **WHEN** a selected table's existing column has changed type, nullability, ordinal position or submitted synchronization choice
- **THEN** the changed source definition and `IsSynchronized` choice are saved without replacing its identifiers, table scope or `IsKey` value

#### Scenario: First discovery of a key column
- **WHEN** columns are first imported for a table
- **THEN** new columns record primary-key membership in `IsKey`
- **AND** `IsSynchronized` is true for primary-key columns and false for other columns by default

#### Scenario: Identical repeated synchronization
- **WHEN** the same discovered definitions and synchronization choices are synchronized again
- **THEN** no duplicates or unnecessary updates are produced and the result reports no changes
