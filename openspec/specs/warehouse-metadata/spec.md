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
The system SHALL hold, for each table, its columns with name, data type, nullability and position, and SHALL allow a column to be marked as part of the table's key.

#### Scenario: Columns of a table
- **WHEN** a table is described with its columns
- **THEN** each column is stored with name, data type, nullability and position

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
