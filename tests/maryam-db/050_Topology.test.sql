EXEC tSQLt.NewTestClass 'TopologyTests';
GO
CREATE PROCEDURE TopologyTests.[test the topology of a complete client lists its three environments]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Landing', @DatabaseRole = 'COMMON_LANDING';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_QA', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_PROD', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'PROD';

    SELECT [ClientCode], [EnvironmentCode], [ServerName], [WarehouseDatabase], [CommonLandingDatabase], [EnvironmentLandingSchema]
    INTO #Actual
    FROM cfg.vTopology ORDER BY [EnvironmentCode];

    SELECT * INTO #Expected FROM (VALUES
        ('ACME', 'DEV',  N'acme-sql01', N'Acme_DWH_DEV',  N'Acme_Landing', N'Landing'),
        ('ACME', 'PROD', N'acme-sql01', N'Acme_DWH_PROD', N'Acme_Landing', N'Landing'),
        ('ACME', 'QA',   N'acme-sql01', N'Acme_DWH_QA',   N'Acme_Landing', N'Landing')
    ) AS x ([ClientCode], [EnvironmentCode], [ServerName], [WarehouseDatabase], [CommonLandingDatabase], [EnvironmentLandingSchema]);

    EXEC tSQLt.AssertEqualsTable @Expected = '#Expected', @Actual = '#Actual';
END;
GO
CREATE PROCEDURE TopologyTests.[test the three environments share the one common Landing and differ in warehouse]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Landing', @DatabaseRole = 'COMMON_LANDING';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_QA', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_PROD', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'PROD';

    DECLARE @Landings INT = (SELECT COUNT(DISTINCT [CommonLandingDatabase]) FROM cfg.vTopology);
    DECLARE @Warehouses INT = (SELECT COUNT(DISTINCT [WarehouseDatabase]) FROM cfg.vTopology);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Landings;
    EXEC tSQLt.AssertEquals @Expected = 3, @Actual = @Warehouses;
END;
GO
CREATE PROCEDURE TopologyTests.[test an incomplete client still lists three environments with missing databases empty]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';

    DECLARE @Rows INT = (SELECT COUNT(*) FROM cfg.vTopology);
    DECLARE @Missing INT = (SELECT COUNT(*) FROM cfg.vTopology WHERE [WarehouseDatabase] IS NULL);
    DECLARE @NoLanding INT = (SELECT COUNT(*) FROM cfg.vTopology WHERE [CommonLandingDatabase] IS NULL);
    EXEC tSQLt.AssertEquals @Expected = 3, @Actual = @Rows;
    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @Missing;
    EXEC tSQLt.AssertEquals @Expected = 3, @Actual = @NoLanding;
END;
GO
CREATE PROCEDURE TopologyTests.[test clients do not see each other's databases]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddServer @ClientCode = 'GLOBEX', @ServerName = N'globex-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Landing', @DatabaseRole = 'COMMON_LANDING';
    EXEC cfg.AddDatabase @ClientCode = 'GLOBEX', @DatabaseName = N'Globex_Landing', @DatabaseRole = 'COMMON_LANDING';

    DECLARE @Actual NVARCHAR (128) = (SELECT DISTINCT [CommonLandingDatabase] FROM cfg.vTopology WHERE [ClientCode] = 'GLOBEX');
    EXEC tSQLt.AssertEqualsString @Expected = N'Globex_Landing', @Actual = @Actual;
END;
GO
