-- Records the end of a running execution with its outcome (Success or Failure).
CREATE PROCEDURE [log].[EndExecution]
    @ExecutionId BIGINT,
    @Outcome     VARCHAR (10)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);

    IF @Outcome IS NULL OR @Outcome NOT IN ('Success', 'Failure')
    BEGIN
        SET @Message = N'Outcome ''' + ISNULL(@Outcome, N'NULL') + N''' is not valid. Use Success or Failure.';
        THROW 52011, @Message, 1;
    END;

    DECLARE @Current VARCHAR (10) = (SELECT [Outcome] FROM [log].[Execution] WHERE [ExecutionId] = @ExecutionId);

    IF @Current IS NULL
    BEGIN
        SET @Message = N'Execution ' + CONVERT(NVARCHAR (20), @ExecutionId) + N' does not exist.';
        THROW 52012, @Message, 1;
    END;

    IF @Current <> 'Running'
    BEGIN
        SET @Message = N'Execution ' + CONVERT(NVARCHAR (20), @ExecutionId) + N' has already ended with outcome ' + @Current + N'.';
        THROW 52013, @Message, 1;
    END;

    UPDATE [log].[Execution]
    SET [Outcome] = @Outcome, [EndedAt] = SYSUTCDATETIME()
    WHERE [ExecutionId] = @ExecutionId;
END;
