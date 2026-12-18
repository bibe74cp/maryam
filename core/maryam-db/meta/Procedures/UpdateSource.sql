-- Changes the type and/or the connection of an existing source. A parameter left NULL keeps the current value.
CREATE PROCEDURE [meta].[UpdateSource]
    @ClientCode     VARCHAR (30),
    @SourceName     NVARCHAR (100),
    @SourceType     VARCHAR (20) = NULL,
    @ConnectionName NVARCHAR (100) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @ClientId INT = (SELECT [ClientId] FROM [cfg].[Client] WHERE [ClientCode] = @ClientCode);
    DECLARE @SourceId INT = (SELECT [SourceId] FROM [meta].[Source] WHERE [ClientId] = @ClientId AND [SourceName] = @SourceName);

    IF @SourceId IS NULL
    BEGIN
        SET @Message = N'Client ''' + @ClientCode + N''' has no source named ''' + @SourceName + N'''.';
        THROW 51044, @Message, 1;
    END;

    DECLARE @ConnectionId INT = NULL;
    IF @ConnectionName IS NOT NULL
    BEGIN
        SET @ConnectionId = (SELECT [ConnectionId] FROM [cfg].[Connection] WHERE [ClientId] = @ClientId AND [ConnectionName] = @ConnectionName);
        IF @ConnectionId IS NULL
        BEGIN
            SET @Message = N'Client ''' + @ClientCode + N''' has no connection named ''' + @ConnectionName + N'''.';
            THROW 51041, @Message, 1;
        END;
    END;

    BEGIN TRY
        UPDATE [meta].[Source]
        SET [SourceType] = ISNULL(@SourceType, [SourceType]),
            [ConnectionId] = ISNULL(@ConnectionId, [ConnectionId])
        WHERE [SourceId] = @SourceId;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() = 547 AND ERROR_MESSAGE() LIKE N'%CK_Source_SourceType%'
        BEGIN
            SET @Message = N'Source type ''' + @SourceType + N''' is not supported. Use SQL Server, PostgreSQL, MongoDB, Azure or Salesforce.';
            THROW 51042, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
