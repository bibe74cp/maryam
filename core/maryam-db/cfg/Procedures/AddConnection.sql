-- Records a connection of a client. Rejects a secret value given where a credential reference is expected.
-- A new connection is untested. cfg.ValidateConnection runs these same checks without recording anything.
CREATE PROCEDURE [cfg].[AddConnection]
    @ClientCode                VARCHAR (30),
    @ConnectionName            NVARCHAR (100),
    @ServerName                NVARCHAR (256),
    @DatabaseName              NVARCHAR (128) = NULL,
    @AuthenticationMethod      VARCHAR (20),
    @CredentialRef             NVARCHAR (400) = NULL,
    @ConnectionId              INT = NULL OUTPUT,
    @DatabaseEngine            VARCHAR (20) = 'SQL Server',
    @Port                      INT = NULL,
    @LoginName                 NVARCHAR (128) = NULL,
    @RequiresEncryption        BIT = 1,
    @AllowUntrustedCertificate BIT = 0
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ClientId INT = (SELECT [ClientId] FROM [cfg].[Client] WHERE [ClientCode] = @ClientCode);
    DECLARE @Message NVARCHAR (2048);

    IF @ClientId IS NULL
    BEGIN
        SET @Message = N'Client ''' + ISNULL(@ClientCode, N'') + N''' does not exist.';
        THROW 51020, @Message, 1;
    END;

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

    BEGIN TRY
        INSERT INTO [cfg].[Connection] (
            [ClientId], [ConnectionName], [ServerName], [DatabaseName], [AuthenticationMethod], [CredentialRef],
            [LoginName], [DatabaseEngine], [Port], [RequiresEncryption], [AllowUntrustedCertificate])
        VALUES (
            @ClientId, @ConnectionName, @ServerName, @DatabaseName, @AuthenticationMethod, @CredentialRef,
            @LoginName, @DatabaseEngine, @Port, ISNULL(@RequiresEncryption, 1), ISNULL(@AllowUntrustedCertificate, 0));

        SET @ConnectionId = SCOPE_IDENTITY();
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
