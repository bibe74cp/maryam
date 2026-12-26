-- Reference data. Idempotent: safe to run on every deployment.
MERGE [cfg].[Environment] AS target
USING (VALUES
    ('DEV',  N'Development',       1),
    ('QA',   N'Quality assurance', 2),
    ('PROD', N'Production',        3)
) AS source ([EnvironmentCode], [EnvironmentName], [SortOrder])
ON target.[EnvironmentCode] = source.[EnvironmentCode]
WHEN NOT MATCHED BY TARGET THEN
    INSERT ([EnvironmentCode], [EnvironmentName], [SortOrder])
    VALUES (source.[EnvironmentCode], source.[EnvironmentName], source.[SortOrder])
WHEN MATCHED AND (target.[EnvironmentName] <> source.[EnvironmentName] OR target.[SortOrder] <> source.[SortOrder]) THEN
    UPDATE SET [EnvironmentName] = source.[EnvironmentName], [SortOrder] = source.[SortOrder];
GO

-- cfg.Connection requires a login name for every Secret connection (CK_Connection_LoginName). Connections recorded
-- before that rule have none. sqlpackage creates new checks WITH NOCHECK, runs this script, and only then checks
-- existing data against them, so the missing login names are filled here from the connection name: a placeholder
-- for the user to review and correct. Idempotent: once filled, no row matches again.
DECLARE @FilledLoginNames INT;

UPDATE [cfg].[Connection]
SET [LoginName] = LEFT([ConnectionName], 128)
WHERE [AuthenticationMethod] = 'Secret' AND ([LoginName] IS NULL OR LEN(LTRIM(RTRIM([LoginName]))) = 0);

SET @FilledLoginNames = @@ROWCOUNT;

IF @FilledLoginNames > 0
    PRINT N'Post-deployment: ' + CAST(@FilledLoginNames AS NVARCHAR (20))
        + N' Secret connection(s) had no login name; it was set to the connection name. Review and correct them.';

-- Existing key columns default to unsynchronized when the new flag is added; preserve their previous behavior.
UPDATE [meta].[SourceColumn]
SET [IsSynchronized] = 1
WHERE [IsKey] = 1 AND [IsSynchronized] = 0;
