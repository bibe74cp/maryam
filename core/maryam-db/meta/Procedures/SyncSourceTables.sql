-- Synchronizes selected, discovered tables and columns into a source without deleting metadata.
-- Creates the source when requested, then adds or refreshes the selected tables atomically.
CREATE PROCEDURE [meta].[SyncSourceTables]
    @ConnectionId                   INT,
    @ExpectedConnectionName         NVARCHAR (100),
    @ExpectedDatabaseEngine         VARCHAR (20),
    @ExpectedServerName             NVARCHAR (256),
    @ExpectedPort                   INT,
    @ExpectedDatabaseName           NVARCHAR (128),
    @ExpectedAuthenticationMethod   VARCHAR (20),
    @ExpectedLoginName              NVARCHAR (128),
    @ExpectedHasCredential          BIT,
    @ExpectedRequiresEncryption     BIT,
    @ExpectedAllowUntrustedCertificate BIT,
    @CredentialCiphertext           VARBINARY (MAX) = NULL,
    @ExistingSourceId               INT = NULL,
    @NewSourceName                  NVARCHAR (100) = NULL,
    @TablesJson                     NVARCHAR (MAX),
    @SourceId                       INT = NULL OUTPUT,
    @TablesAdded                    INT = NULL OUTPUT,
    @TablesUpdated                  INT = NULL OUTPUT,
    @ColumnsAdded                   INT = NULL OUTPUT,
    @ColumnsUpdated                 INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @TablesAdded = 0;
    SET @TablesUpdated = 0;
    SET @ColumnsAdded = 0;
    SET @ColumnsUpdated = 0;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @ConflictTable NVARCHAR (300), @ConflictColumn NVARCHAR (128), @ConflictOrdinal INT;

    IF @TablesJson IS NULL OR ISJSON(@TablesJson) = 0 OR LEFT(LTRIM(@TablesJson), 1) <> N'['
        OR EXISTS (SELECT 1 FROM OPENJSON(@TablesJson) WHERE [type] <> 5)
    BEGIN
        SET @Message = N'The synchronization payload must contain at least one selected table.';
        THROW 51090, @Message, 1;
    END;

    IF (SELECT COUNT(*) FROM OPENJSON(@TablesJson)) = 0
    BEGIN
        SET @Message = N'The synchronization payload must contain at least one selected table.';
        THROW 51090, @Message, 1;
    END;

    CREATE TABLE #IncomingTables
    (
        [TableIndex]   INT             NOT NULL,
        [SchemaName]   NVARCHAR (4000) NOT NULL,
        [TableName]    NVARCHAR (4000) NOT NULL,
        [LandingScope] NVARCHAR (4000) NOT NULL,
        [ColumnsJson]  NVARCHAR (MAX)   NOT NULL
    );

    INSERT INTO #IncomingTables ([TableIndex], [SchemaName], [TableName], [LandingScope], [ColumnsJson])
    SELECT TRY_CONVERT(INT, t.[key]),
           c.[SchemaName], c.[TableName], c.[LandingScope], c.[ColumnsJson]
    FROM OPENJSON(@TablesJson) AS t
    CROSS APPLY OPENJSON(t.[value]) WITH
    (
        [SchemaName]   NVARCHAR (4000) '$.schemaName',
        [TableName]    NVARCHAR (4000) '$.tableName',
        [LandingScope] NVARCHAR (4000) '$.landingScope',
        [ColumnsJson]  NVARCHAR (MAX)  '$.columns' AS JSON
    ) AS c;

    IF EXISTS (
        SELECT 1 FROM #IncomingTables
        WHERE [TableIndex] IS NULL
           OR [SchemaName] IS NULL OR LEN([SchemaName]) = 0 OR LEN([SchemaName]) > 128
           OR [TableName] IS NULL OR LEN([TableName]) = 0 OR LEN([TableName]) > 128
           OR [LandingScope] IS NULL OR ([LandingScope] <> N'COMMON' AND [LandingScope] <> N'ENVIRONMENT')
           OR [ColumnsJson] IS NULL OR ISJSON([ColumnsJson]) = 0 OR LEFT(LTRIM([ColumnsJson]), 1) <> N'['
    )
    BEGIN
        SET @Message = N'A selected table has an invalid schema, name, landing scope or column list.';
        THROW 51093, @Message, 1;
    END;

    IF EXISTS (
        SELECT 1 FROM #IncomingTables
        GROUP BY [SchemaName], [TableName]
        HAVING COUNT(*) > 1
    )
    BEGIN
        SET @Message = N'The synchronization payload contains a duplicate table.';
        THROW 51093, @Message, 1;
    END;

    CREATE TABLE #IncomingColumns
    (
        [TableIndex]      INT             NOT NULL,
        [ColumnName]      NVARCHAR (4000) NOT NULL,
        [DataType]        NVARCHAR (4000) NOT NULL,
        [IsNullable]      BIT             NULL,
        [OrdinalPosition] INT             NULL,
        [IsPrimaryKey]    BIT             NULL,
        [IsSynchronized]  BIT             NULL
    );

    INSERT INTO #IncomingColumns ([TableIndex], [ColumnName], [DataType], [IsNullable], [OrdinalPosition], [IsPrimaryKey], [IsSynchronized])
    SELECT t.[TableIndex], c.[ColumnName], c.[DataType], c.[IsNullable], c.[OrdinalPosition], c.[IsPrimaryKey], c.[IsSynchronized]
    FROM #IncomingTables AS t
    CROSS APPLY OPENJSON(t.[ColumnsJson]) WITH
    (
        [ColumnName]      NVARCHAR (4000) '$.columnName',
        [DataType]        NVARCHAR (4000) '$.dataType',
        [IsNullable]      BIT             '$.isNullable',
        [OrdinalPosition] INT             '$.ordinalPosition',
        [IsPrimaryKey]    BIT             '$.isPrimaryKey',
        [IsSynchronized]  BIT             '$.isSynchronized'
    ) AS c;

    IF EXISTS (
        SELECT 1 FROM #IncomingColumns
        WHERE [ColumnName] IS NULL OR LEN([ColumnName]) = 0 OR LEN([ColumnName]) > 128
           OR [DataType] IS NULL OR LEN(LTRIM(RTRIM([DataType]))) = 0 OR LEN([DataType]) > 128
           OR [IsNullable] IS NULL OR [OrdinalPosition] IS NULL OR [OrdinalPosition] <= 0
           OR [IsPrimaryKey] IS NULL
    )
    BEGIN
        SET @Message = N'A selected column has an invalid name, data type, nullability, position or key marker.';
        THROW 51093, @Message, 1;
    END;

    IF EXISTS (
        SELECT 1 FROM #IncomingColumns
        GROUP BY [TableIndex], [ColumnName]
        HAVING COUNT(*) > 1
    )
    BEGIN
        SET @Message = N'The synchronization payload contains a duplicate column in a table.';
        THROW 51093, @Message, 1;
    END;

    IF EXISTS (
        SELECT 1 FROM #IncomingColumns
        GROUP BY [TableIndex], [OrdinalPosition]
        HAVING COUNT(*) > 1
    )
    BEGIN
        SET @Message = N'The synchronization payload contains two columns at the same position in a table.';
        THROW 51093, @Message, 1;
    END;

    IF EXISTS (
        SELECT 1 FROM #IncomingTables AS t
        WHERE NOT EXISTS (SELECT 1 FROM #IncomingColumns AS c WHERE c.[TableIndex] = t.[TableIndex])
    )
    BEGIN
        SET @Message = N'A selected table has no columns.';
        THROW 51093, @Message, 1;
    END;

    IF EXISTS (SELECT 1 FROM #IncomingColumns WHERE [IsPrimaryKey] = 1 AND [IsNullable] = 1)
    BEGIN
        SET @Message = N'A primary-key column in the synchronization payload cannot be nullable.';
        THROW 51095, @Message, 1;
    END;

    IF @ExistingSourceId IS NOT NULL AND @NewSourceName IS NOT NULL
    BEGIN
        SET @Message = N'Choose an existing source or name a new source, not both.';
        THROW 51092, @Message, 1;
    END;

    IF @ExistingSourceId IS NULL
    BEGIN
        IF @NewSourceName IS NULL OR LEN(LTRIM(RTRIM(@NewSourceName))) = 0 OR LEN(@NewSourceName) > 100
        BEGIN
            SET @Message = N'A valid new source name is required when no existing source is chosen.';
            THROW 51092, @Message, 1;
        END;
    END;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @ClientId INT, @ConnectionName NVARCHAR (100), @DatabaseEngine VARCHAR (20),
                @ServerName NVARCHAR (256), @Port INT, @DatabaseName NVARCHAR (128),
                @AuthenticationMethod VARCHAR (20), @LoginName NVARCHAR (128), @HasCredential BIT,
                @RequiresEncryption BIT, @AllowUntrustedCertificate BIT;

        SELECT @ClientId = [ClientId], @ConnectionName = [ConnectionName], @DatabaseEngine = [DatabaseEngine],
               @ServerName = [ServerName], @Port = [Port], @DatabaseName = [DatabaseName],
               @AuthenticationMethod = [AuthenticationMethod], @LoginName = [LoginName],
               @HasCredential = CASE WHEN [CredentialCiphertext] IS NOT NULL THEN 1 ELSE 0 END,
               @RequiresEncryption = [RequiresEncryption], @AllowUntrustedCertificate = [AllowUntrustedCertificate]
        FROM [cfg].[Connection] WITH (UPDLOCK, HOLDLOCK)
        WHERE [ConnectionId] = @ConnectionId;

        IF @ClientId IS NULL
        BEGIN
            SET @Message = N'Connection ''' + ISNULL(CONVERT (NVARCHAR (20), @ConnectionId), N'NULL') + N''' does not exist.';
            THROW 51904, @Message, 1;
        END;

        IF @CredentialCiphertext IS NOT NULL
           AND (@AuthenticationMethod <> 'Secret' OR DATALENGTH(@CredentialCiphertext) = 0)
        BEGIN
            SET @Message = N'Connection credentials can be saved only as non-empty encrypted bytes for Secret authentication.';
            THROW 51023, @Message, 1;
        END;

        IF EXISTS (
            SELECT @ConnectionName COLLATE Latin1_General_BIN2, @DatabaseEngine COLLATE Latin1_General_BIN2,
                   @ServerName COLLATE Latin1_General_BIN2, @Port, @DatabaseName COLLATE Latin1_General_BIN2,
                   @AuthenticationMethod COLLATE Latin1_General_BIN2, @LoginName COLLATE Latin1_General_BIN2,
                   @HasCredential, @RequiresEncryption, @AllowUntrustedCertificate
            EXCEPT
            SELECT @ExpectedConnectionName COLLATE Latin1_General_BIN2, @ExpectedDatabaseEngine COLLATE Latin1_General_BIN2,
                   @ExpectedServerName COLLATE Latin1_General_BIN2, @ExpectedPort, @ExpectedDatabaseName COLLATE Latin1_General_BIN2,
                   @ExpectedAuthenticationMethod COLLATE Latin1_General_BIN2, @ExpectedLoginName COLLATE Latin1_General_BIN2,
                   @ExpectedHasCredential, @ExpectedRequiresEncryption, @ExpectedAllowUntrustedCertificate
        )
        BEGIN
            SET @Message = N'Connection ''' + @ConnectionName + N''' changed after the tables were browsed. Browse again.';
            THROW 51091, @Message, 1;
        END;

        DECLARE @ClientCode VARCHAR (30) = (SELECT [ClientCode] FROM [cfg].[Client] WHERE [ClientId] = @ClientId);

        IF @ExistingSourceId IS NOT NULL
        BEGIN
            DECLARE @SourceClientId INT, @SourceConnectionId INT, @SourceType VARCHAR (20);
            SELECT @SourceClientId = [ClientId], @SourceConnectionId = [ConnectionId], @SourceType = [SourceType]
            FROM [meta].[Source] WITH (UPDLOCK, HOLDLOCK)
            WHERE [SourceId] = @ExistingSourceId;

            IF @SourceClientId IS NULL
            BEGIN
                SET @Message = N'Source ''' + CONVERT (NVARCHAR (20), @ExistingSourceId) + N''' does not exist.';
                THROW 51092, @Message, 1;
            END;

            IF @SourceClientId <> @ClientId OR @SourceConnectionId <> @ConnectionId OR @SourceType <> @DatabaseEngine
            BEGIN
                SET @Message = N'Source ''' + CONVERT (NVARCHAR (20), @ExistingSourceId)
                    + N''' does not belong to connection ''' + @ConnectionName + N''' with source type ''' + @DatabaseEngine + N'''.';
                THROW 51092, @Message, 1;
            END;

            SET @SourceId = @ExistingSourceId;
        END
        ELSE
        BEGIN
            SET @SourceId = NULL;
            EXEC [meta].[AddSource]
                @ClientCode = @ClientCode,
                @SourceName = @NewSourceName,
                @SourceType = @DatabaseEngine,
                @ConnectionName = @ConnectionName,
                @SourceId = @SourceId OUTPUT;
        END;

        CREATE TABLE #WorkTables
        (
            [TableId]         INT             NOT NULL,
            [SchemaName]      NVARCHAR (128)  NOT NULL,
            [TableName]       NVARCHAR (128)  NOT NULL,
            [LandingScope]    VARCHAR (11)    NOT NULL,
            [ExistingTableId] INT             NULL,
            [WasExisting]     BIT             NOT NULL DEFAULT (0)
        );

        INSERT INTO #WorkTables ([TableId], [SchemaName], [TableName], [LandingScope])
        SELECT [TableIndex], CAST([SchemaName] AS NVARCHAR (128)), CAST([TableName] AS NVARCHAR (128)), CAST([LandingScope] AS VARCHAR (11))
        FROM #IncomingTables;

        UPDATE wt
        SET [ExistingTableId] = st.[SourceTableId], [WasExisting] = 1
        FROM #WorkTables AS wt
        INNER JOIN [meta].[SourceTable] AS st WITH (UPDLOCK, HOLDLOCK)
            ON st.[SourceId] = @SourceId AND st.[SchemaName] = wt.[SchemaName] AND st.[TableName] = wt.[TableName];

        CREATE TABLE #WorkColumns
        (
            [TableId]           INT             NOT NULL,
            [ColumnName]        NVARCHAR (128)  NOT NULL,
            [DataType]          NVARCHAR (128)  NOT NULL,
            [IsNullable]        BIT             NOT NULL,
            [OrdinalPosition]   INT             NOT NULL,
            [IsPrimaryKey]      BIT             NOT NULL,
            [IsSynchronized]    BIT             NOT NULL,
            [ExistingColumnId]  INT             NULL,
            [ExistingIsKey]     BIT             NULL,
            [ExistingIsSynchronized] BIT        NULL,
            [ExistingOrdinal]   INT             NULL,
            [ExistingDataType]  NVARCHAR (128)  NULL,
            [ExistingIsNullable] BIT            NULL,
            [Changed]           BIT             NOT NULL DEFAULT (0)
        );

        INSERT INTO #WorkColumns ([TableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition], [IsPrimaryKey], [IsSynchronized])
        SELECT [TableIndex], CAST([ColumnName] AS NVARCHAR (128)), CAST([DataType] AS NVARCHAR (128)),
               [IsNullable], [OrdinalPosition], [IsPrimaryKey],
               CASE WHEN [IsPrimaryKey] = 1 THEN 1 ELSE ISNULL([IsSynchronized], 0) END
        FROM #IncomingColumns;

        UPDATE wc
        SET [ExistingColumnId] = col.[SourceColumnId],
            [ExistingIsKey] = col.[IsKey],
            [ExistingIsSynchronized] = col.[IsSynchronized],
            [ExistingOrdinal] = col.[OrdinalPosition],
            [ExistingDataType] = col.[DataType],
            [ExistingIsNullable] = col.[IsNullable]
        FROM #WorkColumns AS wc
        INNER JOIN #WorkTables AS wt ON wt.[TableId] = wc.[TableId] AND wt.[ExistingTableId] IS NOT NULL
        INNER JOIN [meta].[SourceColumn] AS col WITH (UPDLOCK, HOLDLOCK)
            ON col.[SourceTableId] = wt.[ExistingTableId] AND col.[ColumnName] = wc.[ColumnName];

        IF EXISTS (
            SELECT 1 FROM #WorkColumns
            WHERE [ExistingColumnId] IS NOT NULL AND [ExistingIsKey] = 1 AND [IsNullable] = 1
        )
        BEGIN
            SELECT TOP (1) @ConflictTable = wt.[SchemaName] + N'.' + wt.[TableName], @ConflictColumn = wc.[ColumnName]
            FROM #WorkColumns AS wc
            INNER JOIN #WorkTables AS wt ON wt.[TableId] = wc.[TableId]
            WHERE wc.[ExistingColumnId] IS NOT NULL AND wc.[ExistingIsKey] = 1 AND wc.[IsNullable] = 1;

            SET @Message = N'Column ''' + @ConflictColumn + N''' of table ' + @ConflictTable
                + N' is marked as a key in Maryam but is nullable in the source. Resolve the metadata manually, then synchronize again.';
            THROW 51095, @Message, 1;
        END;

        IF EXISTS (
            SELECT 1
            FROM #WorkColumns AS wc
            INNER JOIN #WorkTables AS wt ON wt.[TableId] = wc.[TableId] AND wt.[ExistingTableId] IS NOT NULL
            INNER JOIN [meta].[SourceColumn] AS retained
                ON retained.[SourceTableId] = wt.[ExistingTableId]
               AND retained.[OrdinalPosition] = wc.[OrdinalPosition]
            WHERE NOT EXISTS (
                SELECT 1 FROM #WorkColumns AS incoming
                WHERE incoming.[TableId] = wc.[TableId] AND incoming.[ColumnName] = retained.[ColumnName]
            )
        )
        BEGIN
            SELECT TOP (1) @ConflictOrdinal = wc.[OrdinalPosition], @ConflictTable = wt.[SchemaName] + N'.' + wt.[TableName],
                   @ConflictColumn = wc.[ColumnName]
            FROM #WorkColumns AS wc
            INNER JOIN #WorkTables AS wt ON wt.[TableId] = wc.[TableId] AND wt.[ExistingTableId] IS NOT NULL
            INNER JOIN [meta].[SourceColumn] AS retained
                ON retained.[SourceTableId] = wt.[ExistingTableId]
               AND retained.[OrdinalPosition] = wc.[OrdinalPosition]
            WHERE NOT EXISTS (
                SELECT 1 FROM #WorkColumns AS incoming
                WHERE incoming.[TableId] = wc.[TableId] AND incoming.[ColumnName] = retained.[ColumnName]
            );

            SET @Message = N'Position ' + CONVERT (NVARCHAR (11), @ConflictOrdinal) + N' of column ''' + @ConflictColumn
                + N''' in table ' + @ConflictTable
                + N' is already used by a retained metadata column. Resolve the metadata manually, then synchronize again.';
            THROW 51094, @Message, 1;
        END;

        UPDATE #WorkColumns
        SET [Changed] = CASE WHEN [ExistingColumnId] IS NOT NULL AND (
                [DataType] COLLATE Latin1_General_BIN2 <> [ExistingDataType] COLLATE Latin1_General_BIN2
                OR [IsNullable] <> [ExistingIsNullable]
                OR [OrdinalPosition] <> [ExistingOrdinal]
                OR [IsSynchronized] <> [ExistingIsSynchronized]
            ) THEN 1 ELSE 0 END;

        DECLARE @MaxPosition BIGINT = 0, @MovedCount INT = 0;
        SELECT @MaxPosition = ISNULL(MAX([Position]), 0)
        FROM (
            SELECT CAST([OrdinalPosition] AS BIGINT) AS [Position] FROM #WorkColumns
            UNION ALL
            SELECT CAST(col.[OrdinalPosition] AS BIGINT)
            FROM [meta].[SourceColumn] AS col
            INNER JOIN #WorkTables AS wt ON wt.[ExistingTableId] = col.[SourceTableId]
        ) AS positions;

        SELECT @MovedCount = COUNT(*) FROM #WorkColumns
        WHERE [ExistingColumnId] IS NOT NULL AND [ExistingOrdinal] <> [OrdinalPosition];

        IF @MaxPosition + @MovedCount > 2147483647
        BEGIN
            SET @Message = N'The column positions of the selected tables cannot be moved within the supported integer range. Resolve the metadata manually, then synchronize again.';
            THROW 51094, @Message, 1;
        END;

        INSERT INTO [meta].[SourceTable] ([SourceId], [SchemaName], [TableName], [LandingScope])
        SELECT @SourceId, [SchemaName], [TableName], [LandingScope]
        FROM #WorkTables
        WHERE [ExistingTableId] IS NULL
        ORDER BY [TableId];
        SET @TablesAdded = @@ROWCOUNT;

        UPDATE wt
        SET [ExistingTableId] = st.[SourceTableId]
        FROM #WorkTables AS wt
        INNER JOIN [meta].[SourceTable] AS st
            ON st.[SourceId] = @SourceId AND st.[SchemaName] = wt.[SchemaName] AND st.[TableName] = wt.[TableName]
        WHERE wt.[ExistingTableId] IS NULL;

        ;WITH Moved AS (
            SELECT [ExistingColumnId], ROW_NUMBER() OVER (ORDER BY [TableId], [ExistingColumnId]) AS [PositionNumber]
            FROM #WorkColumns
            WHERE [ExistingColumnId] IS NOT NULL AND [ExistingOrdinal] <> [OrdinalPosition]
        )
        UPDATE col
        SET [OrdinalPosition] = CAST(@MaxPosition + moved.[PositionNumber] AS INT)
        FROM [meta].[SourceColumn] AS col
        INNER JOIN Moved AS moved ON moved.[ExistingColumnId] = col.[SourceColumnId];

        UPDATE col
        SET [DataType] = wc.[DataType],
            [IsNullable] = wc.[IsNullable],
            [OrdinalPosition] = wc.[OrdinalPosition],
            [IsSynchronized] = wc.[IsSynchronized]
        FROM [meta].[SourceColumn] AS col
        INNER JOIN #WorkColumns AS wc ON wc.[ExistingColumnId] = col.[SourceColumnId]
        WHERE wc.[Changed] = 1;
        SET @ColumnsUpdated = @@ROWCOUNT;

        INSERT INTO [meta].[SourceColumn] ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition], [IsKey], [IsSynchronized])
        SELECT wt.[ExistingTableId], wc.[ColumnName], wc.[DataType], wc.[IsNullable], wc.[OrdinalPosition], wc.[IsPrimaryKey], wc.[IsSynchronized]
        FROM #WorkColumns AS wc
        INNER JOIN #WorkTables AS wt ON wt.[TableId] = wc.[TableId]
        WHERE wc.[ExistingColumnId] IS NULL;
        SET @ColumnsAdded = @@ROWCOUNT;

        SELECT @TablesUpdated = COUNT(DISTINCT wc.[TableId])
        FROM #WorkColumns AS wc
        INNER JOIN #WorkTables AS wt ON wt.[TableId] = wc.[TableId]
        WHERE wt.[WasExisting] = 1 AND (wc.[ExistingColumnId] IS NULL OR wc.[Changed] = 1);

        IF @CredentialCiphertext IS NOT NULL
        BEGIN
            UPDATE [cfg].[Connection]
            SET [CredentialCiphertext] = @CredentialCiphertext,
                [CredentialRef] = NULL
            WHERE [ConnectionId] = @ConnectionId;
        END;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
