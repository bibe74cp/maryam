-- The only three environments a client warehouse can have.
CREATE TABLE [cfg].[Environment]
(
    [EnvironmentCode] VARCHAR (4)    NOT NULL,
    [EnvironmentName] NVARCHAR (50)  NOT NULL,
    [SortOrder]       TINYINT        NOT NULL,
    CONSTRAINT [PK_Environment] PRIMARY KEY CLUSTERED ([EnvironmentCode]),
    CONSTRAINT [UQ_Environment_SortOrder] UNIQUE ([SortOrder]),
    -- Written as OR, in the form SQL Server stores it: with IN, sqlpackage sees a difference and recreates the constraint on every publish.
    CONSTRAINT [CK_Environment_EnvironmentCode] CHECK ([EnvironmentCode] = 'PROD' OR [EnvironmentCode] = 'QA' OR [EnvironmentCode] = 'DEV')
);
