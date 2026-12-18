EXEC tSQLt.NewTestClass 'ExecutionTests';
GO
CREATE PROCEDURE ExecutionTests.[Setup]
AS
BEGIN
    EXEC core.SetWarehouseIdentity @ClientCode = 'ACME', @EnvironmentCode = 'QA';
END;
GO
CREATE PROCEDURE ExecutionTests.[test a successful execution has start, end and a success outcome]
AS
BEGIN
    DECLARE @ExecutionId BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;

    DECLARE @Running VARCHAR (10) = (SELECT [Outcome] FROM log.Execution WHERE [ExecutionId] = @ExecutionId);
    EXEC tSQLt.AssertEqualsString @Expected = 'Running', @Actual = @Running;

    EXEC log.EndExecution @ExecutionId = @ExecutionId, @Outcome = 'Success';

    DECLARE @Rows INT = (SELECT COUNT(*) FROM log.Execution);
    DECLARE @Outcome VARCHAR (10) = (SELECT [Outcome] FROM log.Execution WHERE [ExecutionId] = @ExecutionId);
    DECLARE @HasTimes INT = (SELECT COUNT(*) FROM log.Execution WHERE [ExecutionId] = @ExecutionId AND [StartedAt] IS NOT NULL AND [EndedAt] >= [StartedAt]);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Rows;
    EXEC tSQLt.AssertEqualsString @Expected = 'Success', @Actual = @Outcome;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @HasTimes;
END;
GO
CREATE PROCEDURE ExecutionTests.[test a failed execution has start, end and a failure outcome]
AS
BEGIN
    DECLARE @ExecutionId BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;
    EXEC log.EndExecution @ExecutionId = @ExecutionId, @Outcome = 'Failure';

    DECLARE @Rows INT = (SELECT COUNT(*) FROM log.Execution);
    DECLARE @Outcome VARCHAR (10) = (SELECT [Outcome] FROM log.Execution WHERE [ExecutionId] = @ExecutionId);
    DECLARE @HasEnd INT = (SELECT COUNT(*) FROM log.Execution WHERE [ExecutionId] = @ExecutionId AND [EndedAt] IS NOT NULL);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Rows;
    EXEC tSQLt.AssertEqualsString @Expected = 'Failure', @Actual = @Outcome;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @HasEnd;
END;
GO
CREATE PROCEDURE ExecutionTests.[test an execution is tagged with the client and environment of the warehouse]
AS
BEGIN
    DECLARE @ExecutionId BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;

    DECLARE @Actual NVARCHAR (100) = (SELECT CONCAT([ClientCode], N'/', [EnvironmentCode]) FROM log.Execution WHERE [ExecutionId] = @ExecutionId);
    EXEC tSQLt.AssertEqualsString @Expected = N'ACME/QA', @Actual = @Actual;
END;
GO
CREATE PROCEDURE ExecutionTests.[test the caller does not provide client or environment]
AS
BEGIN
    DECLARE @Parameters INT =
        (SELECT COUNT(*) FROM sys.parameters WHERE [object_id] = OBJECT_ID(N'log.StartExecution') AND ([name] LIKE N'%Client%' OR [name] LIKE N'%Environment%'));
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Parameters;
END;
GO
CREATE PROCEDURE ExecutionTests.[test an execution cannot start in a warehouse without an identity]
AS
BEGIN
    DELETE FROM core.WarehouseIdentity;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%no identity recorded%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC log.StartExecution @ExecutionName = N'Nightly load';
END;
GO
CREATE PROCEDURE ExecutionTests.[test an invalid outcome is rejected and named]
AS
BEGIN
    DECLARE @ExecutionId BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Outcome ''Done'' is not valid%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC log.EndExecution @ExecutionId = @ExecutionId, @Outcome = 'Done';
END;
GO
CREATE PROCEDURE ExecutionTests.[test an execution cannot end twice]
AS
BEGIN
    DECLARE @ExecutionId BIGINT;
    EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;
    EXEC log.EndExecution @ExecutionId = @ExecutionId, @Outcome = 'Success';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%has already ended with outcome Success%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC log.EndExecution @ExecutionId = @ExecutionId, @Outcome = 'Failure';
END;
GO
CREATE PROCEDURE ExecutionTests.[test ending an unknown execution is rejected]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Execution 999999 does not exist%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC log.EndExecution @ExecutionId = 999999, @Outcome = 'Success';
END;
GO
