-- The topology of every client: one row per client and environment, with the server, the warehouse
-- database of that environment and the client's common Landing database. A database that has not been
-- recorded yet shows as NULL, so an incomplete client is visible rather than missing.
CREATE VIEW [cfg].[vTopology]
AS
SELECT
    c.[ClientCode],
    e.[EnvironmentCode],
    s.[ServerName],
    w.[DatabaseName] AS [WarehouseDatabase],
    l.[DatabaseName] AS [CommonLandingDatabase],
    N'Landing'       AS [EnvironmentLandingSchema]
FROM [cfg].[Client] AS c
CROSS JOIN [cfg].[Environment] AS e
LEFT JOIN [cfg].[Server] AS s
    ON s.[ClientId] = c.[ClientId]
LEFT JOIN [cfg].[ClientDatabase] AS w
    ON w.[ClientId] = c.[ClientId] AND w.[DatabaseRole] = 'WAREHOUSE' AND w.[EnvironmentCode] = e.[EnvironmentCode]
LEFT JOIN [cfg].[ClientDatabase] AS l
    ON l.[ClientId] = c.[ClientId] AND l.[DatabaseRole] = 'COMMON_LANDING';
