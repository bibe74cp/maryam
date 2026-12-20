EXEC tSQLt.NewTestClass 'ConnectionTests';
GO
CREATE PROCEDURE ConnectionTests.[test a connection with a credential reference is recorded]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;

    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @DatabaseName = N'CRM',
        @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://acme-kv/crm-login', @ConnectionId = @ConnectionId OUTPUT;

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
            @AuthenticationMethod = 'Secret', @CredentialRef = N'P@ssw0rd!';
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
        @CredentialRef = N'keyvault://my vault/secret';
END;
GO
CREATE PROCEDURE ConnectionTests.[test the secret method requires a reference and the others forbid one]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @Rejected INT = 0;

    BEGIN TRY
        EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'A', @ServerName = N's', @AuthenticationMethod = 'Secret';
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
