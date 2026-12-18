-- Changes where a source table lands.
CREATE PROCEDURE [meta].[UpdateSourceTable]
    @ClientCode   VARCHAR (30),
    @SourceName   NVARCHAR (100),
    @SchemaName   NVARCHAR (128),
    @TableName    NVARCHAR (128),
    @LandingScope VARCHAR (11)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @SourceTableId INT =
        (SELECT t.[SourceTableId]
         FROM [meta].[SourceTable] AS t
         INNER JOIN [meta].[Source] AS s ON s.[SourceId] = t.[SourceId]
         INNER JOIN [cfg].[Client] AS c ON c.[ClientId] = s.[ClientId]
         WHERE c.[ClientCode] = @ClientCode AND s.[SourceName] = @SourceName AND t.[SchemaName] = @SchemaName AND t.[TableName] = @TableName);

    IF @SourceTableId IS NULL
    BEGIN
        SET @Message = N'Source ''' + @SourceName + N''' of client ''' + @ClientCode + N''' has no table ' + @SchemaName + N'.' + @TableName + N'.';
        THROW 51053, @Message, 1;
    END;

    BEGIN TRY
        UPDATE [meta].[SourceTable] SET [LandingScope] = @LandingScope WHERE [SourceTableId] = @SourceTableId;
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

        IF (ERROR_NUMBER() = 515 AND @Error LIKE N'%LandingScope%') OR (ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_SourceTable_LandingScope%')
        BEGIN
            SET @Message = N'Landing scope ''' + ISNULL(@LandingScope, N'NULL') + N''' of table ' + @SchemaName + N'.' + @TableName
                + N' is not valid. Use COMMON or ENVIRONMENT.';
            THROW 51051, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
