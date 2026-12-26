# warehouse-metadata Specification

## Purpose

Defines the metadata, held only in tables of the Maryam database, that describes the sources, tables and columns used by each client data warehouse and where each source table lands, so that warehouse structure is declared as data rather than built by hand.

## Requirements

### Requirement: Sources are described
The system SHALL hold, for each client, a description of every source its warehouse reads from, with a name unique within the client, the type of the source (SQL Server, PostgreSQL, MongoDB, Azure or Salesforce) and the connection used to read it.

#### Scenario: Register a source
- **WHEN** a source with a name unused for the client, a supported type and a recorded connection is described
- **THEN** it is stored and can be referenced by name

#### Scenario: Unsupported source type
- **WHEN** a source is described with a type outside the supported list
- **THEN** the description is rejected and the error names the type

#### Scenario: Duplicate source name
- **WHEN** a source reuses a name already used for the same client
- **THEN** the description is rejected and the error names the source

### Requirement: Source tables are described
The system SHALL hold, for each source, the tables (or equivalent collections) that the warehouse uses, identified by schema and name within their source.

#### Scenario: Table of a source
- **WHEN** a table is described under a source
- **THEN** it is stored linked to that source

#### Scenario: Table without a source
- **WHEN** a table is described under a source that is not defined
- **THEN** the description is rejected and the error names the missing source

### Requirement: Columns are described
The system SHALL hold, for each table, its columns with name, data type, nullability, position, key membership and synchronization selection. `IsKey` SHALL continue to represent source-table key membership, while `IsSynchronized` SHALL independently indicate whether a column is selected for synchronization.

#### Scenario: Columns of a table
- **WHEN** a table is described with its columns
- **THEN** each column is stored with name, data type, nullability and position
- **AND** its key membership and synchronization selection are stored independently

#### Scenario: Duplicate column
- **WHEN** a table is described with two columns of the same name
- **THEN** the description is rejected and the error names the column and the table

### Requirement: Landing scope of a table
The system SHALL record, for each source table, whether it lands in the common Landing database or in the Landing schema of each environment, and SHALL require one of these two values.

#### Scenario: Shared production table
- **WHEN** a source table is marked as landing in the common Landing database
- **THEN** it is read by all three environments from that one table

#### Scenario: Environment-specific table
- **WHEN** a source table is marked as landing in the environment's Landing schema
- **THEN** each environment has its own table for it

#### Scenario: Missing scope
- **WHEN** a source table is described without a Landing scope
- **THEN** the description is rejected

### Requirement: Landing location is resolved from the metadata
The system SHALL resolve the Landing location of a source table for a given environment: for a table in the common Landing, the schema is the source name and the table name is the source schema and table name joined by an underscore; for an environment-specific table, the schema is Landing and the table name is the source name, source schema and table name joined by underscores, in the warehouse database of that environment.

#### Scenario: Common Landing table
- **WHEN** the table dbo.Customers of the source CRM, marked as common, is resolved for any environment
- **THEN** the location is the table CRM.dbo_Customers in the client's common Landing database

#### Scenario: Environment-specific table
- **WHEN** the table dbo.Orders of the source CRM, marked as environment-specific, is resolved for QA
- **THEN** the location is the table Landing.CRM_dbo_Orders in the QA warehouse database of the client

### Requirement: Metadata is per client
The system SHALL keep the metadata of each client separate, so that describing a source, table or column for one client does not change another client's metadata.

#### Scenario: Same source name in two clients
- **WHEN** two clients each describe a source with the same name
- **THEN** each client holds its own independent definition

### Requirement: Metadata is maintained through procedures
The system SHALL expose the creation and the update of sources, tables and columns through stored procedures that enforce the rules above.

#### Scenario: Invalid change through a procedure
- **WHEN** a procedure is called with data that breaks a rule above
- **THEN** nothing is changed and the caller receives an error

### Requirement: Changes to metadata are audited
The system SHALL keep the history of every change to the metadata, including the previous values, when it happened and who made it.

#### Scenario: Column definition changed
- **WHEN** the data type of a column is changed
- **THEN** the previous definition, the time of the change and the user who made it can be retrieved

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
