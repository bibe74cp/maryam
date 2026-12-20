-- Records a session for an active user. The token itself is never passed here, only its SHA-256 hash.
CREATE PROCEDURE [app].[CreateSession]
    @TokenHash BINARY (32),
    @UserId    INT,
    @ExpiresAt DATETIME2
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);

    IF NOT EXISTS (SELECT 1 FROM [app].[AppUser] WHERE [UserId] = @UserId AND [IsActive] = 1)
    BEGIN
        SET @Message = N'User ''' + ISNULL(CAST(@UserId AS NVARCHAR (20)), N'NULL') + N''' does not exist or is not active.';
        THROW 52005, @Message, 1;
    END;

    BEGIN TRY
        INSERT INTO [app].[AppUserSession] ([TokenHash], [UserId], [ExpiresAt])
        VALUES (@TokenHash, @UserId, @ExpiresAt);
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() = 2627 AND ERROR_MESSAGE() LIKE N'%PK_AppUserSession%'
        BEGIN
            SET @Message = N'The session is already recorded.';
            THROW 52006, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
