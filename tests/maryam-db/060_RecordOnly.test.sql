EXEC tSQLt.NewTestClass 'RecordOnlyTests';
GO
CREATE PROCEDURE RecordOnlyTests.[test recording a server, databases and connections works for hosts that do not exist]
AS
BEGIN
    -- The test instance has no linked servers and the names below resolve to nothing: recording must still succeed.
    DECLARE @Linked INT = (SELECT COUNT(*) FROM sys.servers WHERE [is_linked] = 1);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Linked;

    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'does-not-exist.invalid';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'NoSuchLanding', @DatabaseRole = 'COMMON_LANDING';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'NoSuchDwhDev', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'Nowhere', @ServerName = N'does-not-exist.invalid',
        @DatabaseName = N'NoSuchDwhDev', @AuthenticationMethod = 'Integrated';

    DECLARE @Rows INT = (SELECT COUNT(*) FROM cfg.Server) + (SELECT COUNT(*) FROM cfg.ClientDatabase) + (SELECT COUNT(*) FROM cfg.Connection);
    EXEC tSQLt.AssertEquals @Expected = 4, @Actual = @Rows;
END;
GO
CREATE PROCEDURE RecordOnlyTests.[test no object of the Maryam database refers to another server or database]
AS
BEGIN
    DECLARE @External INT =
        (SELECT COUNT(*) FROM sys.sql_expression_dependencies
         WHERE [referenced_server_name] IS NOT NULL OR [referenced_database_name] IS NOT NULL);

    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @External;
END;
GO
