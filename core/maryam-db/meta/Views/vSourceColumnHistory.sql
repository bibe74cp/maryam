-- Every version of every column definition, oldest first, with what changed: ChangedAt and ChangedBy describe the
-- change that produced each version, and the Previous* columns hold the definition it replaced (NULL for the first version).
CREATE VIEW [meta].[vSourceColumnHistory]
AS
SELECT
    [SourceColumnId],
    [SourceTableId],
    [ColumnName],
    [DataType],
    [IsNullable],
    [OrdinalPosition],
    [IsKey],
    [IsSynchronized],
    [ValidFrom]  AS [ChangedAt],
    [ModifiedBy] AS [ChangedBy],
    LAG([DataType])        OVER (PARTITION BY [SourceColumnId] ORDER BY [ValidFrom]) AS [PreviousDataType],
    LAG([IsNullable])      OVER (PARTITION BY [SourceColumnId] ORDER BY [ValidFrom]) AS [PreviousIsNullable],
    LAG([OrdinalPosition]) OVER (PARTITION BY [SourceColumnId] ORDER BY [ValidFrom]) AS [PreviousOrdinalPosition],
    LAG([IsKey])           OVER (PARTITION BY [SourceColumnId] ORDER BY [ValidFrom]) AS [PreviousIsKey],
    LAG([IsSynchronized])  OVER (PARTITION BY [SourceColumnId] ORDER BY [ValidFrom]) AS [PreviousIsSynchronized],
    [ValidTo]    AS [SupersededAt]
FROM [meta].[SourceColumn] FOR SYSTEM_TIME ALL;
