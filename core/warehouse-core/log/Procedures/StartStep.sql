-- Records the start of a step of a running execution. Steps are numbered 1, 2, 3... in the order they start.
CREATE PROCEDURE [log].[StartStep]
    @ExecutionId BIGINT,
    @StepName    NVARCHAR (200),
    @StepId      BIGINT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @Outcome VARCHAR (10) = (SELECT [Outcome] FROM [log].[Execution] WHERE [ExecutionId] = @ExecutionId);

    IF @Outcome IS NULL
    BEGIN
        SET @Message = N'Execution ' + CONVERT(NVARCHAR (20), @ExecutionId) + N' does not exist.';
        THROW 52020, @Message, 1;
    END;

    IF @Outcome <> 'Running'
    BEGIN
        SET @Message = N'Execution ' + CONVERT(NVARCHAR (20), @ExecutionId) + N' has already ended with outcome ' + @Outcome + N'; no steps can be added.';
        THROW 52021, @Message, 1;
    END;

    INSERT INTO [log].[Step] ([ExecutionId], [StepNumber], [StepName])
    SELECT @ExecutionId, ISNULL(MAX([StepNumber]), 0) + 1, @StepName
    FROM [log].[Step] WITH (UPDLOCK, HOLDLOCK)
    WHERE [ExecutionId] = @ExecutionId;

    SET @StepId = SCOPE_IDENTITY();
END;
