-- Records the error being handled by the calling CATCH block against its execution (and step), then raises
-- the original error again, so a logged failure still fails the caller. If the logging itself fails, the original
-- error is still raised: logging never hides a failure.
--
-- Re-raising keeps the original message and state. A parameterless THROW only works inside a CATCH block of its
-- own procedure, so here the original error number is kept for custom errors (50000 and above) and becomes
-- 50000 for system errors; the original number is always stored in log.Error. To raise the exact original error,
-- pass @Rethrow = 0 and put a THROW; after the call.
--
-- Call it from a CATCH block, after rolling back any transaction, so the log row survives the rollback:
--     BEGIN CATCH
--         IF @@TRANCOUNT > 0 ROLLBACK;
--         EXEC [log].[LogError] @ExecutionId = @ExecutionId, @StepId = @StepId;
--     END CATCH;
CREATE PROCEDURE [log].[LogError]
    @ExecutionId BIGINT,
    @StepId      BIGINT = NULL,
    @Rethrow     BIT = 1
AS
BEGIN
    SET NOCOUNT ON;

    IF ERROR_NUMBER() IS NULL
        THROW 52030, N'log.LogError must be called from a CATCH block.', 1;

    -- Keep the original error: the CATCH block below would replace what the ERROR_ functions return.
    DECLARE @Number INT = ERROR_NUMBER();
    DECLARE @Severity INT = ERROR_SEVERITY();
    DECLARE @State INT = ERROR_STATE();
    DECLARE @Procedure NVARCHAR (128) = ERROR_PROCEDURE();
    DECLARE @Line INT = ERROR_LINE();
    DECLARE @Message NVARCHAR (4000) = ERROR_MESSAGE();

    BEGIN TRY
        INSERT INTO [log].[Error] ([ExecutionId], [StepId], [ErrorNumber], [ErrorSeverity], [ErrorState], [ErrorProcedure], [ErrorLine], [ErrorMessage])
        VALUES (@ExecutionId, @StepId, @Number, @Severity, @State, @Procedure, @Line, @Message);

        IF @StepId IS NOT NULL
            UPDATE [log].[Step]
            SET [Outcome] = 'Failure', [EndedAt] = SYSUTCDATETIME()
            WHERE [StepId] = @StepId AND [Outcome] = 'Running';
    END TRY
    BEGIN CATCH
        -- Logging failed (for example an unknown execution). Fall through to raise the original error.
        DECLARE @Ignored INT = 0;
    END CATCH;

    IF @Rethrow = 0
        RETURN;

    -- THROW formats its message like RAISERROR does, so a % is doubled; the message is cut to keep it within the 2048-character limit.
    IF @Number >= 50000
    BEGIN
        DECLARE @Escaped NVARCHAR (2048) = REPLACE(LEFT(@Message, 1000), N'%', N'%%');
        THROW @Number, @Escaped, @State;
    END;

    -- RAISERROR cannot use severities above 18 without extra rights; the message is passed as an argument so a '%' in it is kept.
    DECLARE @RaiseSeverity INT = CASE WHEN @Severity BETWEEN 11 AND 18 THEN @Severity ELSE 16 END;
    RAISERROR (N'%s', @RaiseSeverity, @State, @Message);
END;
