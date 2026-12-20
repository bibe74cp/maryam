-- A person allowed to sign in to the Maryam web application. Only the hash of the password is stored.
CREATE TABLE [app].[AppUser]
(
    [UserId]       INT            IDENTITY (1, 1) NOT NULL,
    [Username]     NVARCHAR (100) NOT NULL,
    [PasswordHash] VARCHAR (256)  NOT NULL,
    [IsActive]     BIT            NOT NULL CONSTRAINT [DF_AppUser_IsActive] DEFAULT (1),
    [CreatedAt]    DATETIME2      NOT NULL CONSTRAINT [DF_AppUser_CreatedAt] DEFAULT (SYSUTCDATETIME()),
    CONSTRAINT [PK_AppUser] PRIMARY KEY CLUSTERED ([UserId]),
    -- Under the database's case-insensitive collation this also rejects a username differing only by letter case.
    CONSTRAINT [UQ_AppUser_Username] UNIQUE ([Username]),
    CONSTRAINT [CK_AppUser_Username_NotBlank] CHECK (LEN(LTRIM(RTRIM([Username]))) > 0),
    CONSTRAINT [CK_AppUser_PasswordHash_NotBlank] CHECK (LEN(LTRIM(RTRIM([PasswordHash]))) > 0)
);
