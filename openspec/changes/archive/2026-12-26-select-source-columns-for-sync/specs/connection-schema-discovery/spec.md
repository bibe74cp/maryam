# Spec Delta

## MODIFIED Requirements

### Requirement: Tables can be selected independently
The browser SHALL provide a labeled checkbox per schema-qualified table and SHALL allow selecting one or more tables across schemas. It SHALL show a synchronization checkbox for every discovered column. For a new table, `IsSynchronized` SHALL initially be true for every source primary-key column and false for every other column; primary-key columns SHALL remain checked and non-editable. For a registered table, the browser SHALL show the saved `IsSynchronized` values. Only Save / Sync SHALL persist changed values, and it SHALL synchronize all freshly discovered columns of each selected table. Changing a Source SHALL NOT persist table or column choices.

#### Scenario: Same table name in different schemas
- **WHEN** the browser lists sales.Orders and archive.Orders and the user checks only sales.Orders
- **THEN** only sales.Orders is included in the requested synchronization

#### Scenario: Existing and new tables
- **WHEN** a Source is chosen after discovery
- **THEN** its already registered visible tables are marked and initially checked, while other visible tables are unchecked
- **AND** switching Source rebuilds those initial table selections without storing changes

#### Scenario: First selection of a new table
- **WHEN** a user selects a table that is not yet registered in the chosen Source
- **THEN** every discovered column is shown with its synchronization choice initially true for primary-key columns and false for other columns
- **AND** primary-key columns are checked and cannot be unchecked
- **AND** a user may check or uncheck each non-key column independently

#### Scenario: Existing column synchronization choices
- **WHEN** a user selects a Source that already contains a discovered table
- **THEN** the browser shows the stored synchronization choice for each registered column
- **AND** newly discovered columns default to true if they are primary-key columns and false otherwise
- **AND** primary-key columns remain checked and non-editable

#### Scenario: Synchronize all columns with chosen flags
- **WHEN** the user saves a selected table after changing one or more non-key column choices
- **THEN** synchronization stores every freshly discovered column
- **AND** each column's `IsSynchronized` value reflects its checked state
- **AND** each column's `IsKey` value continues to describe source primary-key membership independently

#### Scenario: No table selected
- **WHEN** all tables are unchecked
- **THEN** Save / Sync is unavailable and a direct synchronization request with no selected tables is rejected without creating a Source
