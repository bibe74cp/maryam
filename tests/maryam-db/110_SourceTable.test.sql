EXEC tSQLt.NewTestClass 'SourceTableTests';
GO
CREATE PROCEDURE SourceTableTests.[Setup]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ClientId] = @ClientId);
    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId]) VALUES (@ClientId, N'CRM', 'SQL Server', @ConnectionId);
END;
GO
CREATE PROCEDURE SourceTableTests.[test tables of a source are stored with their landing scope]
AS
BEGIN
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'CRM');

    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope])
    VALUES (@SourceId, N'dbo', N'Customers', 'COMMON'), (@SourceId, N'dbo', N'Orders', 'ENVIRONMENT');

    DECLARE @Actual NVARCHAR (200) = (SELECT STRING_AGG([TableName] + N'=' + [LandingScope], ',') WITHIN GROUP (ORDER BY [TableName]) FROM meta.SourceTable);
    EXEC tSQLt.AssertEqualsString @Expected = N'Customers=COMMON,Orders=ENVIRONMENT', @Actual = @Actual;
END;
GO
CREATE PROCEDURE SourceTableTests.[test a table under an undefined source is rejected]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%FK_SourceTable_Source%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope]) VALUES (-1, N'dbo', N'Customers', 'COMMON');
END;
GO
CREATE PROCEDURE SourceTableTests.[test a table without a landing scope is rejected]
AS
BEGIN
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'CRM');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%LandingScope%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope]) VALUES (@SourceId, N'dbo', N'Customers', NULL);
END;
GO
CREATE PROCEDURE SourceTableTests.[test an unknown landing scope is rejected]
AS
BEGIN
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'CRM');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%CK_SourceTable_LandingScope%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope]) VALUES (@SourceId, N'dbo', N'Customers', 'BOTH');
END;
GO
CREATE PROCEDURE SourceTableTests.[test the same table twice in a source is rejected but the same name in another schema is fine]
AS
BEGIN
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'CRM');
    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope]) VALUES (@SourceId, N'dbo', N'Customers', 'COMMON');
    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope]) VALUES (@SourceId, N'sales', N'Customers', 'COMMON');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%UQ_SourceTable_Source_Schema_Table%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope]) VALUES (@SourceId, N'dbo', N'CUSTOMERS', 'ENVIRONMENT');
END;
GO
