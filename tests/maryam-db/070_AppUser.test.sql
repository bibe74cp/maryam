EXEC tSQLt.NewTestClass 'AppUserTests';
GO
CREATE PROCEDURE AppUserTests.[test a username is unique regardless of letter case]
AS
BEGIN
    INSERT INTO app.AppUser ([Username], [PasswordHash]) VALUES (N'alice', N'$argon2id$v=19$m=19456,t=2,p=1$c2FsdA$aGFzaA');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%UQ_AppUser_Username%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO app.AppUser ([Username], [PasswordHash]) VALUES (N'ALICE', N'$argon2id$v=19$m=19456,t=2,p=1$c2FsdA$aGFzaA');
END;
GO
CREATE PROCEDURE AppUserTests.[test a blank username is rejected]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%CK_AppUser_Username_NotBlank%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO app.AppUser ([Username], [PasswordHash]) VALUES (N'   ', N'$argon2id$v=19$m=19456,t=2,p=1$c2FsdA$aGFzaA');
END;
GO
CREATE PROCEDURE AppUserTests.[test a new user is active and stamped with the creation time]
AS
BEGIN
    INSERT INTO app.AppUser ([Username], [PasswordHash]) VALUES (N'alice', N'$argon2id$v=19$m=19456,t=2,p=1$c2FsdA$aGFzaA');

    DECLARE @IsActive BIT = (SELECT [IsActive] FROM app.AppUser WHERE [Username] = N'alice');
    DECLARE @AgeSeconds INT = (SELECT ABS(DATEDIFF(SECOND, [CreatedAt], SYSUTCDATETIME())) FROM app.AppUser WHERE [Username] = N'alice');
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @IsActive;
    IF @AgeSeconds > 30 EXEC tSQLt.Fail 'The creation time should default to the current UTC time.';
END;
GO
CREATE PROCEDURE AppUserTests.[test a session needs an existing user]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%FK_AppUserSession_AppUser%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO app.AppUserSession ([TokenHash], [UserId], [ExpiresAt])
    VALUES (CAST(HASHBYTES('SHA2_256', 'token') AS BINARY (32)), 999, DATEADD(HOUR, 1, SYSUTCDATETIME()));
END;
GO
CREATE PROCEDURE AppUserTests.[test a session token hash is a primary key and cannot repeat]
AS
BEGIN
    INSERT INTO app.AppUser ([Username], [PasswordHash]) VALUES (N'alice', N'$argon2id$v=19$m=19456,t=2,p=1$c2FsdA$aGFzaA');
    DECLARE @UserId INT = (SELECT [UserId] FROM app.AppUser WHERE [Username] = N'alice');
    DECLARE @TokenHash BINARY (32) = CAST(HASHBYTES('SHA2_256', 'token') AS BINARY (32));
    INSERT INTO app.AppUserSession ([TokenHash], [UserId], [ExpiresAt]) VALUES (@TokenHash, @UserId, DATEADD(HOUR, 1, SYSUTCDATETIME()));

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%PK_AppUserSession%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO app.AppUserSession ([TokenHash], [UserId], [ExpiresAt]) VALUES (@TokenHash, @UserId, DATEADD(HOUR, 2, SYSUTCDATETIME()));
END;
GO
