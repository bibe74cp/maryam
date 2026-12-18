-- How to reach a database of a client, for the warehouse or for a source. Secrets are never stored,
-- only a reference to where the secret is kept (for example keyvault://vault-name/secret-name).
CREATE TABLE [cfg].[Connection]
(
    [ConnectionId]         INT            IDENTITY (1, 1) NOT NULL,
    [ClientId]             INT            NOT NULL,
    [ConnectionName]       NVARCHAR (100) NOT NULL,
    [ServerName]           NVARCHAR (256) NOT NULL,
    [DatabaseName]         NVARCHAR (128) NULL,
    [AuthenticationMethod] VARCHAR (20)   NOT NULL,
    [CredentialRef]        NVARCHAR (400) NULL,
    CONSTRAINT [PK_Connection] PRIMARY KEY CLUSTERED ([ConnectionId]),
    CONSTRAINT [FK_Connection_Client] FOREIGN KEY ([ClientId]) REFERENCES [cfg].[Client] ([ClientId]),
    CONSTRAINT [UQ_Connection_Client_ConnectionName] UNIQUE ([ClientId], [ConnectionName]),
    -- Lets a source reference its connection together with its client, so it cannot use another client's connection.
    CONSTRAINT [UQ_Connection_Connection_Client] UNIQUE ([ConnectionId], [ClientId]),
    -- Written as OR, in the form SQL Server stores it: with IN, sqlpackage sees a difference and recreates the constraint on every publish.
    CONSTRAINT [CK_Connection_AuthenticationMethod] CHECK ([AuthenticationMethod] = 'Secret' OR [AuthenticationMethod] = 'ManagedIdentity' OR [AuthenticationMethod] = 'Integrated'),
    -- A credential reference is required exactly when the authentication needs a secret.
    CONSTRAINT [CK_Connection_CredentialRef_Presence] CHECK (
        ([AuthenticationMethod] = 'Secret' AND [CredentialRef] IS NOT NULL)
        OR ([AuthenticationMethod] <> 'Secret' AND [CredentialRef] IS NULL)),
    -- A reference looks like scheme://path and holds no spaces, so a password cannot be typed in its place.
    -- Written the way SQL Server stores it (no ranges, no parentheses), or sqlpackage recreates it on every publish.
    CONSTRAINT [CK_Connection_CredentialRef_Format] CHECK (
        [CredentialRef] IS NULL
        OR [CredentialRef] LIKE '[abcdefghijklmnopqrstuvwxyz]%://_%'
            AND NOT [CredentialRef] LIKE '%[^ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+._:/@#~%-]%'),
    CONSTRAINT [CK_Connection_ServerName_NotBlank] CHECK (LEN(LTRIM(RTRIM([ServerName]))) > 0)
);
