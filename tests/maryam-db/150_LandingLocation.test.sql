EXEC tSQLt.NewTestClass 'LandingLocationTests';
GO
-- ACME: server, common Landing and the three warehouses; source CRM with Customers (COMMON) and Orders (ENVIRONMENT).
CREATE PROCEDURE LandingLocationTests.[Setup]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Landing', @DatabaseRole = 'COMMON_LANDING';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_QA', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_PROD', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'PROD';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated';
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'COMMON';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders', @LandingScope = 'ENVIRONMENT';
END;
GO
CREATE PROCEDURE LandingLocationTests.[test a common table resolves to the same table in the common Landing for every environment]
AS
BEGIN
    CREATE TABLE #Location ([ServerName] NVARCHAR (256), [DatabaseName] NVARCHAR (128), [SchemaName] NVARCHAR (128), [TableName] NVARCHAR (400), [FullName] NVARCHAR (800));
    INSERT INTO #Location EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', N'Customers', 'DEV';
    INSERT INTO #Location EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', N'Customers', 'QA';
    INSERT INTO #Location EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', N'Customers', 'PROD';

    DECLARE @Distinct INT = (SELECT COUNT(DISTINCT [FullName]) FROM #Location);
    DECLARE @Actual NVARCHAR (800) = (SELECT DISTINCT [FullName] FROM #Location);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Distinct;
    EXEC tSQLt.AssertEqualsString @Expected = N'[Acme_Landing].[CRM].[dbo_Customers]', @Actual = @Actual;
END;
GO
CREATE PROCEDURE LandingLocationTests.[test an environment table resolves to the Landing schema of the environment warehouse]
AS
BEGIN
    CREATE TABLE #Location ([ServerName] NVARCHAR (256), [DatabaseName] NVARCHAR (128), [SchemaName] NVARCHAR (128), [TableName] NVARCHAR (400), [FullName] NVARCHAR (800));
    INSERT INTO #Location EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', N'Orders', 'QA';

    SELECT [ServerName], [DatabaseName], [SchemaName], [TableName] INTO #Actual FROM #Location;
    SELECT * INTO #Expected FROM (VALUES (N'acme-sql01', N'Acme_DWH_QA', N'Landing', N'CRM_dbo_Orders')) AS x ([ServerName], [DatabaseName], [SchemaName], [TableName]);

    EXEC tSQLt.AssertEqualsTable @Expected = '#Expected', @Actual = '#Actual';
END;
GO
CREATE PROCEDURE LandingLocationTests.[test an environment table lands in a different warehouse for each environment]
AS
BEGIN
    DECLARE @Databases INT = (SELECT COUNT(DISTINCT [LandingDatabase]) FROM meta.vLandingLocation WHERE [SourceTableName] = N'Orders');
    DECLARE @Tables INT = (SELECT COUNT(DISTINCT [LandingTable]) FROM meta.vLandingLocation WHERE [SourceTableName] = N'Orders');
    EXEC tSQLt.AssertEquals @Expected = 3, @Actual = @Databases;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Tables;
END;
GO
CREATE PROCEDURE LandingLocationTests.[test the environment code can be given in any case]
AS
BEGIN
    EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', N'Orders', 'qa';
END;
GO
CREATE PROCEDURE LandingLocationTests.[test a landing table name longer than 128 characters is reported, not truncated]
AS
BEGIN
    -- CRM_dbo_ is 8 characters, so a 121-character source table gives a 129-character landing table name.
    DECLARE @TooLong NVARCHAR (128) = REPLICATE(N'T', 121);
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = @TooLong, @LandingScope = 'ENVIRONMENT';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%has 129 characters; the maximum is 128%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', @TooLong, 'QA';
END;
GO
CREATE PROCEDURE LandingLocationTests.[test the longest allowed landing table name still resolves]
AS
BEGIN
    DECLARE @LongName NVARCHAR (128) = REPLICATE(N'T', 120);
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = @LongName, @LandingScope = 'ENVIRONMENT';

    CREATE TABLE #Location ([ServerName] NVARCHAR (256), [DatabaseName] NVARCHAR (128), [SchemaName] NVARCHAR (128), [TableName] NVARCHAR (400), [FullName] NVARCHAR (800));
    INSERT INTO #Location EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', @LongName, 'QA';

    DECLARE @Length INT = (SELECT LEN([TableName]) FROM #Location);
    EXEC tSQLt.AssertEquals @Expected = 128, @Actual = @Length;
END;
GO
CREATE PROCEDURE LandingLocationTests.[test an unknown environment is rejected and named]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Environment ''UAT'' is unknown%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', N'Orders', 'UAT';
END;
GO
CREATE PROCEDURE LandingLocationTests.[test an unknown table is rejected and named]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%has no table dbo.Nope%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC meta.ResolveLandingLocation 'ACME', N'CRM', N'dbo', N'Nope', 'QA';
END;
GO
CREATE PROCEDURE LandingLocationTests.[test a database that is not recorded is reported]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    EXEC cfg.AddServer @ClientCode = 'GLOBEX', @ServerName = N'globex-sql01';
    EXEC cfg.AddConnection @ClientCode = 'GLOBEX', @ConnectionName = N'ERP', @ServerName = N'erp', @AuthenticationMethod = 'Integrated';
    EXEC meta.AddSource @ClientCode = 'GLOBEX', @SourceName = N'ERP', @SourceType = 'SQL Server', @ConnectionName = N'ERP';
    EXEC meta.AddSourceTable @ClientCode = 'GLOBEX', @SourceName = N'ERP', @SchemaName = N'dbo', @TableName = N'Items', @LandingScope = 'COMMON';
    EXEC meta.AddSourceTable @ClientCode = 'GLOBEX', @SourceName = N'ERP', @SchemaName = N'dbo', @TableName = N'Stock', @LandingScope = 'ENVIRONMENT';

    DECLARE @Message NVARCHAR (2048) = N'';
    BEGIN TRY EXEC meta.ResolveLandingLocation 'GLOBEX', N'ERP', N'dbo', N'Items', 'QA'; END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%common Landing database of client ''GLOBEX'' is not recorded%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    SET @Message = N'';
    BEGIN TRY EXEC meta.ResolveLandingLocation 'GLOBEX', N'ERP', N'dbo', N'Stock', 'QA'; END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%warehouse database of environment QA of client ''GLOBEX'' is not recorded%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
