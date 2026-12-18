EXEC tSQLt.NewTestClass 'StepTests';
GO
CREATE PROCEDURE StepTests.[Setup]
AS
BEGIN
    EXEC core.SetWarehouseIdentity @ClientCode = 'ACME', @EnvironmentCode = 'QA';
END;
GO
CREATE PROCEDURE StepTests.[test three steps keep their order and are linked to the execution]
AS
BEGIN
    DECLARE @ExecutionId BIGINT, @Step1 BIGINT, @Step2 BIGINT, @Step3 BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;

    EXEC log.StartStep @ExecutionId = @ExecutionId, @StepName = N'Extract', @StepId = @Step1 OUTPUT;
    EXEC log.EndStep @StepId = @Step1, @Outcome = 'Success', @RowsProcessed = 1000;
    EXEC log.StartStep @ExecutionId = @ExecutionId, @StepName = N'Transform', @StepId = @Step2 OUTPUT;
    EXEC log.EndStep @StepId = @Step2, @Outcome = 'Success', @RowsProcessed = 990;
    EXEC log.StartStep @ExecutionId = @ExecutionId, @StepName = N'Load', @StepId = @Step3 OUTPUT;
    EXEC log.EndStep @StepId = @Step3, @Outcome = 'Success', @RowsProcessed = 990;

    DECLARE @Actual NVARCHAR (400) =
        (SELECT STRING_AGG(CONCAT([StepNumber], N':', [StepName], N':', [RowsProcessed], N':', [ExecutionId]), ',') WITHIN GROUP (ORDER BY [StepNumber])
         FROM log.Step);
    DECLARE @Expected NVARCHAR (400) = CONCAT(N'1:Extract:1000:', @ExecutionId, N',2:Transform:990:', @ExecutionId, N',3:Load:990:', @ExecutionId);
    EXEC tSQLt.AssertEqualsString @Expected = @Expected, @Actual = @Actual;
END;
GO
CREATE PROCEDURE StepTests.[test step numbers restart for each execution]
AS
BEGIN
    DECLARE @E1 BIGINT, @E2 BIGINT;
    EXEC log.StartExecution @ExecutionName = N'First', @ExecutionId = @E1 OUTPUT;
    EXEC log.StartExecution @ExecutionName = N'Second', @ExecutionId = @E2 OUTPUT;
    EXEC log.StartStep @ExecutionId = @E1, @StepName = N'A';
    EXEC log.StartStep @ExecutionId = @E1, @StepName = N'B';
    EXEC log.StartStep @ExecutionId = @E2, @StepName = N'C';

    DECLARE @Actual INT = (SELECT [StepNumber] FROM log.Step WHERE [StepName] = N'C');
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Actual;
END;
GO
CREATE PROCEDURE StepTests.[test a step records its outcome, its end time and optionally its rows]
AS
BEGIN
    DECLARE @ExecutionId BIGINT, @StepId BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;
    EXEC log.StartStep @ExecutionId = @ExecutionId, @StepName = N'Cleanup', @StepId = @StepId OUTPUT;
    EXEC log.EndStep @StepId = @StepId, @Outcome = 'Failure';

    DECLARE @Actual NVARCHAR (100) = (SELECT CONCAT([Outcome], N':', CASE WHEN [EndedAt] IS NOT NULL THEN N'ended' END, N':', ISNULL(CONVERT(NVARCHAR (20), [RowsProcessed]), N'none'))
                                      FROM log.Step WHERE [StepId] = @StepId);
    EXEC tSQLt.AssertEqualsString @Expected = N'Failure:ended:none', @Actual = @Actual;
END;
GO
CREATE PROCEDURE StepTests.[test a step cannot be added to an ended execution]
AS
BEGIN
    DECLARE @ExecutionId BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;
    EXEC log.EndExecution @ExecutionId = @ExecutionId, @Outcome = 'Success';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%has already ended with outcome Success; no steps can be added%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC log.StartStep @ExecutionId = @ExecutionId, @StepName = N'Late';
END;
GO
CREATE PROCEDURE StepTests.[test a step of an unknown execution is rejected]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Execution 999999 does not exist%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC log.StartStep @ExecutionId = 999999, @StepName = N'Orphan';
END;
GO
CREATE PROCEDURE StepTests.[test a step cannot end twice or with an invalid outcome or negative rows]
AS
BEGIN
    DECLARE @ExecutionId BIGINT, @StepId BIGINT, @Rejected INT = 0;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;
    EXEC log.StartStep @ExecutionId = @ExecutionId, @StepName = N'A', @StepId = @StepId OUTPUT;

    BEGIN TRY EXEC log.EndStep @StepId = @StepId, @Outcome = 'Done'; END TRY BEGIN CATCH SET @Rejected += 1; END CATCH;
    BEGIN TRY EXEC log.EndStep @StepId = @StepId, @Outcome = 'Success', @RowsProcessed = -5; END TRY BEGIN CATCH SET @Rejected += 1; END CATCH;
    EXEC log.EndStep @StepId = @StepId, @Outcome = 'Success';
    BEGIN TRY EXEC log.EndStep @StepId = @StepId, @Outcome = 'Failure'; END TRY BEGIN CATCH SET @Rejected += 1; END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 3, @Actual = @Rejected;
END;
GO
