-- Renames the server of a client. The connections of the same client move to the new name in the same
-- transaction, because they describe that server, and the moved connections become untested.
CREATE PROCEDURE [cfg].[UpdateServer]
    @ClientId   INT,
    @ServerName NVARCHAR (256)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @ClientCode VARCHAR (30) = (SELECT [ClientCode] FROM [cfg].[Client] WHERE [ClientId] = @ClientId);
    DECLARE @CurrentName NVARCHAR (256) = (SELECT [ServerName] FROM [cfg].[Server] WHERE [ClientId] = @ClientId);

    IF @ClientCode IS NULL OR @CurrentName IS NULL
    BEGIN
        SET @Message = N'Server of client ''' + ISNULL(CAST(@ClientId AS NVARCHAR (20)), N'NULL') + N''' does not exist.';
        THROW 51902, @Message, 1;
    END;

    IF @ServerName IS NULL OR LEN(LTRIM(RTRIM(@ServerName))) = 0
    BEGIN
        SET @Message = N'Server name ''' + ISNULL(@ServerName, N'') + N''' is not valid: it must not be blank.';
        THROW 51013, @Message, 1;
    END;

    -- A transaction of its own, or a savepoint when the caller already opened one (a test, or a larger script),
    -- so a rejected rename never leaves the server and its connections with different names.
    DECLARE @OwnTransaction BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTransaction = 1
            BEGIN TRANSACTION;
        ELSE
            SAVE TRANSACTION UpdateServer;

        UPDATE [cfg].[Server]
        SET [ServerName] = @ServerName
        WHERE [ClientId] = @ClientId;

        -- A connection that moves to another server name no longer matches its latest test: it becomes untested.
        UPDATE [cfg].[Connection]
        SET [ServerName] = @ServerName,
            [LastTestedTs] = CASE WHEN [ServerName] = @ServerName COLLATE Latin1_General_BIN2 THEN [LastTestedTs] END,
            [LastTestStatus] = CASE WHEN [ServerName] = @ServerName COLLATE Latin1_General_BIN2 THEN [LastTestStatus] END,
            [LastTestFailureCategory] = CASE WHEN [ServerName] = @ServerName COLLATE Latin1_General_BIN2 THEN [LastTestFailureCategory] END,
            [LastTestMessage] = CASE WHEN [ServerName] = @ServerName COLLATE Latin1_General_BIN2 THEN [LastTestMessage] END
        WHERE [ClientId] = @ClientId;

        IF @OwnTransaction = 1
            COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @OwnTransaction = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1
            ROLLBACK TRANSACTION UpdateServer;

        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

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
