-- Checks connection values under exactly the rules of cfg.AddConnection without recording anything: it runs
-- AddConnection inside a transaction (or a savepoint, when the caller already opened one) that is always rolled
-- back, so the rules have one implementation. Raises the same error as AddConnection for invalid values.
-- Used before testing values that have not been saved yet.
CREATE PROCEDURE [cfg].[ValidateConnection]
    @ClientCode                VARCHAR (30),
    @ConnectionName            NVARCHAR (100),
    @ServerName                NVARCHAR (256),
    @DatabaseName              NVARCHAR (128) = NULL,
    @AuthenticationMethod      VARCHAR (20),
    @CredentialCiphertext      VARBINARY (MAX) = NULL,
    @DatabaseEngine            VARCHAR (20) = 'SQL Server',
    @Port                      INT = NULL,
    @LoginName                 NVARCHAR (128) = NULL,
    @RequiresEncryption        BIT = 1,
    @AllowUntrustedCertificate BIT = 0
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @OwnTransaction BIT = CASE WHEN @@TRANCOUNT = 0 THEN 1 ELSE 0 END;

    BEGIN TRY
        IF @OwnTransaction = 1
            BEGIN TRANSACTION;
        ELSE
            SAVE TRANSACTION ValidateConnection;

        EXEC [cfg].[AddConnection]
            @ClientCode = @ClientCode,
            @ConnectionName = @ConnectionName,
            @ServerName = @ServerName,
            @DatabaseName = @DatabaseName,
            @AuthenticationMethod = @AuthenticationMethod,
            @CredentialCiphertext = @CredentialCiphertext,
            @DatabaseEngine = @DatabaseEngine,
            @Port = @Port,
            @LoginName = @LoginName,
            @RequiresEncryption = @RequiresEncryption,
            @AllowUntrustedCertificate = @AllowUntrustedCertificate;

        IF @OwnTransaction = 1
            ROLLBACK TRANSACTION;
        ELSE
            ROLLBACK TRANSACTION ValidateConnection;
    END TRY
    BEGIN CATCH
        IF @OwnTransaction = 1 AND XACT_STATE() <> 0
            ROLLBACK TRANSACTION;
        ELSE IF @OwnTransaction = 0 AND XACT_STATE() = 1
            ROLLBACK TRANSACTION ValidateConnection;

        THROW;
    END CATCH;
END;
