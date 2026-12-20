EXEC tSQLt.NewTestClass 'DatabaseTests';
GO
CREATE PROCEDURE DatabaseTests.[test adding a database returns the identifier of the row it created]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @DatabaseId INT;

    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV', @DatabaseId = @DatabaseId OUTPUT;

    DECLARE @Actual NVARCHAR (128) = (SELECT [DatabaseName] FROM cfg.ClientDatabase WHERE [DatabaseId] = @DatabaseId);
    EXEC tSQLt.AssertEqualsString @Expected = N'Acme_DWH_DEV', @Actual = @Actual;
END;
GO
CREATE PROCEDURE DatabaseTests.[test the environments are exactly DEV, QA and PROD]
AS
BEGIN
    DECLARE @Actual NVARCHAR (100) = (SELECT STRING_AGG([EnvironmentCode], ',') WITHIN GROUP (ORDER BY [SortOrder]) FROM cfg.Environment);
    EXEC tSQLt.AssertEqualsString @Expected = N'DEV,QA,PROD', @Actual = @Actual;
END;
GO
CREATE PROCEDURE DatabaseTests.[test no other environment can be added]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%CK_Environment_EnvironmentCode%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO cfg.Environment ([EnvironmentCode], [EnvironmentName], [SortOrder]) VALUES ('UAT', N'User acceptance', 4);
END;
GO
CREATE PROCEDURE DatabaseTests.[test an unknown environment is rejected and named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Environment ''UAT'' is unknown%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_UAT', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'UAT';
END;
GO
CREATE PROCEDURE DatabaseTests.[test an unknown environment is rejected when inserted directly]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%FK_ClientDatabase_Environment%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO cfg.ClientDatabase ([ClientId], [DatabaseName], [DatabaseRole], [EnvironmentCode]) VALUES (@ClientId, N'Acme_UAT', 'WAREHOUSE', 'UAT');
END;
GO
CREATE PROCEDURE DatabaseTests.[test each environment gets its own warehouse database and the client one common Landing]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';

    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Landing', @DatabaseRole = 'COMMON_LANDING';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_QA', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'qa';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_PROD', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'PROD';

    DECLARE @Actual NVARCHAR (200) = (SELECT STRING_AGG([EnvironmentCode] + N'=' + [DatabaseName], ',') WITHIN GROUP (ORDER BY [DatabaseId])
                                      FROM cfg.ClientDatabase WHERE [EnvironmentCode] IS NOT NULL);
    EXEC tSQLt.AssertEqualsString @Expected = N'DEV=Acme_DWH_DEV,QA=Acme_DWH_QA,PROD=Acme_DWH_PROD', @Actual = @Actual;
END;
GO
CREATE PROCEDURE DatabaseTests.[test a second warehouse database for an environment is rejected]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_QA', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Environment QA of client ''ACME'' already has the warehouse database ''Acme_DWH_QA''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_QA2', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';
END;
GO
CREATE PROCEDURE DatabaseTests.[test the same database for two environments is rejected and both environments are named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%already recorded as the warehouse of environment DEV%cannot also be recorded as the warehouse of environment QA%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';
END;
GO
CREATE PROCEDURE DatabaseTests.[test a second common Landing database is rejected]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Landing', @DatabaseRole = 'COMMON_LANDING';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client ''ACME'' already has a common Landing database%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Landing2', @DatabaseRole = 'COMMON_LANDING';
END;
GO
CREATE PROCEDURE DatabaseTests.[test the common Landing cannot be tied to an environment]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%shared by all environments and cannot be given an environment%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Landing', @DatabaseRole = 'COMMON_LANDING', @EnvironmentCode = 'DEV';
END;
GO
CREATE PROCEDURE DatabaseTests.[test a warehouse database needs an environment]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Environment ''NULL'' is unknown%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH', @DatabaseRole = 'WAREHOUSE';
END;
GO
CREATE PROCEDURE DatabaseTests.[test a database for a client without a server is rejected and the client is named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client ''ACME'' has no server recorded%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
END;
GO
CREATE PROCEDURE DatabaseTests.[test a database cannot be inserted for a client without a server]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%FK_ClientDatabase_Server%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO cfg.ClientDatabase ([ClientId], [DatabaseName], [DatabaseRole], [EnvironmentCode]) VALUES (@ClientId, N'Acme_DWH_DEV', 'WAREHOUSE', 'DEV');
END;
GO
CREATE PROCEDURE DatabaseTests.[test a name already used on the server is rejected and the database and server are named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Shared', @DatabaseRole = 'COMMON_LANDING';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Database ''Acme_Shared'' on server ''acme-sql01'' is already recorded as the common Landing database%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'ACME_SHARED', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
END;
GO
CREATE PROCEDURE DatabaseTests.[test two clients can use the same database name on their own servers]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddServer @ClientCode = 'GLOBEX', @ServerName = N'globex-sql01';

    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
    EXEC cfg.AddDatabase @ClientCode = 'GLOBEX', @DatabaseName = N'DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';

    DECLARE @Actual INT = (SELECT COUNT(*) FROM cfg.ClientDatabase);
    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @Actual;
END;
GO
