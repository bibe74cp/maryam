EXEC tSQLt.NewTestClass 'MetadataIsolationTests';
GO
CREATE PROCEDURE MetadataIsolationTests.[test two clients can each describe a source with the same name and keep their own definition]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'acme-crm', @AuthenticationMethod = 'Integrated';
    EXEC cfg.AddConnection @ClientCode = 'GLOBEX', @ConnectionName = N'CRM', @ServerName = N'globex-crm', @AuthenticationMethod = 'Integrated';

    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    EXEC meta.AddSource @ClientCode = 'GLOBEX', @SourceName = N'CRM', @SourceType = 'Salesforce', @ConnectionName = N'CRM';

    EXEC meta.AddSourceTable @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'COMMON';
    EXEC meta.AddSourceTable @ClientCode = 'GLOBEX', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'ENVIRONMENT';
    EXEC meta.AddSourceColumn @ClientCode = 'ACME', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers',
        @ColumnName = N'Id', @DataType = N'int', @IsNullable = 0, @OrdinalPosition = 1;
    EXEC meta.AddSourceColumn @ClientCode = 'GLOBEX', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers',
        @ColumnName = N'Id', @DataType = N'bigint', @IsNullable = 0, @OrdinalPosition = 1;

    -- Changing one client's definitions must not touch the other's.
    EXEC meta.UpdateSourceColumn @ClientCode = 'GLOBEX', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @ColumnName = N'Id', @DataType = N'uniqueidentifier';
    EXEC meta.UpdateSourceTable @ClientCode = 'GLOBEX', @SourceName = N'CRM', @SchemaName = N'dbo', @TableName = N'Customers', @LandingScope = 'COMMON';

    SELECT c.[ClientCode], s.[SourceType], t.[LandingScope], col.[DataType]
    INTO #Actual
    FROM meta.SourceColumn AS col
    JOIN meta.SourceTable AS t ON t.[SourceTableId] = col.[SourceTableId]
    JOIN meta.Source AS s ON s.[SourceId] = t.[SourceId]
    JOIN cfg.Client AS c ON c.[ClientId] = s.[ClientId];

    SELECT * INTO #Expected FROM (VALUES
        ('ACME',   'SQL Server', 'COMMON', N'int'),
        ('GLOBEX', 'Salesforce', 'COMMON', N'uniqueidentifier')
    ) AS x ([ClientCode], [SourceType], [LandingScope], [DataType]);

    EXEC tSQLt.AssertEqualsTable @Expected = '#Expected', @Actual = '#Actual';
END;
GO
CREATE PROCEDURE MetadataIsolationTests.[test a client cannot use another client's connection for a source]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    EXEC cfg.AddConnection @ClientCode = 'GLOBEX', @ConnectionName = N'GlobexOnly', @ServerName = N'globex-crm', @AuthenticationMethod = 'Integrated';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client ''ACME'' has no connection named ''GlobexOnly''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM', @SourceType = 'SQL Server', @ConnectionName = N'GlobexOnly';
END;
GO
