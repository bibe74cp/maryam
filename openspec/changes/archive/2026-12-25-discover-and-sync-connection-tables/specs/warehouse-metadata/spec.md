# Spec Delta

## ADDED Requirements

### Requirement: Discovered metadata is synchronized atomically
The system SHALL expose selected-table synchronization through a metadata procedure. Source creation when requested and all selected table and column changes SHALL commit in one transaction or roll back together. The procedure SHALL enforce the existing client, connection, source-type, name, column and landing-scope rules.

#### Scenario: Initial import
- **WHEN** valid discovered tables are synchronized into a new Source
- **THEN** the Source, tables and columns are created together with their original schema and table names and selected landing scopes

#### Scenario: Invalid column in a batch
- **WHEN** any selected table contains a column that violates a metadata constraint
- **THEN** the entire operation is rolled back, including a new Source, and the error identifies the affected table or column without secrets

#### Scenario: Connection or Source changed during discovery
- **WHEN** the connection parameters or the Source's connection, client or type no longer match the validated target before metadata is committed
- **THEN** the operation is rejected without partial changes

### Requirement: Synchronization preserves metadata identities and manual attributes
Synchronization SHALL match tables by Source, schema and name and columns by table and name. Existing row identifiers, table landing scopes and column key flags SHALL be retained. New columns SHALL initialize key flags from discovered primary-key membership. Matching columns SHALL refresh data type, nullability and ordinal position only when these values differ.

#### Scenario: Update an existing definition
- **WHEN** a selected table's existing column has changed type or nullability
- **THEN** those attributes are updated without replacing its identifiers, table scope or manual key flag

#### Scenario: First discovery of a key column
- **WHEN** a new table or column is imported with a non-nullable primary-key column
- **THEN** the new column records primary-key membership as its initial key flag

#### Scenario: Identical repeated synchronization
- **WHEN** the same selected definitions are synchronized again
- **THEN** no duplicates or unnecessary updates are produced and the result reports no changes

### Requirement: Synchronization does not remove metadata
Synchronization SHALL NOT delete or disable unchecked tables, tables absent from discovery, or columns absent from a refreshed table. A renamed table or column SHALL be treated as a new name, not as permission to remove the old one. Unselected Sources and clients SHALL remain unchanged.

#### Scenario: Uncheck a registered table
- **WHEN** an existing table is unchecked while another table is synchronized
- **THEN** the unchecked table and its columns remain unchanged

#### Scenario: Column removed or renamed upstream
- **WHEN** a selected table no longer exposes a previously recorded column
- **THEN** the old column remains recorded and any valid newly named column is added without deleting the old definition

### Requirement: Incompatible non-destructive refreshes fail explicitly
If retaining metadata or manual attributes would make discovered definitions violate an existing uniqueness, key or representational constraint, synchronization SHALL fail atomically with an actionable error. It SHALL NOT silently delete retained columns, change manual key flags, truncate names or coerce conflicting definitions.

#### Scenario: Retained ordinal conflicts with a new column
- **WHEN** an absent retained column occupies the ordinal position needed by a discovered new column
- **THEN** synchronization is refused and identifies the conflict for manual resolution without changing metadata

#### Scenario: Column order changes without retained conflicts
- **WHEN** two existing columns exchange ordinal positions in the source
- **THEN** synchronization records both new positions atomically while retaining their row identifiers

#### Scenario: Nullable column conflicts with a manual key
- **WHEN** an existing manually marked key column is discovered as nullable
- **THEN** synchronization is refused rather than silently clearing the key flag or ignoring the changed nullability

#### Scenario: Source identifiers cannot be represented
- **WHEN** discovered names are too long or distinct source identifiers collide under Maryam's metadata collation
- **THEN** synchronization rejects the batch with an explicit representational error and stores no truncated or conflated records

### Requirement: Synchronization retains metadata audit behavior
Synchronization SHALL retain system-versioned history and existing database-user attribution for changed metadata. Unchanged rows SHALL NOT receive history entries merely because they were synchronized.

#### Scenario: Changed column is audited
- **WHEN** synchronization changes a column's data type
- **THEN** its prior definition, change time and database-user attribution remain available through existing history facilities

#### Scenario: No-change refresh
- **WHEN** synchronization finds no changed attributes
- **THEN** metadata rows and their temporal history remain unchanged
