EXEC tSQLt.NewTestClass 'SourceColumnTests';
GO
CREATE PROCEDURE SourceColumnTests.[Setup]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ClientId] = @ClientId);
    INSERT INTO meta.Source ([ClientId], [SourceName], [SourceType], [ConnectionId]) VALUES (@ClientId, N'CRM', 'SQL Server', @ConnectionId);
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'CRM');
    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope]) VALUES (@SourceId, N'dbo', N'Customers', 'COMMON');
END;
GO
CREATE PROCEDURE SourceColumnTests.[test the columns of a table store key and synchronization flags independently]
AS
BEGIN
    DECLARE @TableId INT = (SELECT [SourceTableId] FROM meta.SourceTable WHERE [TableName] = N'Customers');

    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition], [IsKey], [IsSynchronized])
    VALUES (@TableId, N'CustomerId', N'int', 0, 1, 1, 1), (@TableId, N'Name', N'nvarchar(100)', 1, 2, 0, 0);

    DECLARE @Actual NVARCHAR (200) = (SELECT STRING_AGG(CONCAT([ColumnName], N':', [DataType], N':', [IsNullable], N':', [OrdinalPosition], N':', [IsKey], N':', [IsSynchronized]), ',')
                                      WITHIN GROUP (ORDER BY [OrdinalPosition]) FROM meta.SourceColumn);
    EXEC tSQLt.AssertEqualsString @Expected = N'CustomerId:int:0:1:1:1,Name:nvarchar(100):1:2:0:0', @Actual = @Actual;
END;
GO
CREATE PROCEDURE SourceColumnTests.[test a duplicate column name in a table is rejected]
AS
BEGIN
    DECLARE @TableId INT = (SELECT [SourceTableId] FROM meta.SourceTable WHERE [TableName] = N'Customers');
    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition]) VALUES (@TableId, N'Name', N'nvarchar(100)', 1, 1);

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%UQ_SourceColumn_Table_ColumnName%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition]) VALUES (@TableId, N'NAME', N'nvarchar(50)', 1, 2);
END;
GO
CREATE PROCEDURE SourceColumnTests.[test two columns cannot share a position]
AS
BEGIN
    DECLARE @TableId INT = (SELECT [SourceTableId] FROM meta.SourceTable WHERE [TableName] = N'Customers');
    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition]) VALUES (@TableId, N'A', N'int', 0, 1);

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%UQ_SourceColumn_Table_OrdinalPosition%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition]) VALUES (@TableId, N'B', N'int', 0, 1);
END;
GO
CREATE PROCEDURE SourceColumnTests.[test the same column name is fine in another table]
AS
BEGIN
    DECLARE @SourceId INT = (SELECT [SourceId] FROM meta.Source WHERE [SourceName] = N'CRM');
    INSERT INTO meta.SourceTable ([SourceId], [SchemaName], [TableName], [LandingScope]) VALUES (@SourceId, N'dbo', N'Orders', 'ENVIRONMENT');
    DECLARE @T1 INT = (SELECT [SourceTableId] FROM meta.SourceTable WHERE [TableName] = N'Customers');
    DECLARE @T2 INT = (SELECT [SourceTableId] FROM meta.SourceTable WHERE [TableName] = N'Orders');

    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition]) VALUES (@T1, N'Id', N'int', 0, 1), (@T2, N'Id', N'int', 0, 1);

    DECLARE @Actual INT = (SELECT COUNT(*) FROM meta.SourceColumn);
    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @Actual;
END;
GO
CREATE PROCEDURE SourceColumnTests.[test a column of an undefined table is rejected]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%FK_SourceColumn_SourceTable%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition]) VALUES (-1, N'Id', N'int', 0, 1);
END;
GO
CREATE PROCEDURE SourceColumnTests.[test a key column cannot be nullable]
AS
BEGIN
    DECLARE @TableId INT = (SELECT [SourceTableId] FROM meta.SourceTable WHERE [TableName] = N'Customers');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%CK_SourceColumn_Key_NotNullable%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition], [IsKey]) VALUES (@TableId, N'Id', N'int', 1, 1, 1);
END;
GO
CREATE PROCEDURE SourceColumnTests.[test the position must be positive]
AS
BEGIN
    DECLARE @TableId INT = (SELECT [SourceTableId] FROM meta.SourceTable WHERE [TableName] = N'Customers');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%CK_SourceColumn_OrdinalPosition%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition]) VALUES (@TableId, N'Id', N'int', 0, 0);
END;
GO
CREATE PROCEDURE SourceColumnTests.[test synchronization flag backfill enables keys without overwriting other choices]
AS
BEGIN
    DECLARE @TableId INT = (SELECT [SourceTableId] FROM meta.SourceTable WHERE [TableName] = N'Customers');
    INSERT INTO meta.SourceColumn ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition], [IsKey], [IsSynchronized])
    VALUES (@TableId, N'LegacyKey', N'int', 0, 1, 1, 0), (@TableId, N'LegacyValue', N'int', 1, 2, 0, 0), (@TableId, N'ChosenValue', N'int', 1, 3, 0, 1);

    UPDATE meta.SourceColumn
    SET [IsSynchronized] = 1
    WHERE [IsKey] = 1 AND [IsSynchronized] = 0;

    DECLARE @Actual NVARCHAR (100) = (SELECT STRING_AGG(CONCAT([ColumnName], N':', [IsSynchronized]), ',')
                                     WITHIN GROUP (ORDER BY [OrdinalPosition])
                                     FROM meta.SourceColumn);
    EXEC tSQLt.AssertEqualsString @Expected = N'LegacyKey:1,LegacyValue:0,ChosenValue:1', @Actual = @Actual;
END;
GO
