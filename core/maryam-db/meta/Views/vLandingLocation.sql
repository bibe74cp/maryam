-- Where the data of every source table lands in every environment of its client.
--   COMMON      : the client's common Landing database, schema = source name, table = <schema>_<table>
--                 (for example CRM.dbo_Customers), the same table for all environments.
--   ENVIRONMENT : the warehouse database of the environment, schema Landing, table = <source>_<schema>_<table>
--                 (for example Landing.CRM_dbo_Orders), one table per environment.
-- LandingDatabase is NULL when that database has not been recorded yet. IsNameTooLong flags a landing table name
-- that would exceed the 128 characters SQL Server allows.
CREATE VIEW [meta].[vLandingLocation]
AS
SELECT
    c.[ClientCode],
    s.[SourceName],
    t.[SchemaName]  AS [SourceSchemaName],
    t.[TableName]   AS [SourceTableName],
    t.[LandingScope],
    tp.[EnvironmentCode],
    tp.[ServerName],
    CASE WHEN t.[LandingScope] = 'COMMON' THEN tp.[CommonLandingDatabase] ELSE tp.[WarehouseDatabase] END AS [LandingDatabase],
    CASE WHEN t.[LandingScope] = 'COMMON' THEN s.[SourceName] ELSE tp.[EnvironmentLandingSchema] END       AS [LandingSchema],
    x.[LandingTable],
    CAST(CASE WHEN LEN(x.[LandingTable]) > 128 THEN 1 ELSE 0 END AS BIT) AS [IsNameTooLong]
FROM [meta].[SourceTable] AS t
INNER JOIN [meta].[Source] AS s ON s.[SourceId] = t.[SourceId]
INNER JOIN [cfg].[Client] AS c ON c.[ClientId] = s.[ClientId]
INNER JOIN [cfg].[vTopology] AS tp ON tp.[ClientCode] = c.[ClientCode]
CROSS APPLY (
    SELECT CONVERT(NVARCHAR (400),
        CASE WHEN t.[LandingScope] = 'COMMON'
             THEN CONCAT(t.[SchemaName], N'_', t.[TableName])
             ELSE CONCAT(s.[SourceName], N'_', t.[SchemaName], N'_', t.[TableName]) END) AS [LandingTable]
) AS x;
