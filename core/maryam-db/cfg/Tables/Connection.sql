-- How to reach a database of a client, for the warehouse or for a source. Secret credentials are stored as
-- application-encrypted bytes. CredentialRef is retained only as a legacy marker for existing rows.
-- The latest test of the connection is kept in the LastTest* columns; they are cleared whenever a value used to
-- reach the database changes.
CREATE TABLE [cfg].[Connection]
(
    [ConnectionId]              INT            IDENTITY (1, 1) NOT NULL,
    [ClientId]                  INT            NOT NULL,
    [ConnectionName]            NVARCHAR (100) NOT NULL,
    [ServerName]                NVARCHAR (256) NOT NULL,
    [DatabaseName]              NVARCHAR (128) NULL,
    [AuthenticationMethod]      VARCHAR (20)   NOT NULL,
    [CredentialRef]             NVARCHAR (400) NULL,
    [CredentialCiphertext]      VARBINARY (MAX) NULL,
    -- Script.PostDeployment.sql fills it for Secret rows recorded before it existed, before the checks below are
    -- verified against existing data.
    [LoginName]                 NVARCHAR (128) NULL,
    -- Spelled like meta.Source.SourceType.
    [DatabaseEngine]            VARCHAR (20)   CONSTRAINT [DF_Connection_DatabaseEngine] DEFAULT ('SQL Server') NOT NULL,
    -- NULL means the engine's default port (1433 for SQL Server, 5432 for PostgreSQL).
    [Port]                      INT            NULL,
    [RequiresEncryption]        BIT            CONSTRAINT [DF_Connection_RequiresEncryption] DEFAULT ((1)) NOT NULL,
    [AllowUntrustedCertificate] BIT            CONSTRAINT [DF_Connection_AllowUntrustedCertificate] DEFAULT ((0)) NOT NULL,
    -- UTC time of the latest test; NULL means the connection is untested.
    [LastTestedTs]              DATETIME2 (0)  NULL,
    [LastTestStatus]            VARCHAR (10)   NULL,
    [LastTestFailureCategory]   VARCHAR (30)   NULL,
    -- The server version on success, a message without secrets on failure.
    [LastTestMessage]           NVARCHAR (400) NULL,
    CONSTRAINT [PK_Connection] PRIMARY KEY CLUSTERED ([ConnectionId]),
    CONSTRAINT [FK_Connection_Client] FOREIGN KEY ([ClientId]) REFERENCES [cfg].[Client] ([ClientId]),
    CONSTRAINT [UQ_Connection_Client_ConnectionName] UNIQUE ([ClientId], [ConnectionName]),
    -- Lets a source reference its connection together with its client, so it cannot use another client's connection.
    CONSTRAINT [UQ_Connection_Connection_Client] UNIQUE ([ConnectionId], [ClientId]),
    -- Written as OR, in the form SQL Server stores it: with IN, sqlpackage sees a difference and recreates the constraint on every publish.
    CONSTRAINT [CK_Connection_AuthenticationMethod] CHECK ([AuthenticationMethod] = 'Secret' OR [AuthenticationMethod] = 'ManagedIdentity' OR [AuthenticationMethod] = 'Integrated'),
    -- Secret connections have either a legacy reference or non-empty encrypted bytes, never both.
    CONSTRAINT [CK_Connection_Credential_Presence] CHECK (
        ([AuthenticationMethod] = 'Secret' AND (
            ([CredentialCiphertext] IS NOT NULL AND DATALENGTH([CredentialCiphertext]) > 0 AND [CredentialRef] IS NULL)
            OR ([CredentialCiphertext] IS NULL AND [CredentialRef] IS NOT NULL)))
        OR ([AuthenticationMethod] <> 'Secret' AND [CredentialCiphertext] IS NULL AND [CredentialRef] IS NULL)),
    -- A reference looks like scheme://path and holds no spaces, so a password cannot be typed in its place.
    -- Written the way SQL Server stores it (no ranges, no parentheses), or sqlpackage recreates it on every publish.
    CONSTRAINT [CK_Connection_CredentialRef_Format] CHECK (
        [CredentialRef] IS NULL
        OR [CredentialRef] LIKE '[abcdefghijklmnopqrstuvwxyz]%://_%'
            AND NOT [CredentialRef] LIKE '%[^ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+._:/@#~%-]%'),
    CONSTRAINT [CK_Connection_ServerName_NotBlank] CHECK (LEN(LTRIM(RTRIM([ServerName]))) > 0),
    CONSTRAINT [CK_Connection_DatabaseEngine] CHECK ([DatabaseEngine] = 'SQL Server' OR [DatabaseEngine] = 'PostgreSQL'),
    -- Integrated (Windows) authentication exists only for SQL Server.
    CONSTRAINT [CK_Connection_Engine_AuthenticationMethod] CHECK ([DatabaseEngine] <> 'PostgreSQL' OR [AuthenticationMethod] <> 'Integrated'),
    CONSTRAINT [CK_Connection_Port] CHECK ([Port] IS NULL OR [Port] >= 1 AND [Port] <= 65535),
    -- A login name, not blank, is recorded exactly for user and password (Secret) authentication.
    CONSTRAINT [CK_Connection_LoginName] CHECK (
        ([AuthenticationMethod] = 'Secret' AND [LoginName] IS NOT NULL AND LEN(LTRIM(RTRIM([LoginName]))) > 0)
        OR ([AuthenticationMethod] <> 'Secret' AND [LoginName] IS NULL)),
    CONSTRAINT [CK_Connection_LastTestStatus] CHECK ([LastTestStatus] IS NULL OR [LastTestStatus] = 'Succeeded' OR [LastTestStatus] = 'Failed'),
    CONSTRAINT [CK_Connection_LastTestFailureCategory] CHECK (
        [LastTestFailureCategory] IS NULL
        OR [LastTestFailureCategory] = 'Unreachable' OR [LastTestFailureCategory] = 'LoginFailed'
        OR [LastTestFailureCategory] = 'DatabaseNotFound' OR [LastTestFailureCategory] = 'Timeout'
        OR [LastTestFailureCategory] = 'Encryption' OR [LastTestFailureCategory] = 'UnsupportedAuthentication'
        OR [LastTestFailureCategory] = 'Other'),
    -- Untested: no test values at all. Succeeded: a time and no category. Failed: a time and a category.
    -- The IS NOT NULL tests matter: a comparison with NULL is unknown, and a check lets an unknown result pass.
    CONSTRAINT [CK_Connection_LastTest] CHECK (
        ([LastTestedTs] IS NULL AND [LastTestStatus] IS NULL AND [LastTestFailureCategory] IS NULL AND [LastTestMessage] IS NULL)
        OR ([LastTestedTs] IS NOT NULL AND [LastTestStatus] IS NOT NULL AND [LastTestStatus] = 'Succeeded' AND [LastTestFailureCategory] IS NULL)
        OR ([LastTestedTs] IS NOT NULL AND [LastTestStatus] IS NOT NULL AND [LastTestStatus] = 'Failed' AND [LastTestFailureCategory] IS NOT NULL))
);
