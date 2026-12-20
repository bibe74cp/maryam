-- Looks up a session by the hash of its token. Expired sessions and sessions of inactive users are not returned.
CREATE PROCEDURE [app].[GetSession]
    @TokenHash BINARY (32)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT s.[UserId], u.[Username], s.[CreatedAt], s.[ExpiresAt]
    FROM [app].[AppUserSession] AS s
    JOIN [app].[AppUser] AS u ON u.[UserId] = s.[UserId]
    WHERE s.[TokenHash] = @TokenHash
      AND u.[IsActive] = 1
      AND s.[ExpiresAt] > SYSUTCDATETIME();
END;
