// The SQL Server adapter: one mssql (tedious) pool of a single connection, a read-only version query, always closed.

import sql from 'mssql';
import { DEFAULT_PORTS, type ConnectionTarget, type EngineAdapter, type TestCredential, type TestTimeouts } from './types.js';

// Reads only: the product version and the first line of @@VERSION.
export const SQL_SERVER_VERSION_QUERY =
  "SELECT CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(128)) AS ProductVersion, CAST(@@VERSION AS nvarchar(4000)) AS VersionText";

// The part of mssql.ConnectionPool the adapter uses, so tests can stand in for it.
export interface SqlServerPool {
  connect(): Promise<unknown>;
  request(): { query(text: string): Promise<{ recordset?: Array<Record<string, unknown>> }> };
  close(): Promise<unknown>;
}

export type SqlServerPoolFactory = (config: sql.config) => SqlServerPool;

const createPool: SqlServerPoolFactory = (config) => new sql.ConnectionPool(config);

// Builds the driver configuration: user and password for Secret, NTLM with a domain account for Integrated.
export function sqlServerConfig(
  target: ConnectionTarget,
  credential: TestCredential,
  timeouts: TestTimeouts,
  appName = 'Maryam connection test',
): sql.config {
  const base: sql.config = {
    server: target.serverName,
    port: target.port ?? DEFAULT_PORTS['SQL Server'],
    // Without a database, SQL Server opens the login's default database.
    ...(target.databaseName === null ? {} : { database: target.databaseName }),
    connectionTimeout: timeouts.connectTimeoutMs,
    requestTimeout: timeouts.queryTimeoutMs,
    pool: { max: 1, min: 0 },
    options: {
      encrypt: target.requiresEncryption,
      trustServerCertificate: target.allowUntrustedCertificate,
      appName,
    },
  };

  if (target.authenticationMethod === 'Secret' && credential.kind === 'password') {
    return { ...base, user: target.loginName ?? '', password: credential.password };
  }
  if (target.authenticationMethod === 'Integrated' && credential.kind === 'windows') {
    return {
      ...base,
      authentication: {
        type: 'ntlm',
        options: { domain: credential.domain, userName: credential.userName, password: credential.password },
      },
    };
  }
  throw new Error(`No SQL Server test configuration for authentication method '${target.authenticationMethod}' with a ${credential.kind} credential.`);
}

function versionFrom(recordset: Array<Record<string, unknown>> | undefined): string {
  const row = recordset?.[0] ?? {};
  const text = typeof row.VersionText === 'string' ? row.VersionText.split(/\r?\n/)[0]?.trim() : '';
  if (text) return text;
  return typeof row.ProductVersion === 'string' ? `SQL Server ${row.ProductVersion}` : 'SQL Server';
}

// The error number SQL Server gives a login that cannot open the requested database.
export const CANNOT_OPEN_DATABASE = 4060;

function isLoginError(error: unknown): boolean {
  return (error as { code?: unknown } | null)?.code === 'ELOGIN';
}

// Opens one pool, runs `use` on it and closes it in every case; the signal closes it early.
async function withPool<T>(
  factory: SqlServerPoolFactory,
  config: sql.config,
  signal: AbortSignal,
  use: (pool: SqlServerPool) => Promise<T>,
): Promise<T> {
  const pool = factory(config);
  const close = () => pool.close().catch(() => undefined);
  // An outer time limit closes the connection instead of leaving it to the driver.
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

export function createSqlServerAdapter(factory: SqlServerPoolFactory = createPool): EngineAdapter {
  return {
    async run(target, credential, timeouts, signal) {
      const config = sqlServerConfig(target, credential, timeouts);
      try {
        return await withPool(factory, config, signal, async (pool) => versionFrom((await pool.request().query(SQL_SERVER_VERSION_QUERY)).recordset));
      } catch (error) {
        // SQL Server answers a missing database with error 4060 followed by the generic login failure 18456, and
        // tedious reports only the last one. So a login failure on a named database is checked once more without
        // the database: if that login works, the database is what failed.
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
