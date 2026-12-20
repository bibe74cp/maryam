EXEC tSQLt.NewTestClass 'AppUserProcedureTests';
GO
CREATE PROCEDURE AppUserProcedureTests.[test a user is created and can be found for sign-in]
AS
BEGIN
    DECLARE @UserId INT;
    EXEC app.AddUser @Username = N'alice', @PasswordHash = N'$argon2id$hash-one', @UserId = @UserId OUTPUT;

    DECLARE @Found INT = (SELECT COUNT(*) FROM app.AppUser WHERE [UserId] = @UserId AND [Username] = N'alice');
    DECLARE @Hash NVARCHAR (256) = (SELECT [PasswordHash] FROM app.AppUser WHERE [UserId] = @UserId);
    DECLARE @SignIn INT = (SELECT COUNT(*) FROM app.AppUser WHERE [UserId] = @UserId AND [Username] = N'alice' AND [PasswordHash] = N'$argon2id$hash-one' AND [IsActive] = 1);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Found;
    EXEC tSQLt.AssertEqualsString @Expected = N'$argon2id$hash-one', @Actual = @Hash;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @SignIn;

    CREATE TABLE #SignIn ([UserId] INT, [Username] NVARCHAR (100), [PasswordHash] VARCHAR (256), [IsActive] BIT);
    INSERT INTO #SignIn EXEC app.GetUserForSignIn @Username = N'ALICE';
    DECLARE @Returned INT = (SELECT COUNT(*) FROM #SignIn WHERE [UserId] = @UserId);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Returned;
END;
GO
CREATE PROCEDURE AppUserProcedureTests.[test a duplicate username in different letter case is rejected and named]
AS
BEGIN
    EXEC app.AddUser @Username = N'alice', @PasswordHash = N'$argon2id$hash-one';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Username ''ALICE'' is already in use%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC app.AddUser @Username = N'ALICE', @PasswordHash = N'$argon2id$hash-two';
END;
GO
CREATE PROCEDURE AppUserProcedureTests.[test changing the password removes the user's sessions]
AS
BEGIN
    DECLARE @UserId INT;
    EXEC app.AddUser @Username = N'alice', @PasswordHash = N'$argon2id$hash-one', @UserId = @UserId OUTPUT;
    DECLARE @TokenHash BINARY (32) = CAST(HASHBYTES('SHA2_256', 'token-1') AS BINARY (32));
    DECLARE @ExpiresAt DATETIME2 = DATEADD(HOUR, 1, SYSUTCDATETIME());
    EXEC app.CreateSession @TokenHash = @TokenHash, @UserId = @UserId, @ExpiresAt = @ExpiresAt;

    EXEC app.SetUserPassword @Username = N'alice', @PasswordHash = N'$argon2id$hash-two';

    DECLARE @Sessions INT = (SELECT COUNT(*) FROM app.AppUserSession WHERE [UserId] = @UserId);
    DECLARE @Hash NVARCHAR (256) = (SELECT [PasswordHash] FROM app.AppUser WHERE [UserId] = @UserId);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Sessions;
    EXEC tSQLt.AssertEqualsString @Expected = N'$argon2id$hash-two', @Actual = @Hash;
END;
GO
CREATE PROCEDURE AppUserProcedureTests.[test disabling a user removes sessions and refuses sign-in]
AS
BEGIN
    DECLARE @UserId INT;
    EXEC app.AddUser @Username = N'alice', @PasswordHash = N'$argon2id$hash-one', @UserId = @UserId OUTPUT;
    DECLARE @TokenHash BINARY (32) = CAST(HASHBYTES('SHA2_256', 'token-1') AS BINARY (32));
    DECLARE @ExpiresAt DATETIME2 = DATEADD(HOUR, 1, SYSUTCDATETIME());
    EXEC app.CreateSession @TokenHash = @TokenHash, @UserId = @UserId, @ExpiresAt = @ExpiresAt;

    EXEC app.SetUserActive @Username = N'alice', @IsActive = 0;

    DECLARE @Sessions INT = (SELECT COUNT(*) FROM app.AppUserSession WHERE [UserId] = @UserId);
    DECLARE @Active BIT = (SELECT [IsActive] FROM app.AppUser WHERE [UserId] = @UserId);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Sessions;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Active;

    CREATE TABLE #SignIn ([UserId] INT, [Username] NVARCHAR (100), [PasswordHash] VARCHAR (256), [IsActive] BIT);
    INSERT INTO #SignIn EXEC app.GetUserForSignIn @Username = N'alice';
    DECLARE @Returned INT = (SELECT COUNT(*) FROM #SignIn);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Returned;

    EXEC app.SetUserActive @Username = N'alice', @IsActive = 1;
    DELETE FROM #SignIn;
    INSERT INTO #SignIn EXEC app.GetUserForSignIn @Username = N'alice';
    SET @Returned = (SELECT COUNT(*) FROM #SignIn);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Returned;
END;
GO
CREATE PROCEDURE AppUserProcedureTests.[test unknown users are rejected when changing password or state]
AS
BEGIN
    DECLARE @Rejected INT = 0;
    BEGIN TRY
        EXEC app.SetUserPassword @Username = N'nobody', @PasswordHash = N'$argon2id$hash';
    END TRY
    BEGIN CATCH
        IF ERROR_MESSAGE() NOT LIKE N'%User ''nobody'' does not exist%' EXEC tSQLt.Fail 'Expected the unknown user to be named.';
        SET @Rejected += 1;
    END CATCH;
    BEGIN TRY
        EXEC app.SetUserActive @Username = N'nobody', @IsActive = 1;
    END TRY
    BEGIN CATCH
        IF ERROR_MESSAGE() NOT LIKE N'%User ''nobody'' does not exist%' EXEC tSQLt.Fail 'Expected the unknown user to be named.';
        SET @Rejected += 1;
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @Rejected;
END;
GO
CREATE PROCEDURE AppUserProcedureTests.[test session lookup honours expiry and active state]
AS
BEGIN
    DECLARE @UserId INT;
    EXEC app.AddUser @Username = N'alice', @PasswordHash = N'$argon2id$hash-one', @UserId = @UserId OUTPUT;
    DECLARE @ValidHash BINARY (32) = CAST(HASHBYTES('SHA2_256', 'valid-token') AS BINARY (32));
    DECLARE @ExpiredHash BINARY (32) = CAST(HASHBYTES('SHA2_256', 'expired-token') AS BINARY (32));
    DECLARE @ValidExpiry DATETIME2 = DATEADD(HOUR, 1, SYSUTCDATETIME());
    DECLARE @ExpiredExpiry DATETIME2 = DATEADD(SECOND, -1, SYSUTCDATETIME());
    EXEC app.CreateSession @TokenHash = @ValidHash, @UserId = @UserId, @ExpiresAt = @ValidExpiry;
    EXEC app.CreateSession @TokenHash = @ExpiredHash, @UserId = @UserId, @ExpiresAt = @ExpiredExpiry;

    CREATE TABLE #Sessions ([UserId] INT, [Username] NVARCHAR (100), [CreatedAt] DATETIME2, [ExpiresAt] DATETIME2);
    INSERT INTO #Sessions EXEC app.GetSession @TokenHash = @ValidHash;
    DECLARE @ValidRows INT = (SELECT COUNT(*) FROM #Sessions);
    DELETE FROM #Sessions;
    INSERT INTO #Sessions EXEC app.GetSession @TokenHash = @ExpiredHash;
    DECLARE @ExpiredRows INT = (SELECT COUNT(*) FROM #Sessions);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @ValidRows;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ExpiredRows;

    UPDATE app.AppUser SET [IsActive] = 0 WHERE [UserId] = @UserId;
    DELETE FROM #Sessions;
    INSERT INTO #Sessions EXEC app.GetSession @TokenHash = @ValidHash;
    DECLARE @InactiveRows INT = (SELECT COUNT(*) FROM #Sessions);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @InactiveRows;
END;
GO
CREATE PROCEDURE AppUserProcedureTests.[test deleting a session signs out only that session]
AS
BEGIN
    DECLARE @UserId INT;
    EXEC app.AddUser @Username = N'alice', @PasswordHash = N'$argon2id$hash-one', @UserId = @UserId OUTPUT;
    DECLARE @FirstHash BINARY (32) = CAST(HASHBYTES('SHA2_256', 'first-token') AS BINARY (32));
    DECLARE @SecondHash BINARY (32) = CAST(HASHBYTES('SHA2_256', 'second-token') AS BINARY (32));
    DECLARE @ExpiresAt DATETIME2 = DATEADD(HOUR, 1, SYSUTCDATETIME());
    EXEC app.CreateSession @TokenHash = @FirstHash, @UserId = @UserId, @ExpiresAt = @ExpiresAt;
    EXEC app.CreateSession @TokenHash = @SecondHash, @UserId = @UserId, @ExpiresAt = @ExpiresAt;

    EXEC app.DeleteSession @TokenHash = @FirstHash;

    DECLARE @Remaining INT = (SELECT COUNT(*) FROM app.AppUserSession WHERE [UserId] = @UserId);
    CREATE TABLE #Sessions ([UserId] INT, [Username] NVARCHAR (100), [CreatedAt] DATETIME2, [ExpiresAt] DATETIME2);
    INSERT INTO #Sessions EXEC app.GetSession @TokenHash = @SecondHash;
    DECLARE @SecondFound INT = (SELECT COUNT(*) FROM #Sessions);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Remaining;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @SecondFound;
END;
GO
CREATE PROCEDURE AppUserProcedureTests.[test expired sessions can be deleted]
AS
BEGIN
    DECLARE @UserId INT;
    EXEC app.AddUser @Username = N'alice', @PasswordHash = N'$argon2id$hash-one', @UserId = @UserId OUTPUT;
    DECLARE @ExpiredHash BINARY (32) = CAST(HASHBYTES('SHA2_256', 'expired-token') AS BINARY (32));
    DECLARE @ValidHash BINARY (32) = CAST(HASHBYTES('SHA2_256', 'valid-token') AS BINARY (32));
    DECLARE @ExpiredExpiry DATETIME2 = DATEADD(SECOND, -1, SYSUTCDATETIME());
    DECLARE @ValidExpiry DATETIME2 = DATEADD(HOUR, 1, SYSUTCDATETIME());
    EXEC app.CreateSession @TokenHash = @ExpiredHash, @UserId = @UserId, @ExpiresAt = @ExpiredExpiry;
    EXEC app.CreateSession @TokenHash = @ValidHash, @UserId = @UserId, @ExpiresAt = @ValidExpiry;

    EXEC app.DeleteExpiredSessions;

    DECLARE @Remaining INT = (SELECT COUNT(*) FROM app.AppUserSession WHERE [UserId] = @UserId);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Remaining;
END;
GO
CREATE PROCEDURE AppUserProcedureTests.[test session creation refuses an inactive user]
AS
BEGIN
    DECLARE @UserId INT;
    EXEC app.AddUser @Username = N'alice', @PasswordHash = N'$argon2id$hash-one', @UserId = @UserId OUTPUT;
    EXEC app.SetUserActive @Username = N'alice', @IsActive = 0;

    DECLARE @TokenHash BINARY (32) = CAST(HASHBYTES('SHA2_256', 'token') AS BINARY (32));
    DECLARE @ExpiresAt DATETIME2 = DATEADD(HOUR, 1, SYSUTCDATETIME());
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%does not exist or is not active%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC app.CreateSession @TokenHash = @TokenHash, @UserId = @UserId, @ExpiresAt = @ExpiresAt;
END;
GO
