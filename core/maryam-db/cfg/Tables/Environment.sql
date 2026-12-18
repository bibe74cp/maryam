-- The only three environments a client warehouse can have.
CREATE TABLE [cfg].[Environment]
(
    [EnvironmentCode] VARCHAR (4)    NOT NULL,
    [EnvironmentName] NVARCHAR (50)  NOT NULL,
    [SortOrder]       TINYINT        NOT NULL,
    CONSTRAINT [PK_Environment] PRIMARY KEY CLUSTERED ([EnvironmentCode]),
    CONSTRAINT [UQ_Environment_SortOrder] UNIQUE ([SortOrder]),
    CONSTRAINT [CK_Environment_EnvironmentCode] CHECK ([EnvironmentCode] COLLATE Latin1_General_BIN2 IN ('DEV', 'QA', 'PROD'))
);
