-- One run of a load or procedure in this warehouse. ClientCode and EnvironmentCode come from
-- core.WarehouseIdentity when the execution starts, so every execution says where it ran.
CREATE TABLE [log].[Execution]
(
    [ExecutionId]     BIGINT         IDENTITY (1, 1) NOT NULL,
    [ClientCode]      VARCHAR (30)   NOT NULL,
    [EnvironmentCode] VARCHAR (4)    NOT NULL,
    [ExecutionName]   NVARCHAR (200) NOT NULL,
    [StartedAt]       DATETIME2      NOT NULL CONSTRAINT [DF_Execution_StartedAt] DEFAULT (SYSUTCDATETIME()),
    [EndedAt]         DATETIME2      NULL,
    [Outcome]         VARCHAR (10)   NOT NULL CONSTRAINT [DF_Execution_Outcome] DEFAULT ('Running'),
    CONSTRAINT [PK_Execution] PRIMARY KEY CLUSTERED ([ExecutionId]),
    CONSTRAINT [CK_Execution_Outcome] CHECK ([Outcome] IN ('Running', 'Success', 'Failure')),
    -- An execution has an end time exactly when it is no longer running.
    CONSTRAINT [CK_Execution_EndedAt] CHECK (
        ([Outcome] = 'Running' AND [EndedAt] IS NULL)
        OR ([Outcome] <> 'Running' AND [EndedAt] IS NOT NULL AND [EndedAt] >= [StartedAt])),
    CONSTRAINT [CK_Execution_ExecutionName_NotBlank] CHECK (LEN(LTRIM(RTRIM([ExecutionName]))) > 0)
);
GO
CREATE NONCLUSTERED INDEX [IX_Execution_StartedAt] ON [log].[Execution] ([StartedAt] DESC);
