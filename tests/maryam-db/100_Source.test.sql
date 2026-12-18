EXEC tSQLt.NewTestClass 'SourceTests';
GO
-- Two clients, each with a connection, are set up for most tests.
CREATE PROCEDURE SourceTests.[Setup]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated';
    EXEC cfg.AddConnection @ClientCode = 'GLOBEX', @ConnectionName = N'CRM', @ServerName = N'globex-crm', @AuthenticationMethod = 'Integrated';
END;
GO
CREATE PROCEDURE SourceTests.[test a source with a supported type and a connection is stored]
AS
BEGIN
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ClientId] = @ClientId);

    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId]) VALUES (@ClientId, N'CRM', 'SQL Server', @ConnectionId);

    DECLARE @Actual VARCHAR (20) = (SELECT [SourceType] FROM meta.Source WHERE [ClientId] = @ClientId AND [SourceName] = N'CRM');
    EXEC tSQLt.AssertEqualsString @Expected = 'SQL Server', @Actual = @Actual;
END;
GO
CREATE PROCEDURE SourceTests.[test every supported source type is accepted]
AS
BEGIN
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ClientId] = @ClientId);

    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId])
    VALUES (@ClientId, N'A', 'SQL Server', @ConnectionId), (@ClientId, N'B', 'PostgreSQL', @ConnectionId), (@ClientId, N'C', 'MongoDB', @ConnectionId),
           (@ClientId, N'D', 'Azure', @ConnectionId), (@ClientId, N'E', 'Salesforce', @ConnectionId);

    DECLARE @Actual INT = (SELECT COUNT(*) FROM meta.Source);
    EXEC tSQLt.AssertEquals @Expected = 5, @Actual = @Actual;
END;
GO
CREATE PROCEDURE SourceTests.[test an unsupported source type is rejected]
AS
BEGIN
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ClientId] = @ClientId);

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%CK_Source_SourceType%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId]) VALUES (@ClientId, N'Legacy', 'Oracle', @ConnectionId);
END;
GO
CREATE PROCEDURE SourceTests.[test a duplicate source name for the same client is rejected]
AS
BEGIN
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ClientId] = @ClientId);
    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId]) VALUES (@ClientId, N'CRM', 'SQL Server', @ConnectionId);

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%UQ_Source_Client_SourceName%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId]) VALUES (@ClientId, N'crm', 'PostgreSQL', @ConnectionId);
END;
GO
CREATE PROCEDURE SourceTests.[test a source needs a connection of its own client]
AS
BEGIN
    DECLARE @Acme INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @GlobexConnection INT = (SELECT c.[ConnectionId] FROM cfg.Connection AS c JOIN cfg.Client AS k ON k.[ClientId] = c.[ClientId] WHERE k.[ClientCode] = 'GLOBEX');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%FK_Source_Connection%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId]) VALUES (@Acme, N'CRM', 'SQL Server', @GlobexConnection);
END;
GO
CREATE PROCEDURE SourceTests.[test a source needs a connection]
AS
BEGIN
    DECLARE @Acme INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%ConnectionId%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId]) VALUES (@Acme, N'CRM', 'SQL Server', NULL);
END;
GO
