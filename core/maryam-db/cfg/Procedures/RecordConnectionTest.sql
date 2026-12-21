-- Stores the outcome of a test of a saved connection as its latest test result, replacing the previous one.
-- @TestedTs is the UTC time of the test; left out, it is now. The message must hold no secret: the caller
-- removes any supplied credential from it.
CREATE PROCEDURE [cfg].[RecordConnectionTest]
    @ConnectionId    INT,
    @Succeeded       BIT,
    @FailureCategory VARCHAR (30) = NULL,
    @Message         NVARCHAR (400) = NULL,
    @TestedTs        DATETIME2 (0) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Error NVARCHAR (2048);

    IF NOT EXISTS (SELECT 1 FROM [cfg].[Connection] WHERE [ConnectionId] = @ConnectionId)
    BEGIN
        SET @Error = N'Connection ''' + ISNULL(CAST(@ConnectionId AS NVARCHAR (20)), N'NULL') + N''' does not exist.';
        THROW 51904, @Error, 1;
    END;

    IF @Succeeded IS NULL
        OR (@Succeeded = 1 AND @FailureCategory IS NOT NULL)
        OR (@Succeeded = 0 AND (@FailureCategory IS NULL
            OR (@FailureCategory <> 'Unreachable' AND @FailureCategory <> 'LoginFailed' AND @FailureCategory <> 'DatabaseNotFound'
                AND @FailureCategory <> 'Timeout' AND @FailureCategory <> 'Encryption'
                AND @FailureCategory <> 'UnsupportedAuthentication' AND @FailureCategory <> 'Other')))
    BEGIN
        SET @Error = N'Test result with failure category ''' + ISNULL(@FailureCategory, N'NULL')
            + N''' is not valid: a failed test needs a known failure category and a successful test has none.';
        THROW 51083, @Error, 1;
    END;

    UPDATE [cfg].[Connection]
    SET [LastTestedTs] = ISNULL(@TestedTs, SYSUTCDATETIME()),
        [LastTestStatus] = CASE WHEN @Succeeded = 1 THEN 'Succeeded' ELSE 'Failed' END,
        [LastTestFailureCategory] = @FailureCategory,
        [LastTestMessage] = @Message
    WHERE [ConnectionId] = @ConnectionId;
END;
