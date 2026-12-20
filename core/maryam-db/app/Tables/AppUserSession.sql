-- A signed-in session. The cookie token is never stored: the key is its SHA-256 hash.
CREATE TABLE [app].[AppUserSession]
(
    [TokenHash] BINARY (32)  NOT NULL,
    [UserId]    INT          NOT NULL,
    [CreatedAt] DATETIME2    NOT NULL CONSTRAINT [DF_AppUserSession_CreatedAt] DEFAULT (SYSUTCDATETIME()),
    [ExpiresAt] DATETIME2    NOT NULL,
    CONSTRAINT [PK_AppUserSession] PRIMARY KEY CLUSTERED ([TokenHash]),
    CONSTRAINT [FK_AppUserSession_AppUser] FOREIGN KEY ([UserId]) REFERENCES [app].[AppUser] ([UserId])
);
GO
CREATE NONCLUSTERED INDEX [IX_AppUserSession_UserId]
    ON [app].[AppUserSession] ([UserId]);
GO
CREATE NONCLUSTERED INDEX [IX_AppUserSession_ExpiresAt]
    ON [app].[AppUserSession] ([ExpiresAt]);
