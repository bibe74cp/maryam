-- Removes every session whose expiry has passed. Called when signing in and when looking a session up.
CREATE PROCEDURE [app].[DeleteExpiredSessions]
AS
BEGIN
    SET NOCOUNT ON;

    DELETE FROM [app].[AppUserSession] WHERE [ExpiresAt] <= SYSUTCDATETIME();
END;
