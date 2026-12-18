-- An error that occurred while an execution was running, optionally in one of its steps.
CREATE TABLE [log].[Error]
(
    [ErrorId]        BIGINT          IDENTITY (1, 1) NOT NULL,
    [ExecutionId]    BIGINT          NOT NULL,
    [StepId]         BIGINT          NULL,
    [LoggedAt]       DATETIME2       NOT NULL CONSTRAINT [DF_Error_LoggedAt] DEFAULT (SYSUTCDATETIME()),
    [ErrorNumber]    INT             NULL,
    [ErrorSeverity]  INT             NULL,
    [ErrorState]     INT             NULL,
    [ErrorProcedure] NVARCHAR (128)  NULL,
    [ErrorLine]      INT             NULL,
    [ErrorMessage]   NVARCHAR (4000) NOT NULL,
    CONSTRAINT [PK_Error] PRIMARY KEY CLUSTERED ([ErrorId]),
    CONSTRAINT [FK_Error_Execution] FOREIGN KEY ([ExecutionId]) REFERENCES [log].[Execution] ([ExecutionId]),
    -- When a step is given it must belong to the same execution (not enforced while StepId is NULL).
    CONSTRAINT [FK_Error_Step] FOREIGN KEY ([StepId], [ExecutionId]) REFERENCES [log].[Step] ([StepId], [ExecutionId])
);
