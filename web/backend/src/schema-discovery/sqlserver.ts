import sql from 'mssql';
import { CANNOT_OPEN_DATABASE, sqlServerConfig, type SqlServerPool } from '../connection-test/sqlserver.js';
import type { ConnectionTarget, TestCredential, TestTimeouts } from '../connection-test/types.js';
import { discoveryFromRows } from './rows.js';
import type { SchemaDiscoveryAdapter, SchemaDiscoveryResult } from './types.js';

// Read-only catalog query: visible user base tables, their columns and primary-key membership.
export const SQL_SERVER_DISCOVERY_QUERY = `
SELECT database_info.DatabaseName,
       s.[name] AS SchemaName,
       t.[name] AS TableName,
       c.[name] AS ColumnName,
       CASE
         WHEN ty.[name] IN ('varchar', 'char', 'varbinary', 'binary')
           THEN ty.[name] + '(' + CASE WHEN c.[max_length] = -1 THEN 'max' ELSE CONVERT(VARCHAR (11), c.[max_length]) END + ')'
         WHEN ty.[name] IN ('nvarchar', 'nchar')
           THEN ty.[name] + '(' + CASE WHEN c.[max_length] = -1 THEN 'max' ELSE CONVERT(VARCHAR (11), c.[max_length] / 2) END + ')'
         WHEN ty.[name] IN ('decimal', 'numeric')
           THEN ty.[name] + '(' + CONVERT(VARCHAR (11), c.[precision]) + ',' + CONVERT(VARCHAR (11), c.[scale]) + ')'
         WHEN ty.[name] IN ('datetime2', 'datetimeoffset', 'time')
           THEN ty.[name] + '(' + CONVERT(VARCHAR (11), c.[scale]) + ')'
         WHEN ty.[name] = 'float' AND c.[precision] <> 53
           THEN 'float(' + CONVERT(VARCHAR (11), c.[precision]) + ')'
         ELSE ty.[name]
       END AS DataType,
       CAST(c.[is_nullable] AS BIT) AS IsNullable,
       c.[column_id] AS OrdinalPosition,
       CAST(CASE WHEN pk.[column_id] IS NULL THEN 0 ELSE 1 END AS BIT) AS IsPrimaryKey
FROM (SELECT DB_NAME() AS DatabaseName) AS database_info
LEFT JOIN sys.tables AS t ON t.[is_ms_shipped] = 0
LEFT JOIN sys.schemas AS s ON s.[schema_id] = t.[schema_id]
LEFT JOIN sys.columns AS c ON c.[object_id] = t.[object_id]
LEFT JOIN sys.types AS ty ON ty.[user_type_id] = c.[user_type_id]
LEFT JOIN (
    SELECT ic.[object_id], ic.[column_id]
    FROM sys.indexes AS i
    JOIN sys.index_columns AS ic ON ic.[object_id] = i.[object_id] AND ic.[index_id] = i.[index_id]
    WHERE i.[is_primary_key] = 1 AND ic.[is_included_column] = 0
) AS pk ON pk.[object_id] = t.[object_id] AND pk.[column_id] = c.[column_id]
ORDER BY s.[name], t.[name], c.[column_id];`;

export type SchemaSqlServerPool = SqlServerPool;
export type SchemaSqlServerPoolFactory = (config: sql.config) => SchemaSqlServerPool;

const createPool: SchemaSqlServerPoolFactory = (config) => new sql.ConnectionPool(config);

function isLoginError(error: unknown): boolean {
  return (error as { code?: unknown } | null)?.code === 'ELOGIN';
}

async function withPool<T>(
  factory: SchemaSqlServerPoolFactory,
  config: sql.config,
  signal: AbortSignal,
  use: (pool: SchemaSqlServerPool) => Promise<T>,
): Promise<T> {
  const pool = factory(config);
  const close = () => pool.close().catch(() => undefined);
  const onAbort = () => void close();
  signal.addEventListener('abort', onAbort, { once: true });
  try {
    await pool.connect();
    return await use(pool);
  } finally {
    signal.removeEventListener('abort', onAbort);
    await close();
  }
}

export function createSqlServerDiscoveryAdapter(factory: SchemaSqlServerPoolFactory = createPool): SchemaDiscoveryAdapter {
  return {
    async discover(target: ConnectionTarget, credential: TestCredential, timeouts: TestTimeouts, signal): Promise<SchemaDiscoveryResult> {
      const config = sqlServerConfig(target, credential, timeouts, 'Maryam schema discovery');
      try {
        return await withPool(factory, config, signal, async (pool) => {
          const result = await pool.request().query(SQL_SERVER_DISCOVERY_QUERY);
          return discoveryFromRows(result.recordset);
        });
      } catch (error) {
        if (!isLoginError(error) || target.databaseName === null || signal.aborted) throw error;
        const { database: _database, ...withoutDatabase } = config;
        const loginWorks = await withPool(factory, withoutDatabase, signal, async () => true).catch(() => false);
        if (!loginWorks) throw error;
        throw Object.assign(new Error(`Cannot open database "${target.databaseName}" requested by the login.`), {
          code: 'ELOGIN',
          number: CANNOT_OPEN_DATABASE,
        });
      }
    },
  };
}
