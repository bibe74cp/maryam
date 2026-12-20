-- Changes the code and display name of a recorded client. The client keeps its identifier.
CREATE PROCEDURE [cfg].[UpdateClient]
    @ClientId    INT,
    @ClientCode  VARCHAR (30),
    @DisplayName NVARCHAR (100)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);

    IF NOT EXISTS (SELECT 1 FROM [cfg].[Client] WHERE [ClientId] = @ClientId)
    BEGIN
        SET @Message = N'Client ''' + ISNULL(CAST(@ClientId AS NVARCHAR (20)), N'NULL') + N''' does not exist.';
        THROW 51901, @Message, 1;
    END;

    IF @ClientCode IS NULL OR LEN(LTRIM(RTRIM(@ClientCode))) = 0
    BEGIN
        SET @Message = N'Client code ''' + ISNULL(@ClientCode, N'') + N''' is not valid: use only letters, digits and underscore, starting with a letter or underscore.';
        THROW 51002, @Message, 1;
    END;

    IF @DisplayName IS NULL OR LEN(LTRIM(RTRIM(@DisplayName))) = 0
    BEGIN
        SET @Message = N'Display name ''' + ISNULL(@DisplayName, N'') + N''' is not valid: it must not be blank.';
        THROW 51003, @Message, 1;
    END;

    BEGIN TRY
        UPDATE [cfg].[Client]
        SET [ClientCode] = @ClientCode,
            [DisplayName] = @DisplayName
        WHERE [ClientId] = @ClientId;
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

        IF ERROR_NUMBER() = 2627 AND @Error LIKE N'%UQ_Client_ClientCode%'
        BEGIN
            SET @Message = N'Client code ''' + @ClientCode + N''' is already in use.';
            THROW 51001, @Message, 1;
        END;

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_Client_ClientCode_Format%'
        BEGIN
            SET @Message = N'Client code ''' + @ClientCode + N''' is not valid: use only letters, digits and underscore, starting with a letter or underscore.';
            THROW 51002, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
