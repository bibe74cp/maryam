CREATE TABLE [cfg].[Client]
(
    [ClientId]    INT            IDENTITY (1, 1) NOT NULL,
    [ClientCode]  VARCHAR (30)   NOT NULL,
    [DisplayName] NVARCHAR (100) NOT NULL,
    CONSTRAINT [PK_Client] PRIMARY KEY CLUSTERED ([ClientId]),
    CONSTRAINT [UQ_Client_ClientCode] UNIQUE ([ClientCode]),
    -- Usable unquoted in SQL Server object names. Characters are listed rather than given as ranges, because with
    -- a non-binary collation a range such as A-Z also matches accented letters. It is also written the way SQL Server
    -- stores it (NOT before the column), or sqlpackage recreates the constraint on every publish.
    CONSTRAINT [CK_Client_ClientCode_Format] CHECK (
        [ClientCode] LIKE '[ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_]%'
        AND NOT [ClientCode] LIKE '%[^ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_]%'),
    CONSTRAINT [CK_Client_DisplayName_NotBlank] CHECK (LEN(LTRIM(RTRIM([DisplayName]))) > 0)
);
