-- Removes the server of a client when the client has no databases or connections recorded.
CREATE PROCEDURE [cfg].[DeleteServer]
    @ClientId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ClientCode VARCHAR (30) = (SELECT [ClientCode] FROM [cfg].[Client] WHERE [ClientId] = @ClientId);
    DECLARE @ServerName NVARCHAR (256) = (SELECT [ServerName] FROM [cfg].[Server] WHERE [ClientId] = @ClientId);

    IF @ClientCode IS NULL OR @ServerName IS NULL
    BEGIN
        DECLARE @NotFound NVARCHAR (2048) = N'Server of client ''' + ISNULL(CAST(@ClientId AS NVARCHAR (20)), N'NULL') + N''' does not exist.';
        THROW 51902, @NotFound, 1;
    END;

    DECLARE @Databases NVARCHAR (2048) =
        (SELECT STRING_AGG([DatabaseName], N', ') WITHIN GROUP (ORDER BY [DatabaseName]) FROM [cfg].[ClientDatabase] WHERE [ClientId] = @ClientId);
    DECLARE @Connections NVARCHAR (2048) =
        (SELECT STRING_AGG([ConnectionName], N', ') WITHIN GROUP (ORDER BY [ConnectionName]) FROM [cfg].[Connection] WHERE [ClientId] = @ClientId);

    IF @Databases IS NOT NULL OR @Connections IS NOT NULL
    BEGIN
        DECLARE @Blocker NVARCHAR (2048);
        IF @Databases IS NOT NULL SET @Blocker = N'databases ''' + @Databases + N'''';
        IF @Connections IS NOT NULL SET @Blocker = ISNULL(@Blocker + N', ', N'') + N'connections ''' + @Connections + N'''';

        DECLARE @Refused NVARCHAR (2048) = N'Server ''' + @ServerName + N''' of client ''' + @ClientCode + N''' still has ' + @Blocker + N' recorded. Remove them before removing the server.';
        THROW 51061, @Refused, 1;
    END;

    BEGIN TRY
        DELETE FROM [cfg].[Server] WHERE [ClientId] = @ClientId;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() = 547
        BEGIN
            DECLARE @Message NVARCHAR (2048) = N'Server ''' + @ServerName + N''' of client ''' + @ClientCode + N''' is still referenced by other records and cannot be removed.';
            THROW 51061, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
