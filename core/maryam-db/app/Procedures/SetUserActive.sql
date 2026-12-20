-- Enables or disables an existing user. Disabling signs the user out everywhere.
CREATE PROCEDURE [app].[SetUserActive]
    @Username NVARCHAR (100),
    @IsActive BIT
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

    IF @IsActive IS NULL
    BEGIN
        SET @Message = N'Active flag ''NULL'' is not valid: use 1 for active or 0 for inactive.';
        THROW 52007, @Message, 1;
    END;

    BEGIN TRANSACTION;
    UPDATE [app].[AppUser]
    SET [IsActive] = @IsActive
    WHERE [UserId] = @UserId;

    IF @IsActive = 0
        DELETE FROM [app].[AppUserSession] WHERE [UserId] = @UserId;
    COMMIT TRANSACTION;
END;
