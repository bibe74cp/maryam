-- Records the end of a running step with its outcome (Success or Failure) and, when it applies, the rows it processed.
CREATE PROCEDURE [log].[EndStep]
    @StepId        BIGINT,
    @Outcome       VARCHAR (10),
    @RowsProcessed BIGINT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);

    IF @Outcome IS NULL OR @Outcome NOT IN ('Success', 'Failure')
    BEGIN
        SET @Message = N'Outcome ''' + ISNULL(@Outcome, N'NULL') + N''' is not valid. Use Success or Failure.';
        THROW 52022, @Message, 1;
    END;

    IF @RowsProcessed < 0
    BEGIN
        SET @Message = N'Rows processed ' + CONVERT(NVARCHAR (20), @RowsProcessed) + N' is not valid: it cannot be negative.';
        THROW 52025, @Message, 1;
    END;

    DECLARE @Current VARCHAR (10) = (SELECT [Outcome] FROM [log].[Step] WHERE [StepId] = @StepId);

    IF @Current IS NULL
    BEGIN
        SET @Message = N'Step ' + CONVERT(NVARCHAR (20), @StepId) + N' does not exist.';
        THROW 52023, @Message, 1;
    END;

    IF @Current <> 'Running'
    BEGIN
        SET @Message = N'Step ' + CONVERT(NVARCHAR (20), @StepId) + N' has already ended with outcome ' + @Current + N'.';
        THROW 52024, @Message, 1;
    END;

    UPDATE [log].[Step]
    SET [Outcome] = @Outcome, [EndedAt] = SYSUTCDATETIME(), [RowsProcessed] = @RowsProcessed
    WHERE [StepId] = @StepId;
END;
