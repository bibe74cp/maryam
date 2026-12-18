EXEC tSQLt.NewTestClass 'MetadataProcedureTests';
GO
CREATE PROCEDURE MetadataProcedureTests.[Setup]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'Shop', @ServerName = N'shop-pg01', @AuthenticationMethod = 'Integrated';
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test a source, a table and columns are described through the procedures]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'COMMON';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers',
        @ColumnName = N'CustomerId', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 1, @IsKey = 1;
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers',
        @ColumnName = N'Name', @DataType = N'nvarchar(100)', @IsNullable = 1, @OrdinalPosition = 2;

    DECLARE @Actual NVARCHAR (200) = (SELECT STRING_AGG(CONCAT(col.[ColumnName], N':', col.[IsKey]), ',') WITHIN GROUP (ORDER BY col.[OrdinalPosition])
                                      FROM meta.SourceColumn AS col);
    EXEC tSQLt.AssertEqualsString @Expected = N'CustomerId:1,Name:0', @Actual = @Actual;
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test an unknown client or connection is rejected and named]
AS
BEGIN
    DECLARE @Message NVARCHAR (2048) = N'';
    BEGIN TRY
        EXEC meta.AddSource @ClientCode = 'NOBODY', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%Client ''NOBODY'' does not exist%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    SET @Message = N'';
    BEGIN TRY
        EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'Missing';
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%Client ''ACME'' has no connection named ''Missing''%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test an unsupported source type is rejected, named and changes nothing]
AS
BEGIN
    DECLARE @Message NVARCHAR (2048) = N'';
    BEGIN TRY
        EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'Legacy', @SourceType = 'Oracle', @ConnectionName = N'CRM';
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;

    IF @Message NOT LIKE N'%Source type ''Oracle'' is not supported%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;
    DECLARE @Count INT = (SELECT COUNT(*) FROM meta.Source);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Count;
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test a duplicate source name is rejected and named]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client ''ACME'' already has a source named ''CRM''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'PostgreSQL', @ConnectionName = N'Shop';
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test a table under an undefined source is rejected and the source is named]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client ''ACME'' has no source named ''Ghost''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'Ghost', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'COMMON';
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test a table without a landing scope is rejected and changes nothing]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';

    DECLARE @Message NVARCHAR (2048) = N'';
    BEGIN TRY
        EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = NULL;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;

    IF @Message NOT LIKE N'%Landing scope ''NULL'' of table dbo.Customers is not valid. Use COMMON or ENVIRONMENT%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;
    DECLARE @Count INT = (SELECT COUNT(*) FROM meta.SourceTable);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Count;
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test a duplicate table is rejected and named]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'COMMON';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%already has the table dbo.Customers%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'ENVIRONMENT';
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test a duplicate column is rejected, names column and table, and changes nothing]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'COMMON';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers',
        @ColumnName = N'Name', @DataType = N'nvarchar(100)', @IsNullable = 1, @OrdinalPosition = 1;

    DECLARE @Message NVARCHAR (2048) = N'';
    BEGIN TRY
        EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers',
            @ColumnName = N'Name', @DataType = N'nvarchar(50)', @IsNullable = 1, @OrdinalPosition = 2;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;

    IF @Message NOT LIKE N'%Table dbo.Customers already has a column named ''Name''%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;
    DECLARE @Count INT = (SELECT COUNT(*) FROM meta.SourceColumn);
    DECLARE @Type NVARCHAR (128) = (SELECT [DataType] FROM meta.SourceColumn WHERE [ColumnName] = N'Name');
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Count;
    EXEC tSQLt.AssertEqualsString @Expected = N'nvarchar(100)', @Actual = @Type;
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test a nullable key column and a duplicate position are rejected and named]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'COMMON';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers',
        @ColumnName = N'A', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 1;

    DECLARE @Message NVARCHAR (2048) = N'';
    BEGIN TRY
        EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers',
            @ColumnName = N'Id', @DataType = N'int', @IsNullable = 1, @OrdinalPosition = 2, @IsKey = 1;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%Column ''Id'' of table dbo.Customers is part of the key and cannot be nullable%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;

    SET @Message = N'';
    BEGIN TRY
        EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers',
            @ColumnName = N'B', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 1;
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;
    IF @Message NOT LIKE N'%Table dbo.Customers already has a column at position 1%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test changing a column through the procedure updates the metadata and keeps what is not given]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders', @LandingScope = 'ENVIRONMENT';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders',
        @ColumnName = N'Amount', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 3;

    EXEC meta.UpdateSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders',
        @ColumnName = N'Amount', @DataType = N'decimal(18,2)';

    DECLARE @Actual NVARCHAR (200) = (SELECT CONCAT([DataType], N':', [IsNullable], N':', [OrdinalPosition]) FROM meta.SourceColumn WHERE [ColumnName] = N'Amount');
    EXEC tSQLt.AssertEqualsString @Expected = N'decimal(18,2):0:3', @Actual = @Actual;
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test changing a column that does not exist is rejected and named]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders', @LandingScope = 'ENVIRONMENT';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%has no column named ''Nope''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC meta.UpdateSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders', @ColumnName = N'Nope', @DataType = N'int';
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test changing the landing scope and the source through the procedures]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders', @LandingScope = 'ENVIRONMENT';

    EXEC meta.UpdateSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders', @LandingScope = 'COMMON';
    EXEC meta.UpdateSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'PostgreSQL', @ConnectionName = N'Shop';

    DECLARE @Scope VARCHAR (11) = (SELECT [LandingScope] FROM meta.SourceTable WHERE [TableName] = N'Orders');
    DECLARE @Type VARCHAR (20) = (SELECT [SourceType] FROM meta.Source WHERE [SourceName] = N'CRM');
    DECLARE @Connection NVARCHAR (100) = (SELECT c.[ConnectionName] FROM meta.Source AS s JOIN cfg.Connection AS c ON c.[ConnectionId] = s.[ConnectionId]);
    EXEC tSQLt.AssertEqualsString @Expected = 'COMMON', @Actual = @Scope;
    EXEC tSQLt.AssertEqualsString @Expected = 'PostgreSQL', @Actual = @Type;
    EXEC tSQLt.AssertEqualsString @Expected = N'Shop', @Actual = @Connection;
END;
GO
CREATE PROCEDURE MetadataProcedureTests.[test an invalid landing scope update is rejected and the scope is kept]
AS
BEGIN
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders', @LandingScope = 'ENVIRONMENT';

    DECLARE @Message NVARCHAR (2048) = N'';
    BEGIN TRY
        EXEC meta.UpdateSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Orders', @LandingScope = 'EVERYWHERE';
    END TRY
    BEGIN CATCH SET @Message = ERROR_MESSAGE(); END CATCH;

    IF @Message NOT LIKE N'%Landing scope ''EVERYWHERE'' of table dbo.Orders is not valid%' EXEC tSQLt.Fail 'Unexpected message: ', @Message;
    DECLARE @Scope VARCHAR (11) = (SELECT [LandingScope] FROM meta.SourceTable WHERE [TableName] = N'Orders');
    EXEC tSQLt.AssertEqualsString @Expected = 'ENVIRONMENT', @Actual = @Scope;
END;
GO
