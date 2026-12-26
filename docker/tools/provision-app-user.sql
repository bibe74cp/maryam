-- Creates the login and database user of the web backend and puts it in the app_backend role.
-- Run as sa by deploy.sh with sqlcmd variables AppUser and AppPassword. Idempotent: the password is reset every run.
SET NOCOUNT ON;
DECLARE @user SYSNAME = N'$(AppUser)';
DECLARE @password NVARCHAR(128) = N'$(AppPassword)';
DECLARE @sql NVARCHAR(MAX);

IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE [name] = @user)
    SET @sql = N'CREATE LOGIN ' + QUOTENAME(@user) + N' WITH PASSWORD = ' + QUOTENAME(@password, '''') + N', CHECK_POLICY = ON;';
ELSE
    SET @sql = N'ALTER LOGIN ' + QUOTENAME(@user) + N' WITH PASSWORD = ' + QUOTENAME(@password, '''') + N';';
EXEC (@sql);

USE [$(DatabaseName)];

DECLARE @user2 SYSNAME = N'$(AppUser)';
DECLARE @sql2 NVARCHAR(MAX);

IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE [name] = @user2)
BEGIN
    SET @sql2 = N'CREATE USER ' + QUOTENAME(@user2) + N' FOR LOGIN ' + QUOTENAME(@user2) + N';';
    EXEC (@sql2);
END;

IF NOT EXISTS (
    SELECT 1 FROM sys.database_role_members AS m
    JOIN sys.database_principals AS r ON r.[principal_id] = m.[role_principal_id] AND r.[name] = N'app_backend'
    JOIN sys.database_principals AS u ON u.[principal_id] = m.[member_principal_id] AND u.[name] = @user2)
BEGIN
    SET @sql2 = N'ALTER ROLE [app_backend] ADD MEMBER ' + QUOTENAME(@user2) + N';';
    EXEC (@sql2);
END;
