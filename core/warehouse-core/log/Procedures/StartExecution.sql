-- Records the start of an execution, tagged with the client and environment of this warehouse.
CREATE PROCEDURE [log].[StartExecution]
    @ExecutionName NVARCHAR (200),
    @ExecutionId   BIGINT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ClientCode VARCHAR (30), @EnvironmentCode VARCHAR (4);
    SELECT @ClientCode = [ClientCode], @EnvironmentCode = [EnvironmentCode] FROM [core].[WarehouseIdentity];

    IF @ClientCode IS NULL
        THROW 52010, N'This warehouse has no identity recorded. Call core.SetWarehouseIdentity before logging executions.', 1;

    INSERT INTO [log].[Execution] ([ClientCode], [EnvironmentCode], [ExecutionName])
    VALUES (@ClientCode, @EnvironmentCode, @ExecutionName);

    SET @ExecutionId = SCOPE_IDENTITY();
END;
