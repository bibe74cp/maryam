-- Adds a table of a source. LandingScope is COMMON (shared production copy in the common Landing database)
-- or ENVIRONMENT (own table in the Landing schema of each environment).
CREATE PROCEDURE [meta].[AddSourceTable]
    @ClientCode    VARCHAR (30),
    @SourceName    NVARCHAR (100),
    @SchemaName    NVARCHAR (128),
    @TableName     NVARCHAR (128),
    @LandingScope  VARCHAR (11),
    @SourceTableId INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @SourceId INT =
        (SELECT s.[SourceId] FROM [meta].[Source] AS s INNER JOIN [cfg].[Client] AS c ON c.[ClientId] = s.[ClientId]
         WHERE c.[ClientCode] = @ClientCode AND s.[SourceName] = @SourceName);

    IF @SourceId IS NULL
    BEGIN
        SET @Message = N'Client ''' + @ClientCode + N''' has no source named ''' + @SourceName + N'''.';
        THROW 51050, @Message, 1;
    END;

    BEGIN TRY
        INSERT INTO [meta].[SourceTable] ([SourceId], [SchemaName], [TableName], [LandingScope])
        VALUES (@SourceId, @SchemaName, @TableName, @LandingScope);

        SET @SourceTableId = SCOPE_IDENTITY();
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

        IF (ERROR_NUMBER() = 515 AND @Error LIKE N'%LandingScope%') OR (ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_SourceTable_LandingScope%')
        BEGIN
            SET @Message = N'Landing scope ''' + ISNULL(@LandingScope, N'NULL') + N''' of table ' + @SchemaName + N'.' + @TableName
                + N' is not valid. Use COMMON or ENVIRONMENT.';
            THROW 51051, @Message, 1;
        END;

        IF ERROR_NUMBER() = 2627 AND @Error LIKE N'%UQ_SourceTable_Source_Schema_Table%'
        BEGIN
            SET @Message = N'Source ''' + @SourceName + N''' of client ''' + @ClientCode + N''' already has the table ' + @SchemaName + N'.' + @TableName + N'.';
            THROW 51052, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
