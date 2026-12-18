CREATE TABLE [cfg].[Client]
(
    [ClientId]    INT            IDENTITY (1, 1) NOT NULL,
    [ClientCode]  VARCHAR (30)   NOT NULL,
    [DisplayName] NVARCHAR (100) NOT NULL,
    CONSTRAINT [PK_Client] PRIMARY KEY CLUSTERED ([ClientId]),
    CONSTRAINT [UQ_Client_ClientCode] UNIQUE ([ClientCode]),
    -- Usable unquoted in SQL Server object names. The binary collation makes the ranges plain code-point ranges.
    CONSTRAINT [CK_Client_ClientCode_Format] CHECK (
        [ClientCode] COLLATE Latin1_General_BIN2 LIKE '[A-Za-z_]%'
        AND [ClientCode] COLLATE Latin1_General_BIN2 NOT LIKE '%[^A-Za-z0-9_]%'),
    CONSTRAINT [CK_Client_DisplayName_NotBlank] CHECK (LEN(LTRIM(RTRIM([DisplayName]))) > 0)
);
