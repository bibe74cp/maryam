-- The server on which a client's databases are deployed. Exactly one per client, never shared between clients.
CREATE TABLE [cfg].[Server]
(
    [ClientId]   INT            NOT NULL,
    [ServerName] NVARCHAR (256) NOT NULL,
    CONSTRAINT [PK_Server] PRIMARY KEY CLUSTERED ([ClientId]),
    CONSTRAINT [FK_Server_Client] FOREIGN KEY ([ClientId]) REFERENCES [cfg].[Client] ([ClientId]),
    CONSTRAINT [UQ_Server_ServerName] UNIQUE ([ServerName]),
    CONSTRAINT [CK_Server_ServerName_NotBlank] CHECK (LEN(LTRIM(RTRIM([ServerName]))) > 0)
);
