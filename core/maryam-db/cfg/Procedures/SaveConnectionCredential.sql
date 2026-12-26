-- Saves a password after a successful schema discovery. The caller supplies only authenticated ciphertext.
CREATE PROCEDURE [cfg].[SaveConnectionCredential]
    @ConnectionId         INT,
    @CredentialCiphertext VARBINARY (MAX)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @AuthenticationMethod VARCHAR (20) =
        (SELECT [AuthenticationMethod] FROM [cfg].[Connection] WHERE [ConnectionId] = @ConnectionId);

    IF @AuthenticationMethod IS NULL
    BEGIN
        SET @Message = N'Connection ''' + ISNULL(CAST(@ConnectionId AS NVARCHAR (20)), N'NULL') + N''' does not exist.';
        THROW 51904, @Message, 1;
    END;

    IF @AuthenticationMethod <> 'Secret' OR @CredentialCiphertext IS NULL OR DATALENGTH(@CredentialCiphertext) = 0
    BEGIN
        SET @Message = N'Connection credentials can be saved only as non-empty encrypted bytes for Secret authentication.';
        THROW 51023, @Message, 1;
    END;

    UPDATE [cfg].[Connection]
    SET [CredentialCiphertext] = @CredentialCiphertext,
        [CredentialRef] = NULL
    WHERE [ConnectionId] = @ConnectionId;
END;
