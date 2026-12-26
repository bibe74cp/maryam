-- A column of a source table.
-- System-versioned: every change keeps the previous values, when it happened and who made it.
CREATE TABLE [meta].[SourceColumn]
(
    [SourceColumnId]  INT            IDENTITY (1, 1) NOT NULL,
    [SourceTableId]   INT            NOT NULL,
    [ColumnName]      NVARCHAR (128) NOT NULL,
    [DataType]        NVARCHAR (128) NOT NULL,
    [IsNullable]      BIT            NOT NULL,
    [OrdinalPosition] INT            NOT NULL,
    [IsKey]           BIT            NOT NULL CONSTRAINT [DF_SourceColumn_IsKey] DEFAULT (0),
    [IsSynchronized]  BIT            NOT NULL CONSTRAINT [DF_SourceColumn_IsSynchronized] DEFAULT (0),
    [ModifiedBy]      SYSNAME        NOT NULL CONSTRAINT [DF_SourceColumn_ModifiedBy] DEFAULT (SUSER_SNAME()),
    [ValidFrom]       DATETIME2      GENERATED ALWAYS AS ROW START HIDDEN NOT NULL,
    [ValidTo]         DATETIME2      GENERATED ALWAYS AS ROW END HIDDEN NOT NULL,
    PERIOD FOR SYSTEM_TIME ([ValidFrom], [ValidTo]),
    CONSTRAINT [PK_SourceColumn] PRIMARY KEY CLUSTERED ([SourceColumnId]),
    CONSTRAINT [FK_SourceColumn_SourceTable] FOREIGN KEY ([SourceTableId]) REFERENCES [meta].[SourceTable] ([SourceTableId]),
    CONSTRAINT [UQ_SourceColumn_Table_ColumnName] UNIQUE ([SourceTableId], [ColumnName]),
    CONSTRAINT [UQ_SourceColumn_Table_OrdinalPosition] UNIQUE ([SourceTableId], [OrdinalPosition]),
    CONSTRAINT [CK_SourceColumn_OrdinalPosition] CHECK ([OrdinalPosition] > 0),
    CONSTRAINT [CK_SourceColumn_ColumnName_NotBlank] CHECK (LEN(LTRIM(RTRIM([ColumnName]))) > 0),
    CONSTRAINT [CK_SourceColumn_DataType_NotBlank] CHECK (LEN(LTRIM(RTRIM([DataType]))) > 0),
    -- A key column cannot be nullable.
    CONSTRAINT [CK_SourceColumn_Key_NotNullable] CHECK ([IsKey] = 0 OR [IsNullable] = 0)
)
WITH (SYSTEM_VERSIONING = ON (HISTORY_TABLE = [meta].[SourceColumnHistory]));
GO
-- Stamps the user on every update, whatever the way the row is changed.
CREATE TRIGGER [meta].[TR_SourceColumn_StampModifiedBy] ON [meta].[SourceColumn]
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF TRIGGER_NESTLEVEL() > 1 RETURN;

    UPDATE c SET [ModifiedBy] = SUSER_SNAME()
    FROM [meta].[SourceColumn] AS c
    INNER JOIN inserted AS i ON i.[SourceColumnId] = c.[SourceColumnId];
END;
