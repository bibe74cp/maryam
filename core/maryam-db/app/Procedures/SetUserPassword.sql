-- Changes the password hash of an existing user and signs the user out everywhere.
CREATE PROCEDURE [app].[SetUserPassword]
    @Username     NVARCHAR (100),
    @PasswordHash VARCHAR (256)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @UserId INT = (SELECT [UserId] FROM [app].[AppUser] WHERE [Username] = @Username);

    IF @UserId IS NULL
    BEGIN
        SET @Message = N'User ''' + ISNULL(@Username, N'NULL') + N''' does not exist.';
        THROW 52004, @Message, 1;
    END;

    IF @PasswordHash IS NULL OR LEN(LTRIM(RTRIM(@PasswordHash))) = 0
    BEGIN
        SET @Message = N'The password hash must not be blank.';
        THROW 52003, @Message, 1;
    END;

    BEGIN TRANSACTION;
    UPDATE [app].[AppUser]
    SET [PasswordHash] = @PasswordHash
    WHERE [UserId] = @UserId;

    DELETE FROM [app].[AppUserSession] WHERE [UserId] = @UserId;
    COMMIT TRANSACTION;
END;
