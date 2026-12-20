-- Removes a recorded connection when no source uses it; otherwise refuses and names the sources.
CREATE PROCEDURE [cfg].[DeleteConnection]
    @ConnectionId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ClientId INT = (SELECT [ClientId] FROM [cfg].[Connection] WHERE [ConnectionId] = @ConnectionId);

    IF @ClientId IS NULL
    BEGIN
        DECLARE @NotFound NVARCHAR (2048) = N'Connection ''' + ISNULL(CAST(@ConnectionId AS NVARCHAR (20)), N'NULL') + N''' does not exist.';
        THROW 51904, @NotFound, 1;
    END;

    DECLARE @ConnectionName NVARCHAR (100) = (SELECT [ConnectionName] FROM [cfg].[Connection] WHERE [ConnectionId] = @ConnectionId);
    DECLARE @ClientCode VARCHAR (30) = (SELECT [ClientCode] FROM [cfg].[Client] WHERE [ClientId] = @ClientId);
    DECLARE @Sources NVARCHAR (2048) =
        (SELECT STRING_AGG([SourceName], N', ') WITHIN GROUP (ORDER BY [SourceName]) FROM [meta].[Source] WHERE [ConnectionId] = @ConnectionId);

    IF @Sources IS NOT NULL
    BEGIN
        DECLARE @Message NVARCHAR (2048) = N'Connection ''' + @ConnectionName + N''' of client ''' + @ClientCode
            + N''' is still used by sources ''' + @Sources + N'''. Change or remove them before removing the connection.';
        THROW 51062, @Message, 1;
    END;

    BEGIN TRY
        DELETE FROM [cfg].[Connection] WHERE [ConnectionId] = @ConnectionId;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() = 547
        BEGIN
            DECLARE @Refused NVARCHAR (2048) = N'Connection ''' + @ConnectionName + N''' of client ''' + @ClientCode
                + N''' is still used by a source and cannot be removed.';
            THROW 51062, @Refused, 1;
        END;

        THROW;
    END CATCH;
END;
