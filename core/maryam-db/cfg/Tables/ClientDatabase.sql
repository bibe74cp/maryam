-- A database of a client, on the client's server: either the warehouse of one environment
-- or the single common Landing database shared by all environments.
CREATE TABLE [cfg].[ClientDatabase]
(
    [DatabaseId]      INT            IDENTITY (1, 1) NOT NULL,
    [ClientId]        INT            NOT NULL,
    [DatabaseName]    NVARCHAR (128) NOT NULL,
    [DatabaseRole]    VARCHAR (15)   NOT NULL,
    [EnvironmentCode] VARCHAR (4)    NULL,
    CONSTRAINT [PK_ClientDatabase] PRIMARY KEY CLUSTERED ([DatabaseId]),
    -- A client needs its server recorded before its databases can be described.
    CONSTRAINT [FK_ClientDatabase_Server] FOREIGN KEY ([ClientId]) REFERENCES [cfg].[Server] ([ClientId]),
    CONSTRAINT [FK_ClientDatabase_Environment] FOREIGN KEY ([EnvironmentCode]) REFERENCES [cfg].[Environment] ([EnvironmentCode]),
    -- A client has one server, so a name is unique per server.
    CONSTRAINT [UQ_ClientDatabase_Client_DatabaseName] UNIQUE ([ClientId], [DatabaseName]),
    -- Written as OR, in the form SQL Server stores it: with IN, sqlpackage sees a difference and recreates the constraint on every publish.
    CONSTRAINT [CK_ClientDatabase_DatabaseRole] CHECK ([DatabaseRole] = 'COMMON_LANDING' OR [DatabaseRole] = 'WAREHOUSE'),
    CONSTRAINT [CK_ClientDatabase_Role_Environment] CHECK (
        ([DatabaseRole] = 'WAREHOUSE' AND [EnvironmentCode] IS NOT NULL)
        OR ([DatabaseRole] = 'COMMON_LANDING' AND [EnvironmentCode] IS NULL)),
    CONSTRAINT [CK_ClientDatabase_DatabaseName_NotBlank] CHECK (LEN(LTRIM(RTRIM([DatabaseName]))) > 0)
);
GO
-- One warehouse database per environment of a client.
CREATE UNIQUE NONCLUSTERED INDEX [UQ_ClientDatabase_Client_Environment]
    ON [cfg].[ClientDatabase] ([ClientId], [EnvironmentCode])
    WHERE [EnvironmentCode] IS NOT NULL;
GO
-- Exactly one common Landing database per client.
CREATE UNIQUE NONCLUSTERED INDEX [UQ_ClientDatabase_Client_CommonLanding]
    ON [cfg].[ClientDatabase] ([ClientId])
    WHERE [DatabaseRole] = 'COMMON_LANDING';
