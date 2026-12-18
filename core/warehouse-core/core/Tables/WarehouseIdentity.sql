-- Says which client and environment this warehouse database belongs to. The same core is deployed into every
-- warehouse, so this is data, not part of the build. At most one row can exist.
CREATE TABLE [core].[WarehouseIdentity]
(
    [IdentityId]      TINYINT     NOT NULL CONSTRAINT [DF_WarehouseIdentity_IdentityId] DEFAULT (1),
    [ClientCode]      VARCHAR (30) NOT NULL,
    [EnvironmentCode] VARCHAR (4)  NOT NULL,
    [RecordedAt]      DATETIME2    NOT NULL CONSTRAINT [DF_WarehouseIdentity_RecordedAt] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [PK_WarehouseIdentity] PRIMARY KEY CLUSTERED ([IdentityId]),
    CONSTRAINT [CK_WarehouseIdentity_SingleRow] CHECK ([IdentityId] = 1),
    -- The same format rules as the client code in the Maryam database.
    CONSTRAINT [CK_WarehouseIdentity_ClientCode_Format] CHECK (
        [ClientCode] COLLATE Latin1_General_BIN2 LIKE '[A-Za-z_]%'
        AND [ClientCode] COLLATE Latin1_General_BIN2 NOT LIKE '%[^A-Za-z0-9_]%'),
    CONSTRAINT [CK_WarehouseIdentity_EnvironmentCode] CHECK ([EnvironmentCode] COLLATE Latin1_General_BIN2 IN ('DEV', 'QA', 'PROD'))
);
