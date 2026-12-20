-- Removes a client that nothing else references. Refuses, naming what still references it, while the client
-- has a server, databases, connections or sources.
CREATE PROCEDURE [cfg].[DeleteClient]
    @ClientId INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ClientCode VARCHAR (30) = (SELECT [ClientCode] FROM [cfg].[Client] WHERE [ClientId] = @ClientId);

    IF @ClientCode IS NULL
    BEGIN
        DECLARE @NotFound NVARCHAR (2048) = N'Client ''' + ISNULL(CAST(@ClientId AS NVARCHAR (20)), N'NULL') + N''' does not exist.';
        THROW 51901, @NotFound, 1;
    END;

    DECLARE @ServerName NVARCHAR (256) = (SELECT [ServerName] FROM [cfg].[Server] WHERE [ClientId] = @ClientId);
    DECLARE @Databases NVARCHAR (2048) =
        (SELECT STRING_AGG([DatabaseName], N', ') WITHIN GROUP (ORDER BY [DatabaseName]) FROM [cfg].[ClientDatabase] WHERE [ClientId] = @ClientId);
    DECLARE @Connections NVARCHAR (2048) =
        (SELECT STRING_AGG([ConnectionName], N', ') WITHIN GROUP (ORDER BY [ConnectionName]) FROM [cfg].[Connection] WHERE [ClientId] = @ClientId);
    DECLARE @Sources NVARCHAR (2048) =
        (SELECT STRING_AGG([SourceName], N', ') WITHIN GROUP (ORDER BY [SourceName]) FROM [meta].[Source] WHERE [ClientId] = @ClientId);

    IF @ServerName IS NULL AND @Databases IS NULL AND @Connections IS NULL AND @Sources IS NULL
    BEGIN
        BEGIN TRY
            DELETE FROM [cfg].[Client] WHERE [ClientId] = @ClientId;
        END TRY
        BEGIN CATCH
            DECLARE @Message NVARCHAR (2048);

            IF ERROR_NUMBER() = 547
            BEGIN
                SET @Message = N'Client ''' + @ClientCode + N''' is still referenced by other records and cannot be removed.';
                THROW 51060, @Message, 1;
            END;

            THROW;
        END CATCH;
        RETURN;
    END;

    DECLARE @Blocker NVARCHAR (2048);
    IF @ServerName IS NOT NULL SET @Blocker = N'the server ''' + @ServerName + N'''';
    IF @Databases IS NOT NULL SET @Blocker = ISNULL(@Blocker + N', ', N'') + N'databases ''' + @Databases + N'''';
    IF @Connections IS NOT NULL SET @Blocker = ISNULL(@Blocker + N', ', N'') + N'connections ''' + @Connections + N'''';
    IF @Sources IS NOT NULL SET @Blocker = ISNULL(@Blocker + N', ', N'') + N'sources ''' + @Sources + N'''';

    SET @Message = N'Client ''' + @ClientCode + N''' still has ' + @Blocker + N' recorded. Remove them before removing the client.';
    THROW 51060, @Message, 1;
END;
