-- Changes a recorded connection, under the same rules as AddConnection. Rejects a secret value given where
-- a credential reference is expected, without echoing it. Every value is replaced, as in AddConnection: an
-- optional parameter left out takes its default.
-- When a value used to reach the database changes, the latest test result is cleared: it no longer describes
-- the connection. Renaming the connection alone keeps it.
CREATE PROCEDURE [cfg].[UpdateConnection]
    @ConnectionId              INT,
    @ConnectionName            NVARCHAR (100),
    @ServerName                NVARCHAR (256),
    @DatabaseName              NVARCHAR (128) = NULL,
    @AuthenticationMethod      VARCHAR (20),
    @CredentialRef             NVARCHAR (400) = NULL,
    @DatabaseEngine            VARCHAR (20) = 'SQL Server',
    @Port                      INT = NULL,
    @LoginName                 NVARCHAR (128) = NULL,
    @RequiresEncryption        BIT = 1,
    @AllowUntrustedCertificate BIT = 0
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @ClientId INT = (SELECT [ClientId] FROM [cfg].[Connection] WHERE [ConnectionId] = @ConnectionId);

    IF @ClientId IS NULL
    BEGIN
        SET @Message = N'Connection ''' + ISNULL(CAST(@ConnectionId AS NVARCHAR (20)), N'NULL') + N''' does not exist.';
        THROW 51904, @Message, 1;
    END;

    DECLARE @ClientCode VARCHAR (30) = (SELECT [ClientCode] FROM [cfg].[Client] WHERE [ClientId] = @ClientId);

    IF @ConnectionName IS NULL OR LEN(LTRIM(RTRIM(@ConnectionName))) = 0
    BEGIN
        SET @Message = N'Connection name ''' + ISNULL(@ConnectionName, N'') + N''' is not valid: it must not be blank.';
        THROW 51026, @Message, 1;
    END;

    IF @DatabaseEngine IS NULL OR (@DatabaseEngine <> 'SQL Server' AND @DatabaseEngine <> 'PostgreSQL')
    BEGIN
        SET @Message = N'Database engine ''' + ISNULL(@DatabaseEngine, N'NULL') + N''' is not supported. Use SQL Server or PostgreSQL.';
        THROW 51027, @Message, 1;
    END;

    IF @ServerName IS NULL OR LEN(LTRIM(RTRIM(@ServerName))) = 0
    BEGIN
        SET @Message = N'Server name ''' + ISNULL(@ServerName, N'') + N''' is not valid: it must not be blank.';
        THROW 51024, @Message, 1;
    END;

    IF @Port IS NOT NULL AND (@Port < 1 OR @Port > 65535)
    BEGIN
        SET @Message = N'Port ''' + CAST(@Port AS NVARCHAR (20)) + N''' is not valid: use a number from 1 to 65535, or none for the engine''s default port.';
        THROW 51029, @Message, 1;
    END;

    SET @RequiresEncryption = ISNULL(@RequiresEncryption, 1);
    SET @AllowUntrustedCertificate = ISNULL(@AllowUntrustedCertificate, 0);

    -- Null-safe comparison through EXCEPT, and case-sensitive, since PostgreSQL database and login names are.
    DECLARE @ReachabilityChanged BIT = CASE WHEN EXISTS (
        SELECT [DatabaseEngine] COLLATE Latin1_General_BIN2, [ServerName] COLLATE Latin1_General_BIN2, [Port],
               [DatabaseName] COLLATE Latin1_General_BIN2, [AuthenticationMethod] COLLATE Latin1_General_BIN2,
               [LoginName] COLLATE Latin1_General_BIN2, [CredentialRef] COLLATE Latin1_General_BIN2,
               [RequiresEncryption], [AllowUntrustedCertificate]
        FROM [cfg].[Connection]
        WHERE [ConnectionId] = @ConnectionId
        EXCEPT
        SELECT @DatabaseEngine COLLATE Latin1_General_BIN2, @ServerName COLLATE Latin1_General_BIN2, @Port,
               @DatabaseName COLLATE Latin1_General_BIN2, @AuthenticationMethod COLLATE Latin1_General_BIN2,
               @LoginName COLLATE Latin1_General_BIN2, @CredentialRef COLLATE Latin1_General_BIN2,
               @RequiresEncryption, @AllowUntrustedCertificate) THEN 1 ELSE 0 END;

    BEGIN TRY
        UPDATE [cfg].[Connection]
        SET [ConnectionName] = @ConnectionName,
            [ServerName] = @ServerName,
            [DatabaseName] = @DatabaseName,
            [AuthenticationMethod] = @AuthenticationMethod,
            [CredentialRef] = @CredentialRef,
            [LoginName] = @LoginName,
            [DatabaseEngine] = @DatabaseEngine,
            [Port] = @Port,
            [RequiresEncryption] = @RequiresEncryption,
            [AllowUntrustedCertificate] = @AllowUntrustedCertificate,
            [LastTestedTs] = CASE WHEN @ReachabilityChanged = 1 THEN NULL ELSE [LastTestedTs] END,
            [LastTestStatus] = CASE WHEN @ReachabilityChanged = 1 THEN NULL ELSE [LastTestStatus] END,
            [LastTestFailureCategory] = CASE WHEN @ReachabilityChanged = 1 THEN NULL ELSE [LastTestFailureCategory] END,
            [LastTestMessage] = CASE WHEN @ReachabilityChanged = 1 THEN NULL ELSE [LastTestMessage] END
        WHERE [ConnectionId] = @ConnectionId;
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

        IF ERROR_NUMBER() = 2627 AND @Error LIKE N'%UQ_Connection_Client_ConnectionName%'
        BEGIN
            SET @Message = N'Client ''' + @ClientCode + N''' already has a connection named ''' + @ConnectionName + N'''.';
            THROW 51021, @Message, 1;
        END;

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_Connection_CredentialRef_Format%'
        BEGIN
            -- The rejected value is deliberately not echoed: it may be a real secret.
            SET @Message = N'The credential reference of connection ''' + @ConnectionName
                + N''' must be a reference such as keyvault://vault/secret, not a secret value.';
            THROW 51022, @Message, 1;
        END;

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_Connection_CredentialRef_Presence%'
        BEGIN
            SET @Message = N'Connection ''' + @ConnectionName
                + N''' needs a credential reference when its authentication method is Secret, and must have none otherwise.';
            THROW 51023, @Message, 1;
        END;

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_Connection_AuthenticationMethod%'
        BEGIN
            SET @Message = N'Authentication method ''' + ISNULL(@AuthenticationMethod, N'NULL')
                + N''' is unknown. Use Secret, ManagedIdentity or Integrated.';
            THROW 51025, @Message, 1;
        END;

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_Connection_Engine_AuthenticationMethod%'
        BEGIN
            SET @Message = N'Authentication method ''' + @AuthenticationMethod + N''' is not allowed for database engine '''
                + @DatabaseEngine + N'''. Use Secret or ManagedIdentity.';
            THROW 51028, @Message, 1;
        END;

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_Connection_LoginName%'
        BEGIN
            SET @Message = N'Connection ''' + @ConnectionName
                + N''' needs a login name when its authentication method is Secret, and must have none otherwise.';
            THROW 51080, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
