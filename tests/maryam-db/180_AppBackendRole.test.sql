EXEC tSQLt.NewTestClass 'AppBackendRoleTests';
GO
-- Each test runs as a login-less user that is a member of app_backend, the role of the web backend's database user.
CREATE PROCEDURE AppBackendRoleTests.[test the role can read configuration and metadata tables]
AS
BEGIN
    CREATE USER [BackendProbe] WITHOUT LOGIN;
    ALTER ROLE [app_backend] ADD MEMBER [BackendProbe];

    DECLARE @CanReadCfg INT, @CanReadMeta INT;
    EXECUTE AS USER = 'BackendProbe';
    SET @CanReadCfg = HAS_PERMS_BY_NAME('cfg.Client', 'OBJECT', 'SELECT');
    SET @CanReadMeta = HAS_PERMS_BY_NAME('meta.Source', 'OBJECT', 'SELECT');
    REVERT;

    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @CanReadCfg;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @CanReadMeta;
END;
GO
CREATE PROCEDURE AppBackendRoleTests.[test the role can run procedures of every schema]
AS
BEGIN
    CREATE USER [BackendProbe] WITHOUT LOGIN;
    ALTER ROLE [app_backend] ADD MEMBER [BackendProbe];

    DECLARE @App INT, @Cfg INT, @Meta INT;
    EXECUTE AS USER = 'BackendProbe';
    SET @App = HAS_PERMS_BY_NAME('app.GetSession', 'OBJECT', 'EXECUTE');
    SET @Cfg = HAS_PERMS_BY_NAME('cfg.AddClient', 'OBJECT', 'EXECUTE');
    SET @Meta = HAS_PERMS_BY_NAME('meta.AddSource', 'OBJECT', 'EXECUTE');
    REVERT;

    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @App;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Cfg;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Meta;
END;
GO
CREATE PROCEDURE AppBackendRoleTests.[test the role cannot write tables or read user and session tables]
AS
BEGIN
    CREATE USER [BackendProbe] WITHOUT LOGIN;
    ALTER ROLE [app_backend] ADD MEMBER [BackendProbe];

    DECLARE @Insert INT, @Update INT, @Delete INT, @ReadUsers INT, @ReadSessions INT, @CreateTable INT;
    EXECUTE AS USER = 'BackendProbe';
    SET @Insert = HAS_PERMS_BY_NAME('cfg.Client', 'OBJECT', 'INSERT');
    SET @Update = HAS_PERMS_BY_NAME('cfg.Client', 'OBJECT', 'UPDATE');
    SET @Delete = HAS_PERMS_BY_NAME('cfg.Client', 'OBJECT', 'DELETE');
    SET @ReadUsers = HAS_PERMS_BY_NAME('app.AppUser', 'OBJECT', 'SELECT');
    SET @ReadSessions = HAS_PERMS_BY_NAME('app.AppUserSession', 'OBJECT', 'SELECT');
    SET @CreateTable = HAS_PERMS_BY_NAME(DB_NAME(), 'DATABASE', 'CREATE TABLE');
    REVERT;

    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Insert;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Update;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Delete;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ReadUsers;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @ReadSessions;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @CreateTable;
END;
GO
