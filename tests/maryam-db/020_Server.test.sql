EXEC tSQLt.NewTestClass 'ServerTests';
GO
CREATE PROCEDURE ServerTests.[test a server is recorded for a client]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';

    DECLARE @Actual NVARCHAR (256) = (SELECT s.[ServerName] FROM cfg.Server AS s JOIN cfg.Client AS c ON c.ClientId = s.ClientId WHERE c.ClientCode = 'ACME');
    EXEC tSQLt.AssertEqualsString @Expected = N'acme-sql01', @Actual = @Actual;
END;
GO
CREATE PROCEDURE ServerTests.[test a client cannot have two servers]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client ''ACME'' already has a server recorded%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql02';
END;
GO
CREATE PROCEDURE ServerTests.[test a server shared between two clients is rejected and both clients are named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'shared-sql01';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%recorded for client ''ACME'' and cannot also be recorded for client ''GLOBEX''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddServer @ClientCode = 'GLOBEX', @ServerName = N'SHARED-SQL01';
END;
GO
CREATE PROCEDURE ServerTests.[test a server for an unknown client is rejected]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client ''NOBODY'' does not exist%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddServer @ClientCode = 'NOBODY', @ServerName = N'sql01';
END;
GO
