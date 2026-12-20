-- Records the server of a client. Only the Maryam database changes; nothing is done on the server itself.
CREATE PROCEDURE [cfg].[AddServer]
    @ClientCode VARCHAR (30),
    @ServerName NVARCHAR (256)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ClientId INT = (SELECT [ClientId] FROM [cfg].[Client] WHERE [ClientCode] = @ClientCode);
    DECLARE @Message NVARCHAR (2048);

    IF @ClientId IS NULL
    BEGIN
        SET @Message = N'Client ''' + @ClientCode + N''' does not exist.';
        THROW 51010, @Message, 1;
    END;

    IF @ServerName IS NULL OR LEN(LTRIM(RTRIM(@ServerName))) = 0
    BEGIN
        SET @Message = N'Server name ''' + ISNULL(@ServerName, N'') + N''' is not valid: it must not be blank.';
        THROW 51013, @Message, 1;
    END;

    BEGIN TRY
        INSERT INTO [cfg].[Server] ([ClientId], [ServerName]) VALUES (@ClientId, @ServerName);
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

        IF ERROR_NUMBER() = 2627 AND @Error LIKE N'%PK_Server%'
        BEGIN
            SET @Message = N'Client ''' + @ClientCode + N''' already has a server recorded.';
            THROW 51011, @Message, 1;
        END;

        IF ERROR_NUMBER() = 2627 AND @Error LIKE N'%UQ_Server_ServerName%'
        BEGIN
            DECLARE @Owner VARCHAR (30) =
                (SELECT c.[ClientCode] FROM [cfg].[Server] AS s JOIN [cfg].[Client] AS c ON c.[ClientId] = s.[ClientId] WHERE s.[ServerName] = @ServerName);
            SET @Message = N'Server ''' + @ServerName + N''' is already recorded for client ''' + @Owner
                + N''' and cannot also be recorded for client ''' + @ClientCode + N'''.';
            THROW 51012, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
