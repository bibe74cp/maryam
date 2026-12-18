EXEC tSQLt.NewTestClass 'ErrorTests';
GO
CREATE PROCEDURE ErrorTests.[Setup]
AS
BEGIN
    EXEC core.SetWarehouseIdentity @ClientCode = 'ACME', @EnvironmentCode = 'QA';
END;
GO
CREATE PROCEDURE ErrorTests.[test an error in a step is recorded with its message and linked to the step and execution, and still reaches the caller]
AS
BEGIN
    DECLARE @ExecutionId BIGINT, @StepId BIGINT, @Reached NVARCHAR (2048) = N'', @ReachedNumber INT = 0;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;
    EXEC log.StartStep @ExecutionId = @ExecutionId, @StepName = N'Load', @StepId = @StepId OUTPUT;

    BEGIN TRY
        SELECT 1 / 0;  -- a system error (8134, divide by zero)
    END TRY
    BEGIN CATCH
        BEGIN TRY
            EXEC log.LogError @ExecutionId = @ExecutionId, @StepId = @StepId;
        END TRY
        BEGIN CATCH
            SET @Reached = ERROR_MESSAGE();
            SET @ReachedNumber = ERROR_NUMBER();
        END CATCH;
    END CATCH;

    -- Still reported to the caller, with the original message (a system error is raised again as error 50000).
    EXEC tSQLt.AssertEquals @Expected = 50000, @Actual = @ReachedNumber;
    IF @Reached NOT LIKE N'%Divide by zero%' EXEC tSQLt.Fail 'The original error should reach the caller, got: ', @Reached;

    -- And recorded, linked to both the step and its execution.
    DECLARE @Rows INT = (SELECT COUNT(*) FROM log.Error WHERE [ExecutionId] = @ExecutionId AND [StepId] = @StepId AND [ErrorNumber] = 8134 AND [ErrorMessage] LIKE N'%Divide by zero%');
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Rows;
END;
GO
CREATE PROCEDURE ErrorTests.[test a custom error keeps its number when raised again]
AS
BEGIN
    DECLARE @ExecutionId BIGINT, @ReachedNumber INT = 0, @ReachedState INT = 0;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;

    BEGIN TRY
        THROW 50123, N'Custom failure with 100% of the rows', 7;
    END TRY
    BEGIN CATCH
        BEGIN TRY EXEC log.LogError @ExecutionId = @ExecutionId; END TRY
        BEGIN CATCH SET @ReachedNumber = ERROR_NUMBER(); SET @ReachedState = ERROR_STATE(); END CATCH;
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 50123, @Actual = @ReachedNumber;
    EXEC tSQLt.AssertEquals @Expected = 7, @Actual = @ReachedState;
END;
GO
CREATE PROCEDURE ErrorTests.[test a percent sign in a system error message survives being raised again]
AS
BEGIN
    DECLARE @ExecutionId BIGINT, @Reached NVARCHAR (2048) = N'';
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;

    BEGIN TRY
        RAISERROR (N'Loaded 100%% of the rows', 16, 1);
    END TRY
    BEGIN CATCH
        BEGIN TRY EXEC log.LogError @ExecutionId = @ExecutionId; END TRY
        BEGIN CATCH SET @Reached = ERROR_MESSAGE(); END CATCH;
    END CATCH;

    EXEC tSQLt.AssertEqualsString @Expected = N'Loaded 100% of the rows', @Actual = @Reached;
END;
GO
CREATE PROCEDURE ErrorTests.[test with rethrow off the error is only logged and the caller can raise the exact original]
AS
BEGIN
    DECLARE @ExecutionId BIGINT, @ReachedNumber INT = 0;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;

    BEGIN TRY
        BEGIN TRY
            SELECT 1 / 0;
        END TRY
        BEGIN CATCH
            EXEC log.LogError @ExecutionId = @ExecutionId, @Rethrow = 0;
            THROW;
        END CATCH;
    END TRY
    BEGIN CATCH
        SET @ReachedNumber = ERROR_NUMBER();
    END CATCH;

    DECLARE @Logged INT = (SELECT COUNT(*) FROM log.Error WHERE [ExecutionId] = @ExecutionId AND [ErrorNumber] = 8134);
    EXEC tSQLt.AssertEquals @Expected = 8134, @Actual = @ReachedNumber;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Logged;
END;
GO
CREATE PROCEDURE ErrorTests.[test the failed step is marked as failed]
AS
BEGIN
    DECLARE @ExecutionId BIGINT, @StepId BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;
    EXEC log.StartStep @ExecutionId = @ExecutionId, @StepName = N'Load', @StepId = @StepId OUTPUT;

    BEGIN TRY
        THROW 50001, N'Boom', 1;
    END TRY
    BEGIN CATCH
        BEGIN TRY EXEC log.LogError @ExecutionId = @ExecutionId, @StepId = @StepId; END TRY
        BEGIN CATCH END CATCH;
    END CATCH;

    DECLARE @Actual VARCHAR (10) = (SELECT [Outcome] FROM log.Step WHERE [StepId] = @StepId);
    EXEC tSQLt.AssertEqualsString @Expected = 'Failure', @Actual = @Actual;
END;
GO
CREATE PROCEDURE ErrorTests.[test an error outside any step is recorded against the execution only]
AS
BEGIN
    DECLARE @ExecutionId BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;

    BEGIN TRY
        THROW 50002, N'Setup failed', 1;
    END TRY
    BEGIN CATCH
        BEGIN TRY EXEC log.LogError @ExecutionId = @ExecutionId; END TRY
        BEGIN CATCH END CATCH;
    END CATCH;

    DECLARE @Actual NVARCHAR (200) = (SELECT CONCAT([ErrorNumber], N':', [ErrorMessage], N':', ISNULL(CONVERT(NVARCHAR (20), [StepId]), N'no step')) FROM log.Error WHERE [ExecutionId] = @ExecutionId);
    EXEC tSQLt.AssertEqualsString @Expected = N'50002:Setup failed:no step', @Actual = @Actual;
END;
GO
CREATE PROCEDURE ErrorTests.[test the original error is raised even when the logging itself fails]
AS
BEGIN
    DECLARE @Reached NVARCHAR (2048) = N'';

    BEGIN TRY
        THROW 50003, N'Original failure', 1;
    END TRY
    BEGIN CATCH
        BEGIN TRY
            EXEC log.LogError @ExecutionId = 999999;  -- no such execution: the insert fails
        END TRY
        BEGIN CATCH
            SET @Reached = ERROR_MESSAGE();
        END CATCH;
    END CATCH;

    EXEC tSQLt.AssertEqualsString @Expected = N'Original failure', @Actual = @Reached;
END;
GO
CREATE PROCEDURE ErrorTests.[test logging cannot be called outside a catch block]
AS
BEGIN
    DECLARE @ExecutionId BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%must be called from a CATCH block%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC log.LogError @ExecutionId = @ExecutionId;
END;
GO
CREATE PROCEDURE ErrorTests.[test a step of another execution cannot be used]
AS
BEGIN
    DECLARE @E1 BIGINT, @E2 BIGINT, @StepOfE2 BIGINT;
    EXEC log.StartExecution @ExecutionName = N'First', @ExecutionId = @E1 OUTPUT;
    EXEC log.StartExecution @ExecutionName = N'Second', @ExecutionId = @E2 OUTPUT;
    EXEC log.StartStep @ExecutionId = @E2, @StepName = N'B', @StepId = @StepOfE2 OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%FK_Error_Step%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO log.Error ([ExecutionId], [StepId], [ErrorMessage]) VALUES (@E1, @StepOfE2, N'mismatch');
END;
GO
