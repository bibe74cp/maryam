EXEC tSQLt.NewTestClass 'ConnectionTests';
GO
CREATE PROCEDURE ConnectionTests.[test a connection with a credential reference is recorded]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;

    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @DatabaseName = N'CRM',
        @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://acme-kv/crm-login', @LoginName = N'crm_reader', @ConnectionId = @ConnectionId OUTPUT;

    DECLARE @Actual NVARCHAR (400) = (SELECT [CredentialRef] FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId);
    EXEC tSQLt.AssertEqualsString @Expected = N'keyvault://acme-kv/crm-login', @Actual = @Actual;
END;
GO
CREATE PROCEDURE ConnectionTests.[test integrated and managed identity connections need no credential]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'A', @ServerName = N's1', @AuthenticationMethod = 'Integrated';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'B', @ServerName = N's2', @AuthenticationMethod = 'ManagedIdentity';

    DECLARE @Actual INT = (SELECT COUNT(*) FROM cfg.Connection);
    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @Actual;
END;
GO
CREATE PROCEDURE ConnectionTests.[test a password in place of a reference is rejected and not echoed]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    DECLARE @Message NVARCHAR (2048) = N'';
    BEGIN TRY
        EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01',
            @AuthenticationMethod = 'Secret', @CredentialRef = N'P@ssw0rd!', @LoginName = N'crm_reader';
    END TRY
    BEGIN CATCH
        SET @Message = ERROR_MESSAGE();
    END CATCH;

    IF @Message NOT LIKE N'%must be a reference such as keyvault://vault/secret, not a secret value%'
        EXEC tSQLt.Fail 'Expected the credential reference to be rejected, got: ', @Message;
    IF @Message LIKE N'%P@ssw0rd%'
        EXEC tSQLt.Fail 'The rejected secret must not be echoed in the error.';
END;
GO
CREATE PROCEDURE ConnectionTests.[test a reference with spaces is rejected]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%not a secret value%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Secret',
        @CredentialRef = N'keyvault://my vault/secret', @LoginName = N'crm_reader';
END;
GO
CREATE PROCEDURE ConnectionTests.[test the secret method requires a reference and the others forbid one]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @Rejected INT = 0;

    BEGIN TRY
        EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'A', @ServerName = N's', @AuthenticationMethod = 'Secret', @LoginName = N'a_reader';
    END TRY
    BEGIN CATCH SET @Rejected += 1; END CATCH;

    BEGIN TRY
        EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'B', @ServerName = N's', @AuthenticationMethod = 'Integrated',
            @CredentialRef = N'keyvault://kv/secret';
    END TRY
    BEGIN CATCH SET @Rejected += 1; END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @Rejected;
END;
GO
CREATE PROCEDURE ConnectionTests.[test an unknown authentication method is rejected]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Authentication method ''Magic'' is unknown%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'A', @ServerName = N's', @AuthenticationMethod = 'Magic';
END;
GO
CREATE PROCEDURE ConnectionTests.[test a connection name is unique per client but reusable across clients]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated';
    EXEC cfg.AddConnection @ClientCode = 'GLOBEX', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client ''ACME'' already has a connection named ''CRM''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's2', @AuthenticationMethod = 'Integrated';
END;
GO
-- Database engine, reachability values and the latest test result.

-- Helper (not a test): inserts directly into the table, bypassing the procedures, and fails unless the insert is
-- refused by the named check constraint.
CREATE PROCEDURE ConnectionTests.AssertInsertViolates
    @Columns    NVARCHAR (400),
    @Values     NVARCHAR (800),
    @Constraint SYSNAME
AS
BEGIN
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @Sql NVARCHAR (MAX) = N'INSERT INTO cfg.Connection ([ClientId], [ConnectionName], [ServerName], ' + @Columns
        + N') VALUES (' + CAST(@ClientId AS NVARCHAR (20)) + N', N''Direct'', N''s'', ' + @Values + N');';
    DECLARE @Error NVARCHAR (2048) = NULL;
    BEGIN TRY
        EXEC sp_executesql @Sql;
    END TRY
    BEGIN CATCH
        SET @Error = ERROR_MESSAGE();
    END CATCH;

    IF @Error IS NULL OR @Error NOT LIKE N'%' + @Constraint + N'%'
    BEGIN
        DECLARE @Failure NVARCHAR (2048) = N'Expected ' + @Constraint + N' to refuse (' + @Values + N'), got: ' + ISNULL(@Error, N'no error');
        EXEC tSQLt.Fail @Failure;
    END;
END;
GO
CREATE PROCEDURE ConnectionTests.[test rows recorded without the new values get the defaults: SQL Server, encryption on, untested]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    -- As a row recorded before the columns existed: only the original columns are given.
    INSERT INTO cfg.Connection ([ClientId], [ConnectionName], [ServerName], [AuthenticationMethod]) VALUES (@ClientId, N'Old', N's', 'Integrated');

    SELECT [DatabaseEngine], [Port], [LoginName], [RequiresEncryption], [AllowUntrustedCertificate],
           [LastTestedTs], [LastTestStatus], [LastTestFailureCategory], [LastTestMessage]
    INTO #Actual FROM cfg.Connection WHERE [ConnectionName] = N'Old';

    SELECT TOP (0) * INTO #Expected FROM #Actual;
    INSERT INTO #Expected VALUES ('SQL Server', NULL, NULL, 1, 0, NULL, NULL, NULL, NULL);
    EXEC tSQLt.AssertEqualsTable @Expected = '#Expected', @Actual = '#Actual';
END;
GO
CREATE PROCEDURE ConnectionTests.[test a connection recorded without engine, port or encryption options gets the defaults]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    SELECT [DatabaseEngine], [Port], [RequiresEncryption], [AllowUntrustedCertificate], [LastTestedTs], [LastTestStatus]
    INTO #Actual FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    SELECT TOP (0) * INTO #Expected FROM #Actual;
    INSERT INTO #Expected VALUES ('SQL Server', NULL, 1, 0, NULL, NULL);
    EXEC tSQLt.AssertEqualsTable @Expected = '#Expected', @Actual = '#Actual';
END;
GO
CREATE PROCEDURE ConnectionTests.[test the table checks refuse invalid engines, ports, login names and test results]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [DatabaseEngine]', N'''ManagedIdentity'', ''Oracle''', 'CK_Connection_DatabaseEngine';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [DatabaseEngine]', N'''Integrated'', ''PostgreSQL''', 'CK_Connection_Engine_AuthenticationMethod';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [Port]', N'''ManagedIdentity'', 0', 'CK_Connection_Port';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [Port]', N'''ManagedIdentity'', 65536', 'CK_Connection_Port';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [CredentialRef]', N'''Secret'', N''env://x''', 'CK_Connection_LoginName';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [CredentialRef], [LoginName]', N'''Secret'', N''env://x'', N''  ''', 'CK_Connection_LoginName';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [LoginName]', N'''Integrated'', N''someone''', 'CK_Connection_LoginName';
    -- An unknown status breaks both CK_Connection_LastTestStatus and CK_Connection_LastTest; SQL Server names either.
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [LastTestedTs], [LastTestStatus]', N'''Integrated'', SYSUTCDATETIME(), ''Maybe''', 'CK_Connection_LastTest';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [LastTestedTs], [LastTestStatus], [LastTestFailureCategory]', N'''Integrated'', SYSUTCDATETIME(), ''Failed'', ''Gremlins''', 'CK_Connection_LastTestFailureCategory';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [LastTestedTs], [LastTestStatus]', N'''Integrated'', SYSUTCDATETIME(), ''Failed''', 'CK_Connection_LastTest';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [LastTestStatus]', N'''Integrated'', ''Succeeded''', 'CK_Connection_LastTest';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [LastTestedTs]', N'''Integrated'', SYSUTCDATETIME()', 'CK_Connection_LastTest';
    EXEC ConnectionTests.AssertInsertViolates N'[AuthenticationMethod], [LastTestedTs], [LastTestStatus], [LastTestFailureCategory]', N'''Integrated'', SYSUTCDATETIME(), ''Succeeded'', ''Timeout''', 'CK_Connection_LastTest';
END;
GO
CREATE PROCEDURE ConnectionTests.[test a PostgreSQL connection with a login name, port and encryption options is recorded]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'Shop', @ServerName = N'pg01', @DatabaseName = N'shop',
        @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://acme-kv/shop', @DatabaseEngine = 'PostgreSQL', @Port = 6432,
        @LoginName = N'shop_reader', @RequiresEncryption = 0, @AllowUntrustedCertificate = 1, @ConnectionId = @ConnectionId OUTPUT;

    SELECT [DatabaseEngine], [Port], [LoginName], [RequiresEncryption], [AllowUntrustedCertificate], [LastTestStatus]
    INTO #Actual FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    SELECT TOP (0) * INTO #Expected FROM #Actual;
    INSERT INTO #Expected VALUES ('PostgreSQL', 6432, N'shop_reader', 0, 1, NULL);
    EXEC tSQLt.AssertEqualsTable @Expected = '#Expected', @Actual = '#Actual';
END;
GO
CREATE PROCEDURE ConnectionTests.[test an integrated SQL Server connection without a credential reference is recorded]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated', @DatabaseEngine = 'SQL Server';

    DECLARE @Actual INT = (SELECT COUNT(*) FROM cfg.Connection WHERE [DatabaseEngine] = 'SQL Server' AND [AuthenticationMethod] = 'Integrated');
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Actual;
END;
GO
CREATE PROCEDURE ConnectionTests.[test an unsupported engine is rejected with 51027 naming the engine]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Database engine ''Oracle'' is not supported%', @ExpectedErrorNumber = 51027;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'A', @ServerName = N's', @AuthenticationMethod = 'ManagedIdentity', @DatabaseEngine = 'Oracle';
END;
GO
CREATE PROCEDURE ConnectionTests.[test integrated authentication on PostgreSQL is rejected with 51028 naming method and engine]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Authentication method ''Integrated'' is not allowed for database engine ''PostgreSQL''%', @ExpectedErrorNumber = 51028;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'A', @ServerName = N's', @AuthenticationMethod = 'Integrated', @DatabaseEngine = 'PostgreSQL';
END;
GO
CREATE PROCEDURE ConnectionTests.[test a port of 0 is rejected with 51029 naming the port]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Port ''0'' is not valid%', @ExpectedErrorNumber = 51029;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'A', @ServerName = N's', @AuthenticationMethod = 'Integrated', @Port = 0;
END;
GO
CREATE PROCEDURE ConnectionTests.[test a port above 65535 is rejected with 51029 naming the port]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Port ''65536'' is not valid%', @ExpectedErrorNumber = 51029;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'A', @ServerName = N's', @AuthenticationMethod = 'Integrated', @Port = 65536;
END;
GO
CREATE PROCEDURE ConnectionTests.[test a secret connection without a login name is rejected with 51080 naming the connection]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Connection ''CRM'' needs a login name%', @ExpectedErrorNumber = 51080;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://kv/crm';
END;
GO
CREATE PROCEDURE ConnectionTests.[test a secret connection with a blank login name is rejected with 51080]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Connection ''CRM'' needs a login name%', @ExpectedErrorNumber = 51080;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://kv/crm', @LoginName = N'   ';
END;
GO
CREATE PROCEDURE ConnectionTests.[test a login name for another method is rejected with 51080]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Connection ''CRM'' needs a login name when its authentication method is Secret, and must have none otherwise%', @ExpectedErrorNumber = 51080;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'ManagedIdentity', @LoginName = N'someone';
END;
GO
CREATE PROCEDURE ConnectionTests.[test changing a connection applies the engine, port and login name rules]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    DECLARE @Numbers NVARCHAR (200) = N'';
    BEGIN TRY EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated', @DatabaseEngine = 'MySQL'; END TRY
    BEGIN CATCH SET @Numbers += CAST(ERROR_NUMBER() AS NVARCHAR (10)) + N' '; END CATCH;
    BEGIN TRY EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated', @DatabaseEngine = 'PostgreSQL'; END TRY
    BEGIN CATCH SET @Numbers += CAST(ERROR_NUMBER() AS NVARCHAR (10)) + N' '; END CATCH;
    BEGIN TRY EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated', @Port = 70000; END TRY
    BEGIN CATCH SET @Numbers += CAST(ERROR_NUMBER() AS NVARCHAR (10)) + N' '; END CATCH;
    BEGIN TRY EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://kv/crm'; END TRY
    BEGIN CATCH SET @Numbers += CAST(ERROR_NUMBER() AS NVARCHAR (10)) + N' '; END CATCH;

    EXEC tSQLt.AssertEqualsString @Expected = N'51027 51028 51029 51080 ', @Actual = @Numbers;

    DECLARE @Engine VARCHAR (20) = (SELECT [DatabaseEngine] FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId);
    EXEC tSQLt.AssertEqualsString @Expected = 'SQL Server', @Actual = @Engine;
END;
GO
CREATE PROCEDURE ConnectionTests.[test changing a connection stores the engine, port, login name and encryption options]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM', @ServerName = N'pg01', @AuthenticationMethod = 'Secret',
        @CredentialRef = N'keyvault://kv/crm', @DatabaseEngine = 'PostgreSQL', @Port = 5433, @LoginName = N'crm_reader',
        @RequiresEncryption = 0, @AllowUntrustedCertificate = 1;

    SELECT [DatabaseEngine], [Port], [LoginName], [RequiresEncryption], [AllowUntrustedCertificate]
    INTO #Actual FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    SELECT TOP (0) * INTO #Expected FROM #Actual;
    INSERT INTO #Expected VALUES ('PostgreSQL', 5433, N'crm_reader', 0, 1);
    EXEC tSQLt.AssertEqualsTable @Expected = '#Expected', @Actual = '#Actual';
END;
GO
CREATE PROCEDURE ConnectionTests.[test renaming a tested connection keeps its latest test result]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @DatabaseName = N'CRM', @Port = 1433,
        @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://kv/crm', @LoginName = N'crm_reader', @ConnectionId = @ConnectionId OUTPUT;
    EXEC cfg.RecordConnectionTest @ConnectionId = @ConnectionId, @Succeeded = 1, @Message = N'16.0.1000.6';

    EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM renamed', @ServerName = N's', @DatabaseName = N'CRM', @Port = 1433,
        @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://kv/crm', @LoginName = N'crm_reader';

    DECLARE @Status VARCHAR (10), @Message NVARCHAR (400);
    SELECT @Status = [LastTestStatus], @Message = [LastTestMessage] FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    EXEC tSQLt.AssertEqualsString @Expected = 'Succeeded', @Actual = @Status;
    EXEC tSQLt.AssertEqualsString @Expected = N'16.0.1000.6', @Actual = @Message;
END;
GO
CREATE PROCEDURE ConnectionTests.[test changing any value used to reach the database clears the latest test result]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';

    DECLARE @Variants TABLE ([Variant] VARCHAR (20));
    INSERT INTO @Variants VALUES ('Server'), ('ServerCase'), ('Port'), ('NoPort'), ('Database'), ('NoDatabase'), ('Method'),
        ('Login'), ('CredentialRef'), ('Encryption'), ('Untrusted'), ('Engine');

    DECLARE @Variant VARCHAR (20), @ConnectionId INT, @Failures NVARCHAR (400) = N'';
    DECLARE @Server NVARCHAR (256), @Port INT, @Database NVARCHAR (128), @Method VARCHAR (20), @Login NVARCHAR (128),
        @Reference NVARCHAR (400), @Encryption BIT, @Untrusted BIT, @Engine VARCHAR (20);

    DECLARE Variants CURSOR LOCAL FAST_FORWARD FOR SELECT [Variant] FROM @Variants;
    OPEN Variants;
    FETCH NEXT FROM Variants INTO @Variant;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = @Variant, @ServerName = N'crm-sql01', @Port = 1433, @DatabaseName = N'CRM',
            @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://kv/crm', @LoginName = N'crm_reader', @ConnectionId = @ConnectionId OUTPUT;
        EXEC cfg.RecordConnectionTest @ConnectionId = @ConnectionId, @Succeeded = 0, @FailureCategory = 'LoginFailed', @Message = N'The server refused the login.';

        SELECT @Server = CASE @Variant WHEN 'Server' THEN N'crm-sql02' WHEN 'ServerCase' THEN N'CRM-SQL01' ELSE N'crm-sql01' END,
               @Port = CASE @Variant WHEN 'Port' THEN 1434 WHEN 'NoPort' THEN NULL ELSE 1433 END,
               @Database = CASE @Variant WHEN 'Database' THEN N'CRM2' WHEN 'NoDatabase' THEN NULL ELSE N'CRM' END,
               @Method = CASE @Variant WHEN 'Method' THEN 'ManagedIdentity' ELSE 'Secret' END,
               @Login = CASE @Variant WHEN 'Method' THEN NULL WHEN 'Login' THEN N'crm_writer' ELSE N'crm_reader' END,
               @Reference = CASE @Variant WHEN 'Method' THEN NULL WHEN 'CredentialRef' THEN N'keyvault://kv/crm2' ELSE N'keyvault://kv/crm' END,
               @Encryption = CASE @Variant WHEN 'Encryption' THEN 0 ELSE 1 END,
               @Untrusted = CASE @Variant WHEN 'Untrusted' THEN 1 ELSE 0 END,
               @Engine = CASE @Variant WHEN 'Engine' THEN 'PostgreSQL' ELSE 'SQL Server' END;

        EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = @Variant, @ServerName = @Server, @Port = @Port,
            @DatabaseName = @Database, @AuthenticationMethod = @Method, @LoginName = @Login, @CredentialRef = @Reference,
            @RequiresEncryption = @Encryption, @AllowUntrustedCertificate = @Untrusted, @DatabaseEngine = @Engine;

        IF EXISTS (SELECT 1 FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId
                   AND ([LastTestedTs] IS NOT NULL OR [LastTestStatus] IS NOT NULL OR [LastTestFailureCategory] IS NOT NULL OR [LastTestMessage] IS NOT NULL))
            SET @Failures += @Variant + N' ';

        FETCH NEXT FROM Variants INTO @Variant;
    END;
    CLOSE Variants;
    DEALLOCATE Variants;

    EXEC tSQLt.AssertEqualsString @Expected = N'', @Actual = @Failures, @Message = N'These changes kept the latest test result:';
END;
GO
CREATE PROCEDURE ConnectionTests.[test renaming the server of a client makes its moved connections untested]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'acme-sql01', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;
    EXEC cfg.RecordConnectionTest @ConnectionId = @ConnectionId, @Succeeded = 1, @Message = N'16.0';

    EXEC cfg.UpdateServer @ClientId = @ClientId, @ServerName = N'acme-sql02';

    DECLARE @Server NVARCHAR (256), @Tested DATETIME2 (0), @Status VARCHAR (10), @Message NVARCHAR (400);
    SELECT @Server = [ServerName], @Tested = [LastTestedTs], @Status = [LastTestStatus], @Message = [LastTestMessage]
    FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    EXEC tSQLt.AssertEqualsString @Expected = N'acme-sql02', @Actual = @Server;
    EXEC tSQLt.AssertEquals @Expected = NULL, @Actual = @Tested;
    EXEC tSQLt.AssertEquals @Expected = NULL, @Actual = @Status;
    EXEC tSQLt.AssertEquals @Expected = NULL, @Actual = @Message;
END;
GO
CREATE PROCEDURE ConnectionTests.[test validation raises the same errors as adding and writes nothing]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'Taken', @ServerName = N's', @AuthenticationMethod = 'Integrated';

    DECLARE @Cases TABLE ([CaseNo] INT, [ClientCode] VARCHAR (30), [ConnectionName] NVARCHAR (100), [ServerName] NVARCHAR (256),
        [AuthenticationMethod] VARCHAR (20), [CredentialRef] NVARCHAR (400), [DatabaseEngine] VARCHAR (20), [Port] INT,
        [LoginName] NVARCHAR (128), [ExpectedNumber] INT);
    INSERT INTO @Cases VALUES
        (1,  'NOPE', N'A',     N's', 'Integrated',      NULL,               'SQL Server', NULL, NULL, 51020),
        (2,  'ACME', N'Taken', N's', 'Integrated',      NULL,               'SQL Server', NULL, NULL, 51021),
        (3,  'ACME', N'A',     N's', 'Secret',          N'P@ssw0rd!',       'SQL Server', NULL, N'u', 51022),
        (4,  'ACME', N'A',     N's', 'Secret',          NULL,               'SQL Server', NULL, N'u', 51023),
        (5,  'ACME', N'A',     N' ', 'Integrated',      NULL,               'SQL Server', NULL, NULL, 51024),
        (6,  'ACME', N'A',     N's', 'Magic',           NULL,               'SQL Server', NULL, NULL, 51025),
        (7,  'ACME', N' ',     N's', 'Integrated',      NULL,               'SQL Server', NULL, NULL, 51026),
        (8,  'ACME', N'A',     N's', 'Integrated',      NULL,               'Oracle',     NULL, NULL, 51027),
        (9,  'ACME', N'A',     N's', 'Integrated',      NULL,               'PostgreSQL', NULL, NULL, 51028),
        (10, 'ACME', N'A',     N's', 'Integrated',      NULL,               'SQL Server', 0,    NULL, 51029),
        (11, 'ACME', N'A',     N's', 'Secret',          N'keyvault://kv/a', 'SQL Server', NULL, NULL, 51080),
        (12, 'ACME', N'A',     N's', 'ManagedIdentity', NULL,               'PostgreSQL', NULL, N'u', 51080),
        (13, 'ACME', N'A',     N's', 'Secret',          N'keyvault://kv/a', 'PostgreSQL', 5432, N'u', 0);

    DECLARE @CountBefore INT = (SELECT COUNT(*) FROM cfg.Connection);
    DECLARE @TranCountBefore INT = @@TRANCOUNT;
    DECLARE @CaseNo INT, @ClientCode VARCHAR (30), @ConnectionName NVARCHAR (100), @ServerName NVARCHAR (256), @Method VARCHAR (20),
        @Reference NVARCHAR (400), @Engine VARCHAR (20), @Port INT, @Login NVARCHAR (128), @Expected INT;
    DECLARE @AddNumber INT, @ValidateNumber INT, @Failures NVARCHAR (2000) = N'';

    DECLARE Cases CURSOR LOCAL FAST_FORWARD FOR SELECT * FROM @Cases ORDER BY [CaseNo];
    OPEN Cases;
    FETCH NEXT FROM Cases INTO @CaseNo, @ClientCode, @ConnectionName, @ServerName, @Method, @Reference, @Engine, @Port, @Login, @Expected;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @ValidateNumber = 0;
        BEGIN TRY
            EXEC cfg.ValidateConnection @ClientCode = @ClientCode, @ConnectionName = @ConnectionName, @ServerName = @ServerName,
                @AuthenticationMethod = @Method, @CredentialRef = @Reference, @DatabaseEngine = @Engine, @Port = @Port, @LoginName = @Login;
        END TRY
        BEGIN CATCH SET @ValidateNumber = ERROR_NUMBER(); END CATCH;

        IF (SELECT COUNT(*) FROM cfg.Connection) <> @CountBefore OR @@TRANCOUNT <> @TranCountBefore
            SET @Failures += N'case ' + CAST(@CaseNo AS NVARCHAR (10)) + N' changed the table or the transaction count; ';

        -- Adding the same values must give the same answer; the savepoint undoes a successful add.
        SET @AddNumber = 0;
        SAVE TRANSACTION AddCase;
        BEGIN TRY
            EXEC cfg.AddConnection @ClientCode = @ClientCode, @ConnectionName = @ConnectionName, @ServerName = @ServerName,
                @AuthenticationMethod = @Method, @CredentialRef = @Reference, @DatabaseEngine = @Engine, @Port = @Port, @LoginName = @Login;
        END TRY
        BEGIN CATCH SET @AddNumber = ERROR_NUMBER(); END CATCH;
        ROLLBACK TRANSACTION AddCase;

        IF @ValidateNumber <> @Expected OR @AddNumber <> @Expected
            SET @Failures += N'case ' + CAST(@CaseNo AS NVARCHAR (10)) + N': expected ' + CAST(@Expected AS NVARCHAR (10))
                + N', validate ' + CAST(@ValidateNumber AS NVARCHAR (10)) + N', add ' + CAST(@AddNumber AS NVARCHAR (10)) + N'; ';

        FETCH NEXT FROM Cases INTO @CaseNo, @ClientCode, @ConnectionName, @ServerName, @Method, @Reference, @Engine, @Port, @Login, @Expected;
    END;
    CLOSE Cases;
    DEALLOCATE Cases;

    EXEC tSQLt.AssertEqualsString @Expected = N'', @Actual = @Failures;
END;
GO
CREATE PROCEDURE ConnectionTests.[test recording a successful test sets the time, status and message]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;
    DECLARE @Before DATETIME2 (0) = DATEADD(SECOND, -1, SYSUTCDATETIME());

    EXEC cfg.RecordConnectionTest @ConnectionId = @ConnectionId, @Succeeded = 1, @Message = N'Microsoft SQL Server 2025';

    DECLARE @Tested DATETIME2 (0), @Status VARCHAR (10), @Category VARCHAR (30), @Message NVARCHAR (400);
    SELECT @Tested = [LastTestedTs], @Status = [LastTestStatus], @Category = [LastTestFailureCategory], @Message = [LastTestMessage]
    FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    IF @Tested IS NULL OR @Tested < @Before OR @Tested > DATEADD(SECOND, 1, SYSUTCDATETIME())
        EXEC tSQLt.Fail 'The test time is not the current UTC time.';
    EXEC tSQLt.AssertEqualsString @Expected = 'Succeeded', @Actual = @Status;
    EXEC tSQLt.AssertEquals @Expected = NULL, @Actual = @Category;
    EXEC tSQLt.AssertEqualsString @Expected = N'Microsoft SQL Server 2025', @Actual = @Message;
END;
GO
CREATE PROCEDURE ConnectionTests.[test recording a failed test replaces the previous result and keeps a given time]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;
    EXEC cfg.RecordConnectionTest @ConnectionId = @ConnectionId, @Succeeded = 1, @Message = N'16.0';

    EXEC cfg.RecordConnectionTest @ConnectionId = @ConnectionId, @Succeeded = 0, @FailureCategory = 'Unreachable',
        @Message = N'The server could not be reached.', @TestedTs = '2026-01-02T03:04:05';

    SELECT [LastTestedTs], [LastTestStatus], [LastTestFailureCategory], [LastTestMessage]
    INTO #Actual FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    SELECT TOP (0) * INTO #Expected FROM #Actual;
    INSERT INTO #Expected VALUES ('2026-01-02T03:04:05', 'Failed', 'Unreachable', N'The server could not be reached.');
    EXEC tSQLt.AssertEqualsTable @Expected = '#Expected', @Actual = '#Actual';
END;
GO
CREATE PROCEDURE ConnectionTests.[test recording a failure without a category is rejected]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N's', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%failure category ''NULL'' is not valid%', @ExpectedErrorNumber = 51083;
    EXEC cfg.RecordConnectionTest @ConnectionId = @ConnectionId, @Succeeded = 0, @Message = N'x';
END;
GO
CREATE PROCEDURE ConnectionTests.[test recording a test for a missing connection is rejected as not found]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Connection ''999999'' does not exist%', @ExpectedErrorNumber = 51904;
    EXEC cfg.RecordConnectionTest @ConnectionId = 999999, @Succeeded = 1, @Message = N'16.0';
END;
GO
