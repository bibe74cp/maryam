# Warehouse metadata

The sources, tables and columns that each client's data warehouse uses are described in the `meta` schema of the Maryam database. They live only in database tables, separately for each client. Use the procedures to change them: they enforce the rules and return errors that name the offending value.

The examples assume the client `ACME` and its connection `CRM` from [clients-and-environments.md](clients-and-environments.md).

## Model

| Table | What it holds |
| --- | --- |
| `meta.Source` | A system the warehouse reads from: a name (unique per client), a type (`SQL Server`, `PostgreSQL`, `MongoDB`, `Azure` or `Salesforce`) and one of the client's connections. |
| `meta.SourceTable` | A table or collection of a source, identified by schema and name, with its **landing scope**. |
| `meta.SourceColumn` | A column of a table: name, data type, nullability, position and whether it is part of the key (a key column cannot be nullable). |

### Landing scope

Each source table says where its data lands:

| Scope | Meaning | Where | Example |
| --- | --- | --- | --- |
| `COMMON` | A shared copy of production data, read by DEV, QA and PROD. | The client's common Landing database; schema = source name; table = `<schema>_<table>`. | `CRM.dbo_Customers` |
| `ENVIRONMENT` | Data specific to each environment (sample data in DEV, real data in QA and PROD). | The `Landing` schema of each environment's warehouse database; table = `<source>_<schema>_<table>`. | `Landing.CRM_dbo_Orders` |

A landing table name longer than 128 characters is reported as an error instead of being truncated.

## Describing a source

```sql
EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';

EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'COMMON';
EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders',    @LandingScope = 'ENVIRONMENT';

EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders',
     @ColumnName = N'OrderId', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 1, @IsKey = 1;
EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders',
     @ColumnName = N'Amount', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 2;
```

## Synchronizing discovered tables

`meta.SyncSourceTables` atomically creates a Source when requested and adds or refreshes only the selected tables and discovered columns. Pass the saved connection ID and its expected connection fields (`ConnectionName`, `DatabaseEngine`, `ServerName`, `Port`, `DatabaseName`, `AuthenticationMethod`, `LoginName`, `HasCredential`, `RequiresEncryption` and `AllowUntrustedCertificate`). The procedure revalidates those fields before writing. The backend passes an optional `@CredentialCiphertext` for an explicitly supplied Secret password; the procedure commits it with the synchronization. Supply either `@ExistingSourceId` or `@NewSourceName`, not both.

The signed-in web application offers this operation from a saved SQL Server or PostgreSQL connection's **Browse tables** page. Browsing is read-only and lists only tables visible to the operation credentials. A saved encrypted password is used automatically; legacy connections require password re-entry, and a replacement is retained only after success. Save / Sync performs another discovery with a fresh credential request and submits the current definitions; browser-submitted column definitions are never used. New selected tables default to `COMMON` and may use `ENVIRONMENT`; a table already registered to the chosen Source retains its scope. See [the web application API and browser flow](web-application.md#discovering-and-synchronizing-tables).

`@TablesJson` is a non-empty JSON array. Each selected table contains its schema-qualified identity, landing scope for a new table, and all its discovered columns:

```json
[
  {
    "schemaName": "sales",
    "tableName": "Orders",
    "landingScope": "COMMON",
    "columns": [
      {
        "columnName": "OrderId",
        "dataType": "bigint",
        "isNullable": false,
        "ordinalPosition": 1,
        "isPrimaryKey": true
      },
      {
        "columnName": "Amount",
        "dataType": "decimal(18,2)",
        "isNullable": true,
        "ordinalPosition": 2,
        "isPrimaryKey": false
      }
    ]
  }
]
```

For new tables, `landingScope` must be `COMMON` or `ENVIRONMENT`. An existing table keeps its current scope. New columns initialize `IsKey` from `isPrimaryKey`; existing columns keep their manually maintained `IsKey` value. Matching columns refresh only data type, nullability and ordinal position when those values change, retaining row identifiers and temporal history. Unchanged definitions do not create history.

The procedure never deletes or disables unchecked tables, tables or columns absent from discovery, or old names after an upstream rename. Unchecking a table in the browser only excludes it from that request; it does not remove existing metadata. An absent retained column can therefore block an incoming column that needs its ordinal position. A refresh also fails if a manually marked key is now nullable, or if identifiers are too long or collide under the Maryam metadata collation. Resolve these conflicts deliberately in the existing metadata before retrying; synchronization does not truncate names, clear key flags or remove retained columns. All selected changes and optional Source creation commit together or roll back together.

The output parameters return `@SourceId` and the logical counts `@TablesAdded`, `@TablesUpdated`, `@ColumnsAdded` and `@ColumnsUpdated`. A repeated identical synchronization reports zero changes.

## Changing it

`Update` procedures change only what you pass; a parameter left out keeps its current value.

```sql
EXEC meta.UpdateSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders',
     @ColumnName = N'Amount', @DataType = N'decimal(18,2)';

EXEC meta.UpdateSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders', @LandingScope = 'ENVIRONMENT';
EXEC meta.UpdateSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server';
```

## Finding where a table lands

```sql
-- One table in one environment: server, database, schema, table and the quoted three-part name.
EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', N'Customers', 'QA';   -- [Acme_Landing].[CRM].[dbo_Customers]
EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', N'Orders',    'QA';   -- [Acme_DWH_QA].[Landing].[CRM_dbo_Orders]

-- Every table in every environment.
SELECT [EnvironmentCode], [SourceName], [SourceTableName], [LandingDatabase], [LandingSchema], [LandingTable]
FROM meta.vLandingLocation
WHERE [ClientCode] = 'ACME'
ORDER BY [SourceTableName], [EnvironmentCode];
```

## History of changes

`meta.Source`, `meta.SourceTable` and `meta.SourceColumn` are system-versioned: every change keeps the previous values, when it was made and by whom (`ModifiedBy`, stamped by the database on every insert and update). Any version can be queried with `FOR SYSTEM_TIME`. For columns, `meta.vSourceColumnHistory` shows each version with the time (UTC) and user of the change and the definition it replaced:

```sql
SELECT [ColumnName], [PreviousDataType], [DataType], [ChangedAt], [ChangedBy]
FROM meta.vSourceColumnHistory
WHERE [ColumnName] = N'Amount'
ORDER BY [ChangedAt];
```

The first row of a column has `NULL` in `PreviousDataType`. The history records when a row was deleted, but not who deleted it.
