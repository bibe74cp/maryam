-- Removes one session, signing the user out. Removing a session that is already gone changes nothing.
CREATE PROCEDURE [app].[DeleteSession]
    @TokenHash BINARY (32)
AS
BEGIN
    SET NOCOUNT ON;

    DELETE FROM [app].[AppUserSession] WHERE [TokenHash] = @TokenHash;
END;
