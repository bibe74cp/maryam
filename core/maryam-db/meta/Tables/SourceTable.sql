-- A table (or collection) of a source that the warehouse uses.
-- LandingScope says where its data lands: COMMON means the client's common Landing database (a shared copy of
-- production data read by all environments); ENVIRONMENT means the Landing schema of each environment's warehouse.
-- System-versioned: every change keeps the previous values, when it happened and who made it.
CREATE TABLE [meta].[SourceTable]
(
    [SourceTableId] INT            IDENTITY (1, 1) NOT NULL,
    [SourceId]      INT            NOT NULL,
    [SchemaName]    NVARCHAR (128) NOT NULL,
    [TableName]     NVARCHAR (128) NOT NULL,
    [LandingScope]  VARCHAR (11)   NOT NULL,
    [ModifiedBy]    SYSNAME        NOT NULL CONSTRAINT [DF_SourceTable_ModifiedBy] DEFAULT (SUSER_SNAME()),
    [ValidFrom]     DATETIME2      GENERATED ALWAYS AS ROW START HIDDEN NOT NULL,
    [ValidTo]       DATETIME2      GENERATED ALWAYS AS ROW END HIDDEN NOT NULL,
    PERIOD FOR SYSTEM_TIME ([ValidFrom], [ValidTo]),
    CONSTRAINT [PK_SourceTable] PRIMARY KEY CLUSTERED ([SourceTableId]),
    CONSTRAINT [FK_SourceTable_Source] FOREIGN KEY ([SourceId]) REFERENCES [meta].[Source] ([SourceId]),
    CONSTRAINT [UQ_SourceTable_Source_Schema_Table] UNIQUE ([SourceId], [SchemaName], [TableName]),
    -- Written as OR, in the form SQL Server stores it: with IN, sqlpackage sees a difference and recreates the constraint on every publish.
    CONSTRAINT [CK_SourceTable_LandingScope] CHECK ([LandingScope] = 'ENVIRONMENT' OR [LandingScope] = 'COMMON'),
    CONSTRAINT [CK_SourceTable_SchemaName_NotBlank] CHECK (LEN(LTRIM(RTRIM([SchemaName]))) > 0),
    CONSTRAINT [CK_SourceTable_TableName_NotBlank] CHECK (LEN(LTRIM(RTRIM([TableName]))) > 0)
)
WITH (SYSTEM_VERSIONING = ON (HISTORY_TABLE = [meta].[SourceTableHistory]));
GO
-- Stamps the user on every update, whatever the way the row is changed.
CREATE TRIGGER [meta].[TR_SourceTable_StampModifiedBy] ON [meta].[SourceTable]
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF TRIGGER_NESTLEVEL() > 1 RETURN;

    UPDATE t SET [ModifiedBy] = SUSER_SNAME()
    FROM [meta].[SourceTable] AS t
    INNER JOIN inserted AS i ON i.[SourceTableId] = t.[SourceTableId];
END;
