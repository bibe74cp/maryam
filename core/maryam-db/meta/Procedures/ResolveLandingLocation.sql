-- Resolves where a source table lands in an environment and returns one row: server, database, schema, table and
-- the quoted three-part name. Fails with an error that names the problem when the table, the environment or the
-- needed database is not recorded, or when the landing table name would be longer than SQL Server allows.
CREATE PROCEDURE [meta].[ResolveLandingLocation]
    @ClientCode      VARCHAR (30),
    @SourceName      NVARCHAR (100),
    @SchemaName      NVARCHAR (128),
    @TableName       NVARCHAR (128),
    @EnvironmentCode VARCHAR (4)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);

    IF NOT EXISTS (SELECT 1 FROM [cfg].[Environment] WHERE [EnvironmentCode] = @EnvironmentCode)
    BEGIN
        SET @Message = N'Environment ''' + ISNULL(@EnvironmentCode, N'NULL') + N''' is unknown. Use DEV, QA or PROD.';
        THROW 51071, @Message, 1;
    END;

    DECLARE @Scope VARCHAR (11), @Server NVARCHAR (256), @Database NVARCHAR (128), @Schema NVARCHAR (128), @Table NVARCHAR (400), @TooLong BIT;

    SELECT @Scope = [LandingScope], @Server = [ServerName], @Database = [LandingDatabase], @Schema = [LandingSchema], @Table = [LandingTable], @TooLong = [IsNameTooLong]
    FROM [meta].[vLandingLocation]
    WHERE [ClientCode] = @ClientCode AND [SourceName] = @SourceName AND [SourceSchemaName] = @SchemaName
      AND [SourceTableName] = @TableName AND [EnvironmentCode] = @EnvironmentCode;

    IF @Scope IS NULL
    BEGIN
        SET @Message = N'Source ''' + @SourceName + N''' of client ''' + @ClientCode + N''' has no table ' + @SchemaName + N'.' + @TableName + N'.';
        THROW 51070, @Message, 1;
    END;

    IF @Database IS NULL
    BEGIN
        SET @Message = CASE WHEN @Scope = 'COMMON'
            THEN N'The common Landing database of client ''' + @ClientCode + N''' is not recorded.'
            ELSE N'The warehouse database of environment ' + UPPER(@EnvironmentCode) + N' of client ''' + @ClientCode + N''' is not recorded.' END;
        THROW 51072, @Message, 1;
    END;

    IF @TooLong = 1
    BEGIN
        SET @Message = N'The landing table name ''' + @Table + N''' has ' + CONVERT(NVARCHAR (11), LEN(@Table)) + N' characters; the maximum is 128.';
        THROW 51073, @Message, 1;
    END;

    SELECT
        @Server   AS [ServerName],
        @Database AS [DatabaseName],
        @Schema   AS [SchemaName],
        @Table    AS [TableName],
        QUOTENAME(@Database) + N'.' + QUOTENAME(@Schema) + N'.' + QUOTENAME(@Table) AS [FullName];
END;
