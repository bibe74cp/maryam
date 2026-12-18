-- Describes the objects of the warehouse core (schemas core and log) of the current database, one line per fact,
-- so that two databases can be compared line by line. tSQLt and test objects live in other schemas and are left out.
SET NOCOUNT ON;

SELECT [Fact]
FROM (
    -- Objects, with a hash of the definition of procedures, views and functions.
    SELECT CONCAT(N'OBJECT|', s.[name], N'.', o.[name], N'|', o.[type_desc], N'|', ISNULL(CONVERT(VARCHAR (64), HASHBYTES('SHA2_256', m.[definition]), 2), N'')) COLLATE Latin1_General_BIN2 AS [Fact]
    FROM sys.objects AS o
    INNER JOIN sys.schemas AS s ON s.[schema_id] = o.[schema_id]
    LEFT JOIN sys.sql_modules AS m ON m.[object_id] = o.[object_id]
    WHERE s.[name] IN (N'core', N'log') AND o.[is_ms_shipped] = 0

    UNION ALL
    SELECT CONCAT(N'COLUMN|', s.[name], N'.', o.[name], N'.', c.[column_id], N'|', c.[name], N'|', t.[name], N'|', c.[max_length], N'|', c.[precision], N'|', c.[scale], N'|', c.[is_nullable], N'|', c.[is_identity], N'|', ISNULL(c.[collation_name], N'')) COLLATE Latin1_General_BIN2
    FROM sys.columns AS c
    INNER JOIN sys.objects AS o ON o.[object_id] = c.[object_id]
    INNER JOIN sys.schemas AS s ON s.[schema_id] = o.[schema_id]
    INNER JOIN sys.types AS t ON t.[user_type_id] = c.[user_type_id]
    WHERE s.[name] IN (N'core', N'log') AND o.[is_ms_shipped] = 0

    UNION ALL
    SELECT CONCAT(N'PARAMETER|', s.[name], N'.', o.[name], N'.', p.[parameter_id], N'|', p.[name], N'|', t.[name], N'|', p.[max_length], N'|', p.[is_output], N'|', p.[has_default_value]) COLLATE Latin1_General_BIN2
    FROM sys.parameters AS p
    INNER JOIN sys.objects AS o ON o.[object_id] = p.[object_id]
    INNER JOIN sys.schemas AS s ON s.[schema_id] = o.[schema_id]
    INNER JOIN sys.types AS t ON t.[user_type_id] = p.[user_type_id]
    WHERE s.[name] IN (N'core', N'log') AND o.[is_ms_shipped] = 0

    UNION ALL
    SELECT CONCAT(N'CHECK|', s.[name], N'.', k.[name], N'|', k.[definition]) COLLATE Latin1_General_BIN2
    FROM sys.check_constraints AS k
    INNER JOIN sys.schemas AS s ON s.[schema_id] = k.[schema_id]
    WHERE s.[name] IN (N'core', N'log')

    UNION ALL
    SELECT CONCAT(N'DEFAULT|', s.[name], N'.', k.[name], N'|', k.[definition]) COLLATE Latin1_General_BIN2
    FROM sys.default_constraints AS k
    INNER JOIN sys.schemas AS s ON s.[schema_id] = k.[schema_id]
    WHERE s.[name] IN (N'core', N'log')

    UNION ALL
    SELECT CONCAT(N'INDEX|', s.[name], N'.', o.[name], N'.', i.[name], N'|', i.[type_desc], N'|', i.[is_unique], N'|', ISNULL(i.[filter_definition], N'')) COLLATE Latin1_General_BIN2
    FROM sys.indexes AS i
    INNER JOIN sys.objects AS o ON o.[object_id] = i.[object_id]
    INNER JOIN sys.schemas AS s ON s.[schema_id] = o.[schema_id]
    WHERE s.[name] IN (N'core', N'log') AND o.[is_ms_shipped] = 0 AND i.[name] IS NOT NULL
) AS facts
ORDER BY [Fact] COLLATE Latin1_General_BIN2;
