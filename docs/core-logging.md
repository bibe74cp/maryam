# Warehouse core: identity and logging

The warehouse core is a SQL database project (`core/warehouse-core`) that builds to one dacpac, `Maryam.WarehouseCore.dacpac`. **The same dacpac is deployed into every client warehouse database**, in every environment, so each warehouse logs its own loads on its own server. Nothing in it is specific to a client: what makes a warehouse belong to a client and an environment is data (its identity), not the build.

The test suite deploys the dacpac to two warehouses with different identities and checks that the objects are identical in both (`tests/Invoke-DbTests.ps1 -Target warehouse-core`).

## Identity

Each warehouse records once which client and environment it belongs to. Do this right after deploying the core:

```sql
EXEC core.SetWarehouseIdentity @ClientCode = 'ACME', @EnvironmentCode = 'QA';
```

- There is one identity per warehouse. A second one is rejected, and the error names the identity already recorded.
- The environment must be `DEV`, `QA` or `PROD`; the client code must be a valid code (letters, digits and underscore).
- Logging an execution fails until the identity exists.

## Logging a load

An **execution** is one run of a load or procedure. It has **steps**, numbered in the order they start. Each execution is tagged with the client and environment from the warehouse identity, so callers never pass them.

| Object | Purpose |
| --- | --- |
| `log.StartExecution @ExecutionName, @ExecutionId OUTPUT` | Starts an execution (outcome `Running`). |
| `log.EndExecution @ExecutionId, @Outcome` | Ends it with `Success` or `Failure`, and sets its end time. |
| `log.StartStep @ExecutionId, @StepName, @StepId OUTPUT` | Starts the next step of a running execution. |
| `log.EndStep @StepId, @Outcome, @RowsProcessed` | Ends a step with `Success` or `Failure`, and optionally the rows it processed. |
| `log.LogError @ExecutionId, @StepId, @Rethrow` | Records the error handled by the calling `CATCH` block and raises it again. |
| `log.Execution`, `log.Step`, `log.Error` | The tables, to query the history. |

A complete load, with the recommended error handling:

```sql
DECLARE @ExecutionId BIGINT, @StepId BIGINT;

EXEC log.StartExecution @ExecutionName = N'Nightly load', @ExecutionId = @ExecutionId OUTPUT;

BEGIN TRY
    EXEC log.StartStep @ExecutionId = @ExecutionId, @StepName = N'Load customers', @StepId = @StepId OUTPUT;
    -- ... the work of the step ...
    EXEC log.EndStep @StepId = @StepId, @Outcome = 'Success', @RowsProcessed = 1000;

    EXEC log.StartStep @ExecutionId = @ExecutionId, @StepName = N'Load orders', @StepId = @StepId OUTPUT;
    SELECT 1 / 0;   -- something goes wrong
    EXEC log.EndStep @StepId = @StepId, @Outcome = 'Success', @RowsProcessed = 5000;

    EXEC log.EndExecution @ExecutionId = @ExecutionId, @Outcome = 'Success';
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK;                                   -- first, so the log row is not rolled back too
    EXEC log.LogError @ExecutionId = @ExecutionId, @StepId = @StepId, @Rethrow = 0;
    EXEC log.EndExecution @ExecutionId = @ExecutionId, @Outcome = 'Failure';
    THROW;                                                         -- the caller still receives the original error
END CATCH;
```

Run as a batch this ends with the divide-by-zero error, after recording it.

## Reading the log

```sql
SELECT e.[ExecutionId], e.[ClientCode], e.[EnvironmentCode], e.[ExecutionName], e.[Outcome], e.[StartedAt], e.[EndedAt],
       s.[StepNumber], s.[StepName], s.[Outcome] AS [StepOutcome], s.[RowsProcessed],
       r.[ErrorNumber], r.[ErrorMessage]
FROM log.Execution AS e
LEFT JOIN log.Step AS s ON s.[ExecutionId] = e.[ExecutionId]
LEFT JOIN log.Error AS r ON r.[ExecutionId] = e.[ExecutionId] AND r.[StepId] = s.[StepId]
ORDER BY e.[ExecutionId] DESC, s.[StepNumber];
```

All times are UTC.

## Errors and `log.LogError`

- The error is recorded with its number, severity, state, procedure, line and message, linked to the execution and to the step when one is given. The step is marked `Failure`.
- **Logging never hides a failure.** If recording fails (for example, an unknown execution), the original error is still raised.
- **Re-raising keeps the message and state.** `THROW` without parameters only works inside a `CATCH` block of its own procedure, so by default `LogError` raises custom errors (number 50000 and above) with their own number, and system errors as error 50000 with the original message. The original number is always in `log.Error`. To raise the exact original error, pass `@Rethrow = 0` and add `THROW;` after the call, as in the example above.
- Call it **after** `ROLLBACK`, or the log row is undone together with the failed transaction.
- It must be called from a `CATCH` block.
