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
