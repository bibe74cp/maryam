-- Records a database of a client: the warehouse of an environment (DatabaseRole WAREHOUSE with an
-- environment code) or the client's common Landing database (DatabaseRole COMMON_LANDING, no environment).
-- Only the Maryam database changes; nothing is created on the client's server.
CREATE PROCEDURE [cfg].[AddDatabase]
    @ClientCode      VARCHAR (30),
    @DatabaseName    NVARCHAR (128),
    @DatabaseRole    VARCHAR (15),
    @EnvironmentCode VARCHAR (4) = NULL,
    @DatabaseId      INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ClientId INT = (SELECT [ClientId] FROM [cfg].[Client] WHERE [ClientCode] = @ClientCode);
    DECLARE @ServerName NVARCHAR (256);
    DECLARE @Message NVARCHAR (2048);

    IF @ClientId IS NULL
    BEGIN
        SET @Message = N'Client ''' + @ClientCode + N''' does not exist.';
        THROW 51030, @Message, 1;
    END;

    SET @ServerName = (SELECT [ServerName] FROM [cfg].[Server] WHERE [ClientId] = @ClientId);
    IF @ServerName IS NULL
    BEGIN
        SET @Message = N'Client ''' + @ClientCode + N''' has no server recorded. Record its server before describing its databases.';
        THROW 51031, @Message, 1;
    END;

    IF @DatabaseName IS NULL OR LEN(LTRIM(RTRIM(@DatabaseName))) = 0
    BEGIN
        SET @Message = N'Database name ''' + ISNULL(@DatabaseName, N'') + N''' is not valid: it must not be blank.';
        THROW 51038, @Message, 1;
    END;

    IF @DatabaseRole IS NULL OR @DatabaseRole NOT IN ('WAREHOUSE', 'COMMON_LANDING')
    BEGIN
        SET @Message = N'Database role ''' + ISNULL(@DatabaseRole, N'NULL') + N''' is unknown. Use WAREHOUSE or COMMON_LANDING.';
        THROW 51032, @Message, 1;
    END;

    IF @DatabaseRole = 'WAREHOUSE'
    BEGIN
        -- Take the canonical spelling of the environment code (DEV, QA or PROD).
        DECLARE @Environment VARCHAR (4) = (SELECT [EnvironmentCode] FROM [cfg].[Environment] WHERE [EnvironmentCode] = @EnvironmentCode);
        IF @Environment IS NULL
        BEGIN
            SET @Message = N'Environment ''' + ISNULL(@EnvironmentCode, N'NULL') + N''' is unknown. Use DEV, QA or PROD.';
            THROW 51033, @Message, 1;
        END;
        SET @EnvironmentCode = @Environment;
    END
    ELSE IF @EnvironmentCode IS NOT NULL
    BEGIN
        SET @Message = N'The common Landing database of client ''' + @ClientCode + N''' is shared by all environments and cannot be given an environment.';
        THROW 51034, @Message, 1;
    END;

    BEGIN TRY
        INSERT INTO [cfg].[ClientDatabase] ([ClientId], [DatabaseName], [DatabaseRole], [EnvironmentCode])
        VALUES (@ClientId, @DatabaseName, @DatabaseRole, @EnvironmentCode);

        SET @DatabaseId = SCOPE_IDENTITY();
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

        IF ERROR_NUMBER() = 2601 AND @Error LIKE N'%UQ_ClientDatabase_Client_Environment%'
        BEGIN
            DECLARE @Existing NVARCHAR (128) =
                (SELECT [DatabaseName] FROM [cfg].[ClientDatabase] WHERE [ClientId] = @ClientId AND [EnvironmentCode] = @EnvironmentCode);
            SET @Message = N'Environment ' + @EnvironmentCode + N' of client ''' + @ClientCode
                + N''' already has the warehouse database ''' + @Existing + N'''.';
            THROW 51035, @Message, 1;
        END;

        IF ERROR_NUMBER() = 2601 AND @Error LIKE N'%UQ_ClientDatabase_Client_CommonLanding%'
        BEGIN
            SET @Message = N'Client ''' + @ClientCode + N''' already has a common Landing database.';
            THROW 51036, @Message, 1;
        END;

        IF ERROR_NUMBER() = 2627 AND @Error LIKE N'%UQ_ClientDatabase_Client_DatabaseName%'
        BEGIN
            DECLARE @UsedBy NVARCHAR (100) =
                (SELECT CASE WHEN [DatabaseRole] = 'COMMON_LANDING' THEN N'the common Landing database' ELSE N'the warehouse of environment ' + [EnvironmentCode] END
                 FROM [cfg].[ClientDatabase] WHERE [ClientId] = @ClientId AND [DatabaseName] = @DatabaseName);
            SET @Message = N'Database ''' + @DatabaseName + N''' on server ''' + @ServerName + N''' is already recorded as ' + @UsedBy
                + N' of client ''' + @ClientCode + N''' and cannot also be recorded as '
                + CASE WHEN @DatabaseRole = 'COMMON_LANDING' THEN N'the common Landing database' ELSE N'the warehouse of environment ' + @EnvironmentCode END + N'.';
            THROW 51037, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
