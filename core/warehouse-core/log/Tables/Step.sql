-- A step of an execution, numbered in the order the steps started.
CREATE TABLE [log].[Step]
(
    [StepId]        BIGINT         IDENTITY (1, 1) NOT NULL,
    [ExecutionId]   BIGINT         NOT NULL,
    [StepNumber]    INT            NOT NULL,
    [StepName]      NVARCHAR (200) NOT NULL,
    [StartedAt]     DATETIME2      NOT NULL CONSTRAINT [DF_Step_StartedAt] DEFAULT (SYSUTCDATETIME()),
    [EndedAt]       DATETIME2      NULL,
    [Outcome]       VARCHAR (10)   NOT NULL CONSTRAINT [DF_Step_Outcome] DEFAULT ('Running'),
    [RowsProcessed] BIGINT         NULL,
    CONSTRAINT [PK_Step] PRIMARY KEY CLUSTERED ([StepId]),
    CONSTRAINT [FK_Step_Execution] FOREIGN KEY ([ExecutionId]) REFERENCES [log].[Execution] ([ExecutionId]),
    CONSTRAINT [UQ_Step_Execution_StepNumber] UNIQUE ([ExecutionId], [StepNumber]),
    -- Lets an error refer to a step together with its execution, so both always belong together.
    CONSTRAINT [UQ_Step_Step_Execution] UNIQUE ([StepId], [ExecutionId]),
    CONSTRAINT [CK_Step_StepNumber] CHECK ([StepNumber] > 0),
    CONSTRAINT [CK_Step_Outcome] CHECK ([Outcome] IN ('Running', 'Success', 'Failure')),
    CONSTRAINT [CK_Step_EndedAt] CHECK (
        ([Outcome] = 'Running' AND [EndedAt] IS NULL)
        OR ([Outcome] <> 'Running' AND [EndedAt] IS NOT NULL AND [EndedAt] >= [StartedAt])),
    CONSTRAINT [CK_Step_RowsProcessed] CHECK ([RowsProcessed] IS NULL OR [RowsProcessed] >= 0),
    CONSTRAINT [CK_Step_StepName_NotBlank] CHECK (LEN(LTRIM(RTRIM([StepName]))) > 0)
);
