-- Adds a client. Rejects a duplicate or malformed client code with an error that names the code.
CREATE PROCEDURE [cfg].[AddClient]
    @ClientCode  VARCHAR (30),
    @DisplayName NVARCHAR (100),
    @ClientId    INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);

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
        INSERT INTO [cfg].[Client] ([ClientCode], [DisplayName])
        VALUES (@ClientCode, @DisplayName);

        SET @ClientId = SCOPE_IDENTITY();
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
