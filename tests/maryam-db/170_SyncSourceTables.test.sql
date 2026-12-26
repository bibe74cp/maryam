EXEC tSQLt.NewTestClass 'SyncSourceTablesTests';
GO
CREATE PROCEDURE SyncSourceTablesTests.[Setup]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    DECLARE @AcmeId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @GlobexId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'GLOBEX');
    INSERT INTO cfg.Connection ([ClientId], [ConnectionName], [ServerName], [DatabaseName], [AuthenticationMethod], [CredentialRef], [LoginName])
    VALUES
        (@AcmeId, N'CRM', N'crm-sql01', N'CRM', 'Secret', N'keyvault://maryam-dev/crm', N'crm_reader'),
        (@AcmeId, N'Shop', N'shop-pg01', N'shop', 'Secret', N'keyvault://maryam-dev/shop', N'shop_reader'),
        (@GlobexId, N'CRM', N'globex-sql01', N'CRM', 'Secret', N'keyvault://maryam-dev/globex', N'globex_reader');
    UPDATE cfg.Connection SET [DatabaseEngine] = 'PostgreSQL', [Port] = 5432 WHERE [ClientId] = @AcmeId AND [ConnectionName] = N'Shop';
END;
GO
CREATE PROCEDURE SyncSourceTablesTests.[Cleanup]
AS
BEGIN
    DELETE FROM meta.SourceColumn;
    DELETE FROM meta.SourceTable;
    DELETE FROM meta.Source;
    DELETE FROM cfg.Connection;
    DELETE FROM cfg.Client;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test an initial import creates a source and selected tables with their scopes]
AS
BEGIN
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[
      {"schemaName":"dbo","tableName":"Customers","landingScope":"COMMON","columns":[
        {"columnName":"CustomerId","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true},
        {"columnName":"Name","dataType":"nvarchar(100)","isNullable":true,"ordinalPosition":2,"isPrimaryKey":false}]},
      {"schemaName":"sales","tableName":"Orders","landingScope":"ENVIRONMENT","columns":[
        {"columnName":"OrderId","dataType":"bigint","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true},
        {"columnName":"Amount","dataType":"decimal(18,2)","isNullable":true,"ordinalPosition":2,"isPrimaryKey":false}]}
    ]';

    DECLARE @SourceId INT, @TablesAdded INT, @TablesUpdated INT, @ColumnsAdded INT, @ColumnsUpdated INT;
    EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
        @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
        @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader',
        @ExpectedHasCredential = 0, @ExpectedRequiresEncryption = 1,
        @ExpectedAllowUntrustedCertificate = 0, @CredentialCiphertext = 0xAABBCC,
        @NewSourceName = N'SourceCRM', @TablesJson = @Tables,
        @SourceId = @SourceId OUTPUT, @TablesAdded = @TablesAdded OUTPUT, @TablesUpdated = @TablesUpdated OUTPUT,
        @ColumnsAdded = @ColumnsAdded OUTPUT, @ColumnsUpdated = @ColumnsUpdated OUTPUT;

    IF @SourceId IS NULL EXEC tSQLt.Fail 'The new source was not returned.';
    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @TablesAdded;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @TablesUpdated;
    EXEC tSQLt.AssertEquals @Expected = 4, @Actual = @ColumnsAdded;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ColumnsUpdated;

    DECLARE @StoredCredential VARBINARY (MAX), @LegacyReference NVARCHAR (400);
    SELECT @StoredCredential = [CredentialCiphertext], @LegacyReference = [CredentialRef]
    FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    DECLARE @StoredCredentialHex VARCHAR (20) = sys.fn_varbintohexstr(@StoredCredential);
    EXEC tSQLt.AssertEqualsString @Expected = '0xAABBCC', @Actual = @StoredCredentialHex;
    EXEC tSQLt.AssertEquals @Expected = NULL, @Actual = @LegacyReference;

    SELECT t.[SchemaName], t.[TableName], t.[LandingScope], c.[ColumnName], c.[DataType], c.[IsNullable], c.[OrdinalPosition], c.[IsKey], c.[IsSynchronized]
    INTO #Actual
    FROM meta.SourceColumn AS c
    JOIN meta.SourceTable AS t ON t.[SourceTableId] = c.[SourceTableId]
    WHERE t.[SourceId] = @SourceId;

    SELECT * INTO #Expected FROM (VALUES
        (N'dbo', N'Customers', 'COMMON', N'CustomerId', N'int', 0, 1, 1, 1),
        (N'dbo', N'Customers', 'COMMON', N'Name', N'nvarchar(100)', 1, 2, 0, 0),
        (N'sales', N'Orders', 'ENVIRONMENT', N'OrderId', N'bigint', 0, 1, 1, 1),
        (N'sales', N'Orders', 'ENVIRONMENT', N'Amount', N'decimal(18,2)', 1, 2, 0, 0)
    ) AS x ([SchemaName], [TableName], [LandingScope], [ColumnName], [DataType], [IsNullable], [OrdinalPosition], [IsKey], [IsSynchronized]);
    EXEC tSQLt.AssertEqualsTable @Expected = '#Expected', @Actual = '#Actual';
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test a failed synchronization does not retain the supplied credential]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'ExistingSource', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Customers","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true}]}]';
    DECLARE @Failed BIT = 0;

    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader',
            @ExpectedHasCredential = 0, @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0,
            @CredentialCiphertext = 0xAABBCC, @NewSourceName = N'ExistingSource', @TablesJson = @Tables;
    END TRY
    BEGIN CATCH
        SET @Failed = 1;
    END CATCH;

    IF @Failed = 0 EXEC tSQLt.Fail 'The duplicate source name was not rejected.';

    DECLARE @StoredCredential VARBINARY (MAX), @LegacyReference NVARCHAR (400);
    SELECT @StoredCredential = [CredentialCiphertext], @LegacyReference = [CredentialRef]
    FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    DECLARE @StoredCredentialHex VARCHAR (20) = sys.fn_varbintohexstr(@StoredCredential);
    EXEC tSQLt.AssertEqualsString @Expected = NULL, @Actual = @StoredCredentialHex;
    EXEC tSQLt.AssertEqualsString @Expected = N'keyvault://maryam-dev/crm', @Actual = @LegacyReference;
END;
GO
CREATE PROCEDURE SyncSourceTablesTests.[test an existing source receives new tables]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'SourceCRM');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Customers","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true}]}]';
    DECLARE @ResultSourceId INT, @TablesAdded INT, @TablesUpdated INT, @ColumnsAdded INT, @ColumnsUpdated INT;

    EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
        @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
        @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
        @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @SourceId,
        @TablesJson = @Tables, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @TablesAdded OUTPUT,
        @TablesUpdated = @TablesUpdated OUTPUT, @ColumnsAdded = @ColumnsAdded OUTPUT, @ColumnsUpdated = @ColumnsUpdated OUTPUT;

    EXEC tSQLt.AssertEquals @Expected = @SourceId, @Actual = @ResultSourceId;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @TablesAdded;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ColumnsAdded;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ColumnsUpdated;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test a source of another connection, client or type is rejected without changes]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'ShopSource', @SourceType = 'PostgreSQL', @ConnectionName = N'Shop';
    EXEC meta.AddSource @ClientCode = 'GLOBEX', @SourceName = N'OtherSource', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'WrongTypeSource', @SourceType = 'PostgreSQL', @ConnectionName = N'CRM';
    DECLARE @ShopSourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'ShopSource');
    DECLARE @OtherSourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'OtherSource');
    DECLARE @WrongTypeSourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'WrongTypeSource');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Customers","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true}]}]';

    DECLARE @Message NVARCHAR (2048) = N'', @SourceId INT, @A INT, @B INT, @C INT, @D INT;
    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @ShopSourceId,
            @TablesJson = @Tables, @SourceId = @SourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%does not belong to connection%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    SET @Message = N'';
    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @WrongTypeSourceId,
            @TablesJson = @Tables, @SourceId = @SourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%source type ''SQL Server''%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    SET @Message = N'';
    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @OtherSourceId,
            @TablesJson = @Tables, @SourceId = @SourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%does not belong to connection%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    DECLARE @TablesCount INT = (SELECT COUNT(*) FROM meta.SourceTable);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @TablesCount;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test an invalid selected column rolls back the whole batch including the new source]
AS
BEGIN
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[
      {"schemaName":"dbo","tableName":"Good","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true}]},
      {"schemaName":"dbo","tableName":"Bad","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":true,"ordinalPosition":1,"isPrimaryKey":true}]}]';
    DECLARE @Message NVARCHAR (2048) = N'', @SourceId INT, @A INT, @B INT, @C INT, @D INT;
    DECLARE @ActualCount INT;
    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @NewSourceName = N'RollbackSource',
            @TablesJson = @Tables, @SourceId = @SourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%primary-key column%cannot be nullable%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    SELECT @ActualCount = COUNT(*) FROM meta.Source;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ActualCount;
    SELECT @ActualCount = COUNT(*) FROM meta.SourceTable;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ActualCount;
    SELECT @ActualCount = COUNT(*) FROM meta.SourceColumn;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ActualCount;
END;
GO
CREATE PROCEDURE SyncSourceTablesTests.[test a repeated synchronization makes no changes and writes no history]
AS
BEGIN
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Customers","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true},{"columnName":"Name","dataType":"nvarchar(100)","isNullable":true,"ordinalPosition":2,"isPrimaryKey":false}]}]';
    DECLARE @SourceId INT, @A INT, @B INT, @C INT, @D INT;

    EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
        @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
        @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
        @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @NewSourceName = N'SourceCRM',
        @TablesJson = @Tables, @SourceId = @SourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
        @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;

    DECLARE @ColumnId INT = (SELECT [SourceColumnId] FROM meta.SourceColumn WHERE [ColumnName] = N'Name');
    DECLARE @HistoryBefore INT = (SELECT COUNT(*) FROM meta.SourceColumnHistory);
    DECLARE @ActualId INT, @ActualHistory INT;

    DECLARE @ExistingSourceId INT = @SourceId;
    DECLARE @ResultSourceId INT;
    EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
        @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
        @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
        @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @ExistingSourceId,
        @TablesJson = @Tables, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
        @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;

    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @A;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @B;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @C;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @D;
    SELECT @ActualId = [SourceColumnId] FROM meta.SourceColumn WHERE [ColumnName] = N'Name';
    SELECT @ActualHistory = COUNT(*) FROM meta.SourceColumnHistory;
    EXEC tSQLt.AssertEquals @Expected = @ColumnId, @Actual = @ActualId;
    EXEC tSQLt.AssertEquals @Expected = @HistoryBefore, @Actual = @ActualHistory;
END;
GO
CREATE PROCEDURE SyncSourceTablesTests.[test an existing column is refreshed while keeping its identifier, table scope and manual key flag]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'SourceCRM');
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'ENVIRONMENT';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Customers',
        @ColumnName = N'Amount', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 1, @IsKey = 1;
    DECLARE @ColumnId INT = (SELECT [SourceColumnId] FROM meta.SourceColumn WHERE [ColumnName] = N'Amount');
    DECLARE @TableId INT = (SELECT [SourceTableId] FROM meta.SourceTable WHERE [TableName] = N'Customers');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Customers","landingScope":"COMMON","columns":[{"columnName":"Amount","dataType":"decimal(18,2)","isNullable":false,"ordinalPosition":1,"isPrimaryKey":false,"isSynchronized":true}]}]';
    DECLARE @ResultSourceId INT, @A INT, @B INT, @C INT, @D INT;
    DECLARE @ActualColumnId INT, @ActualDataType NVARCHAR (128), @ActualIsKey BIT, @ActualIsSynchronized BIT, @ActualTableId INT, @ActualScope VARCHAR (11);

    EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
        @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
        @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
        @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @SourceId,
        @TablesJson = @Tables, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
        @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;

    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @D;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @B;
    SELECT @ActualColumnId = [SourceColumnId], @ActualDataType = [DataType], @ActualIsKey = [IsKey], @ActualIsSynchronized = [IsSynchronized]
    FROM meta.SourceColumn WHERE [ColumnName] = N'Amount';
    SELECT @ActualTableId = [SourceTableId], @ActualScope = [LandingScope]
    FROM meta.SourceTable WHERE [TableName] = N'Customers';
    EXEC tSQLt.AssertEquals @Expected = @ColumnId, @Actual = @ActualColumnId;
    EXEC tSQLt.AssertEquals @Expected = N'decimal(18,2)', @Actual = @ActualDataType;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ActualIsKey;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ActualIsSynchronized;
    EXEC tSQLt.AssertEquals @Expected = @TableId, @Actual = @ActualTableId;
    EXEC tSQLt.AssertEqualsString @Expected = 'ENVIRONMENT', @Actual = @ActualScope;
END;
GO
CREATE PROCEDURE SyncSourceTablesTests.[test two existing columns can exchange positions atomically]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'SourceCRM');
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Swap', @LandingScope = 'COMMON';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Swap',
        @ColumnName = N'A', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 1;
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Swap',
        @ColumnName = N'B', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 2;
    DECLARE @AId INT = (SELECT [SourceColumnId] FROM meta.SourceColumn WHERE [ColumnName] = N'A');
    DECLARE @BId INT = (SELECT [SourceColumnId] FROM meta.SourceColumn WHERE [ColumnName] = N'B');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Swap","landingScope":"COMMON","columns":[{"columnName":"B","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":false},{"columnName":"A","dataType":"int","isNullable":false,"ordinalPosition":2,"isPrimaryKey":false}]}]';
    DECLARE @ResultSourceId INT, @A INT, @B INT, @C INT, @D INT;
    DECLARE @ActualAId INT, @ActualBId INT, @ActualAOrdinal INT, @ActualBOrdinal INT;

    EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
        @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
        @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
        @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @SourceId,
        @TablesJson = @Tables, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
        @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;

    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @D;
    SELECT @ActualAId = [SourceColumnId], @ActualAOrdinal = [OrdinalPosition] FROM meta.SourceColumn WHERE [ColumnName] = N'A';
    SELECT @ActualBId = [SourceColumnId], @ActualBOrdinal = [OrdinalPosition] FROM meta.SourceColumn WHERE [ColumnName] = N'B';
    EXEC tSQLt.AssertEquals @Expected = @AId, @Actual = @ActualAId;
    EXEC tSQLt.AssertEquals @Expected = @BId, @Actual = @ActualBId;
    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @ActualAOrdinal;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ActualBOrdinal;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test a retained column position conflict is rejected and rolls back all changes]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'SourceCRM');
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Orders', @LandingScope = 'COMMON';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Orders',
        @ColumnName = N'OldColumn', @DataType = N'int', @IsNullable = 1, @OrdinalPosition = 1;
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[
      {"schemaName":"dbo","tableName":"NewTable","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true}]},
      {"schemaName":"dbo","tableName":"Orders","landingScope":"COMMON","columns":[{"columnName":"NewColumn","dataType":"int","isNullable":true,"ordinalPosition":1,"isPrimaryKey":false}]}]';
    DECLARE @Message NVARCHAR (2048) = N'', @ResultSourceId INT, @A INT, @B INT, @C INT, @D INT;
    DECLARE @ActualTableCount INT, @ActualColumnCount INT;
    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @SourceId,
            @TablesJson = @Tables, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%already used by a retained metadata column%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;
    SELECT @ActualTableCount = COUNT(*) FROM meta.SourceTable;
    SELECT @ActualColumnCount = COUNT(*) FROM meta.SourceColumn;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ActualTableCount;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ActualColumnCount;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test a newly nullable manual key is rejected without changes]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'SourceCRM');
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Keyed', @LandingScope = 'COMMON';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Keyed',
        @ColumnName = N'Id', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 1, @IsKey = 1;
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Keyed","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":true,"ordinalPosition":1,"isPrimaryKey":false}]}]';
    DECLARE @Message NVARCHAR (2048) = N'', @ResultSourceId INT, @A INT, @B INT, @C INT, @D INT;
    DECLARE @ActualNullable BIT, @ActualIsKey BIT;
    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @SourceId,
            @TablesJson = @Tables, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%marked as a key in Maryam but is nullable in the source%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;
    SELECT @ActualNullable = [IsNullable], @ActualIsKey = [IsKey]
    FROM meta.SourceColumn WHERE [ColumnName] = N'Id';
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ActualNullable;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ActualIsKey;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test a removed or renamed column is retained and the new column is added]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'SourceCRM');
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'People', @LandingScope = 'COMMON';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'People',
        @ColumnName = N'OldName', @DataType = N'nvarchar(50)', @IsNullable = 1, @OrdinalPosition = 1;
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"People","landingScope":"COMMON","columns":[{"columnName":"NewName","dataType":"nvarchar(100)","isNullable":true,"ordinalPosition":2,"isPrimaryKey":false}]}]';
    DECLARE @ResultSourceId INT, @A INT, @B INT, @C INT, @D INT;
    DECLARE @ActualCount INT, @ActualOldCount INT, @ActualNewCount INT;

    EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
        @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
        @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
        @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @SourceId,
        @TablesJson = @Tables, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
        @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;

    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @C;
    SELECT @ActualCount = COUNT(*) FROM meta.SourceColumn;
    SELECT @ActualOldCount = COUNT(*) FROM meta.SourceColumn WHERE [ColumnName] = N'OldName';
    SELECT @ActualNewCount = COUNT(*) FROM meta.SourceColumn WHERE [ColumnName] = N'NewName';
    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @ActualCount;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ActualOldCount;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ActualNewCount;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test an unselected table is not removed]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'SourceCRM');
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Unchecked', @LandingScope = 'COMMON';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Checked', @LandingScope = 'COMMON';
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Checked","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true}]}]';
    DECLARE @ResultSourceId INT, @A INT, @B INT, @C INT, @D INT;
    DECLARE @ActualTableCount INT, @ActualUncheckedCount INT;

    EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
        @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
        @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
        @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @SourceId,
        @TablesJson = @Tables, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
        @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;

    SELECT @ActualTableCount = COUNT(*) FROM meta.SourceTable;
    SELECT @ActualUncheckedCount = COUNT(*) FROM meta.SourceTable WHERE [TableName] = N'Unchecked';
    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @ActualTableCount;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ActualUncheckedCount;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test stale connection values are rejected without creating a source]
AS
BEGIN
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Customers","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true}]}]';
    DECLARE @Message NVARCHAR (2048) = N'', @ResultSourceId INT, @A INT, @B INT, @C INT, @D INT;
    DECLARE @ActualSourceCount INT;
    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'changed-server', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @NewSourceName = N'StaleSource',
            @TablesJson = @Tables, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%changed after the tables were browsed%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;
    SELECT @ActualSourceCount = COUNT(*) FROM meta.Source;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ActualSourceCount;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test overlength and case-colliding identifiers are rejected without changes]
AS
BEGIN
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @TooLong NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"' + REPLICATE(N'T', 129) + N'","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true}]}]';
    DECLARE @Collision NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Orders","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true}]},{"schemaName":"dbo","tableName":"ORDERS","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true}]}]';
    DECLARE @Message NVARCHAR (2048) = N'', @ResultSourceId INT, @A INT, @B INT, @C INT, @D INT;
    DECLARE @ActualSourceCount INT;

    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @NewSourceName = N'LongSource',
            @TablesJson = @TooLong, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%invalid schema, name%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    SET @Message = N'';
    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @NewSourceName = N'CollisionSource',
            @TablesJson = @Collision, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%duplicate table%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    SELECT @ActualSourceCount = COUNT(*) FROM meta.Source;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ActualSourceCount;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test an empty payload and duplicate columns are rejected without changes]
AS
BEGIN
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Empty NVARCHAR (MAX) = N'[]';
    DECLARE @Duplicate NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Dup","landingScope":"COMMON","columns":[{"columnName":"Id","dataType":"int","isNullable":false,"ordinalPosition":1,"isPrimaryKey":true},{"columnName":"ID","dataType":"int","isNullable":false,"ordinalPosition":2,"isPrimaryKey":false}]}]';
    DECLARE @Message NVARCHAR (2048) = N'', @ResultSourceId INT, @A INT, @B INT, @C INT, @D INT;
    DECLARE @ActualSourceCount INT;

    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @NewSourceName = N'EmptySource',
            @TablesJson = @Empty, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%at least one selected table%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    SET @Message = N'';
    BEGIN TRY
        EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
            @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
            @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
            @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @NewSourceName = N'DupSource',
            @TablesJson = @Duplicate, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
            @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%duplicate column%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    SELECT @ActualSourceCount = COUNT(*) FROM meta.Source;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ActualSourceCount;
END;
GO
--[@tSQLt:NoTransaction]('SyncSourceTablesTests.Cleanup')
CREATE PROCEDURE SyncSourceTablesTests.[test a changed column keeps its previous definition in history]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'SourceCRM');
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'COMMON';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'SourceCRM', @SchemaName = N'dbo', @TableName = N'Customers',
        @ColumnName = N'Amount', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 1;
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'CRM' AND [ClientId] = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME'));
    DECLARE @Tables NVARCHAR (MAX) = N'[{"schemaName":"dbo","tableName":"Customers","landingScope":"COMMON","columns":[{"columnName":"Amount","dataType":"decimal(18,2)","isNullable":false,"ordinalPosition":1,"isPrimaryKey":false,"isSynchronized":true}]}]';
    DECLARE @ResultSourceId INT, @A INT, @B INT, @C INT, @D INT;

    WAITFOR DELAY '00:00:00.200';
    EXEC meta.SyncSourceTables @ConnectionId = @ConnectionId, @ExpectedConnectionName = N'CRM', @ExpectedDatabaseEngine = 'SQL Server',
        @ExpectedServerName = N'crm-sql01', @ExpectedPort = NULL, @ExpectedDatabaseName = N'CRM',
        @ExpectedAuthenticationMethod = 'Secret', @ExpectedLoginName = N'crm_reader', @ExpectedHasCredential = 0,
        @ExpectedRequiresEncryption = 1, @ExpectedAllowUntrustedCertificate = 0, @ExistingSourceId = @SourceId,
        @TablesJson = @Tables, @SourceId = @ResultSourceId OUTPUT, @TablesAdded = @A OUTPUT, @TablesUpdated = @B OUTPUT,
        @ColumnsAdded = @C OUTPUT, @ColumnsUpdated = @D OUTPUT;

    DECLARE @Previous NVARCHAR (128) = (SELECT TOP (1) [PreviousDataType] FROM meta.vSourceColumnHistory WHERE [ColumnName] = N'Amount' ORDER BY [ChangedAt] DESC);
    DECLARE @PreviousIsSynchronized BIT = (SELECT TOP (1) [PreviousIsSynchronized] FROM meta.vSourceColumnHistory WHERE [ColumnName] = N'Amount' ORDER BY [ChangedAt] DESC);
    EXEC tSQLt.AssertEqualsString @Expected = N'int', @Actual = @Previous;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @PreviousIsSynchronized;
END;
GO
