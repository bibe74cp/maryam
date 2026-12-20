-- Adds a web application user. Stores only the password hash supplied by the backend.
CREATE PROCEDURE [app].[AddUser]
    @Username     NVARCHAR (100),
    @PasswordHash VARCHAR (256),
    @UserId       INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);

    IF @Username IS NULL OR LEN(LTRIM(RTRIM(@Username))) = 0
    BEGIN
        SET @Message = N'Username ''' + ISNULL(@Username, N'') + N''' is not valid: it must not be blank.';
        THROW 52002, @Message, 1;
    END;

    IF @PasswordHash IS NULL OR LEN(LTRIM(RTRIM(@PasswordHash))) = 0
    BEGIN
        SET @Message = N'The password hash must not be blank.';
        THROW 52003, @Message, 1;
    END;

    BEGIN TRY
        INSERT INTO [app].[AppUser] ([Username], [PasswordHash])
        VALUES (@Username, @PasswordHash);

        SET @UserId = SCOPE_IDENTITY();
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

        IF ERROR_NUMBER() = 2627 AND @Error LIKE N'%UQ_AppUser_Username%'
        BEGIN
            SET @Message = N'Username ''' + @Username + N''' is already in use.';
            THROW 52001, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
