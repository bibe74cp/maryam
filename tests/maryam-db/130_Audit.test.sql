EXEC tSQLt.NewTestClass 'AuditTests';
GO
-- Temporal history needs the change to happen in a later transaction than the insert, so these tests run
-- outside the usual rolled-back transaction and clean up after themselves.
CREATE PROCEDURE AuditTests.[Cleanup]
AS
BEGIN
    DELETE FROM meta.SourceColumn;
    DELETE FROM meta.SourceTable;
    DELETE FROM meta.Source;
    DELETE FROM cfg.Connection;
    DELETE FROM cfg.Client;
END;
GO
--[@tSQLt:NoTransaction]('AuditTests.Cleanup')
CREATE PROCEDURE AuditTests.[test changing a column data type keeps the previous definition with the time and the user]
AS
BEGIN
    EXEC AuditTests.Cleanup;

    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ClientId] = @ClientId);
    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId]) VALUES (@ClientId, N'CRM', 'SQL Server', @ConnectionId);
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'CRM');
    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope]) VALUES (@SourceId, N'dbo', N'Customers', 'COMMON');
    DECLARE @TableId INT = (SELECT [SourceTableId] FROM meta.SourceTable WHERE [TableName] = N'Customers');
    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition]) VALUES (@TableId, N'Amount', N'int', 0, 1);

    DECLARE @Before DATETIME2 = SYSUTCDATETIME();
    WAITFOR DELAY '00:00:00.200';
    UPDATE meta.SourceColumn SET [DataType] = N'decimal(18,2)', [ModifiedBy] = N'someone-else' WHERE [ColumnName] = N'Amount';

    -- Two versions: the original and the changed one, the latter telling what it replaced, when, and by whom.
    DECLARE @Versions INT = (SELECT COUNT(*) FROM meta.vSourceColumnHistory WHERE [ColumnName] = N'Amount');
    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @Versions;

    DECLARE @Previous NVARCHAR (128), @Current NVARCHAR (128), @ChangedAt DATETIME2, @ChangedBy SYSNAME;
    SELECT @Current = [DataType], @Previous = [PreviousDataType], @ChangedAt = [ChangedAt], @ChangedBy = [ChangedBy]
    FROM meta.vSourceColumnHistory WHERE [ColumnName] = N'Amount' AND [SupersededAt] = '9999-12-31 23:59:59.9999999';

    EXEC tSQLt.AssertEqualsString @Expected = N'int', @Actual = @Previous;
    EXEC tSQLt.AssertEqualsString @Expected = N'decimal(18,2)', @Actual = @Current;
    IF @ChangedAt < @Before
        EXEC tSQLt.Fail 'The change time should be after the insert.';
    DECLARE @Me SYSNAME = SUSER_SNAME();
    EXEC tSQLt.AssertEqualsString @Expected = @Me, @Actual = @ChangedBy;
END;
GO
--[@tSQLt:NoTransaction]('AuditTests.Cleanup')
CREATE PROCEDURE AuditTests.[test a changed landing scope is kept in the history of the table]
AS
BEGIN
    EXEC AuditTests.Cleanup;

    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ClientId] = @ClientId);
    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId]) VALUES (@ClientId, N'CRM', 'SQL Server', @ConnectionId);
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'CRM');
    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope]) VALUES (@SourceId, N'dbo', N'Orders', 'ENVIRONMENT');

    WAITFOR DELAY '00:00:00.200';
    UPDATE meta.SourceTable SET [LandingScope] = 'COMMON' WHERE [TableName] = N'Orders';

    DECLARE @Old VARCHAR (11) = (SELECT TOP (1) [LandingScope] FROM meta.SourceTable FOR SYSTEM_TIME ALL WHERE [TableName] = N'Orders' ORDER BY [ValidFrom] ASC);
    DECLARE @New VARCHAR (11) = (SELECT [LandingScope] FROM meta.SourceTable WHERE [TableName] = N'Orders');
    EXEC tSQLt.AssertEqualsString @Expected = 'ENVIRONMENT', @Actual = @Old;
    EXEC tSQLt.AssertEqualsString @Expected = 'COMMON', @Actual = @New;
END;
GO
