-- A system a client's warehouse reads from, reached through one of the client's connections.
-- System-versioned: every change keeps the previous values, when it happened and who made it.
CREATE TABLE [meta].[Source]
(
    [SourceId]     INT            IDENTITY (1, 1) NOT NULL,
    [ClientId]     INT            NOT NULL,
    [SourceName]   NVARCHAR (100) NOT NULL,
    [SourceType]   VARCHAR (20)   NOT NULL,
    [ConnectionId] INT            NOT NULL,
    [ModifiedBy]   SYSNAME        NOT NULL CONSTRAINT [DF_Source_ModifiedBy] DEFAULT (SUSER_SNAME()),
    [ValidFrom]    DATETIME2      GENERATED ALWAYS AS ROW START HIDDEN NOT NULL,
    [ValidTo]      DATETIME2      GENERATED ALWAYS AS ROW END HIDDEN NOT NULL,
    PERIOD FOR SYSTEM_TIME ([ValidFrom], [ValidTo]),
    CONSTRAINT [PK_Source] PRIMARY KEY CLUSTERED ([SourceId]),
    CONSTRAINT [FK_Source_Client] FOREIGN KEY ([ClientId]) REFERENCES [cfg].[Client] ([ClientId]),
    -- The connection must belong to the same client as the source.
    CONSTRAINT [FK_Source_Connection] FOREIGN KEY ([ConnectionId], [ClientId]) REFERENCES [cfg].[Connection] ([ConnectionId], [ClientId]),
    CONSTRAINT [UQ_Source_Client_SourceName] UNIQUE ([ClientId], [SourceName]),
    CONSTRAINT [UQ_Source_Source_Client] UNIQUE ([SourceId], [ClientId]),
    -- Written as OR, in the form SQL Server stores it: with IN, sqlpackage sees a difference and recreates the constraint on every publish.
    CONSTRAINT [CK_Source_SourceType] CHECK ([SourceType] = 'Salesforce' OR [SourceType] = 'Azure' OR [SourceType] = 'MongoDB' OR [SourceType] = 'PostgreSQL' OR [SourceType] = 'SQL Server'),
    CONSTRAINT [CK_Source_SourceName_NotBlank] CHECK (LEN(LTRIM(RTRIM([SourceName]))) > 0)
)
WITH (SYSTEM_VERSIONING = ON (HISTORY_TABLE = [meta].[SourceHistory]));
GO
-- Stamps the user on every update, whatever the way the row is changed.
CREATE TRIGGER [meta].[TR_Source_StampModifiedBy] ON [meta].[Source]
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF TRIGGER_NESTLEVEL() > 1 RETURN;

    UPDATE s SET [ModifiedBy] = SUSER_SNAME()
    FROM [meta].[Source] AS s
    INNER JOIN inserted AS i ON i.[SourceId] = s.[SourceId];
END;
