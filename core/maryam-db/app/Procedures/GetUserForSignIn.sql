-- Returns the active user with the given username so the backend can verify the password.
-- An unknown or inactive user returns no row.
CREATE PROCEDURE [app].[GetUserForSignIn]
    @Username NVARCHAR (100)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT [UserId], [Username], [PasswordHash], [IsActive]
    FROM [app].[AppUser]
    WHERE [Username] = @Username AND [IsActive] = 1;
END;
