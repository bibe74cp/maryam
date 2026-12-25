// The PostgreSQL adapter: one pg.Client, SHOW server_version, always closed.

import pg from 'pg';
import { DEFAULT_PORTS, type ConnectionTarget, type EngineAdapter, type TestCredential, type TestTimeouts } from './types.js';

export const POSTGRES_VERSION_QUERY = 'SHOW server_version';

// Without a database name, the test connects to this one, which every PostgreSQL server has.
export const POSTGRES_DEFAULT_DATABASE = 'postgres';

// The part of pg.Client the adapter uses, so tests can stand in for it.
export interface PostgresClient {
  connect(): Promise<unknown>;
  query(text: string): Promise<{ rows: Array<Record<string, unknown>> }>;
  end(): Promise<unknown>;
}

export type PostgresClientFactory = (config: pg.ClientConfig) => PostgresClient;

const createClient: PostgresClientFactory = (config) => {
  const client = new pg.Client(config);
  // A client whose connection breaks emits 'error'; unhandled, that event would stop the backend.
  client.on('error', () => undefined);
  return client;
};

export function postgresConfig(
  target: ConnectionTarget,
  credential: TestCredential,
  timeouts: TestTimeouts,
  appName = 'Maryam connection test',
): pg.ClientConfig {
  if (target.authenticationMethod !== 'Secret' || credential.kind !== 'password') {
    throw new Error(`No PostgreSQL test configuration for authentication method '${target.authenticationMethod}' with a ${credential.kind} credential.`);
  }
  return {
    host: target.serverName,
    port: target.port ?? DEFAULT_PORTS.PostgreSQL,
    database: target.databaseName ?? POSTGRES_DEFAULT_DATABASE,
    user: target.loginName ?? '',
    password: credential.password,
    ssl: target.requiresEncryption ? { rejectUnauthorized: !target.allowUntrustedCertificate } : false,
    connectionTimeoutMillis: timeouts.connectTimeoutMs,
    query_timeout: timeouts.queryTimeoutMs,
    statement_timeout: timeouts.queryTimeoutMs,
    application_name: appName,
  };
}

export function createPostgresAdapter(factory: PostgresClientFactory = createClient): EngineAdapter {
  return {
    async run(target, credential, timeouts, signal) {
      const client = factory(postgresConfig(target, credential, timeouts));
      const close = () => client.end().catch(() => undefined);
      const onAbort = () => void close();
      signal.addEventListener('abort', onAbort, { once: true });
      try {
        await client.connect();
        const result = await client.query(POSTGRES_VERSION_QUERY);
        const version = result.rows[0]?.server_version;
        return typeof version === 'string' && version.trim() !== '' ? `PostgreSQL ${version.trim()}` : 'PostgreSQL';
      } finally {
        signal.removeEventListener('abort', onAbort);
        await close();
      }
    },
  };
}
