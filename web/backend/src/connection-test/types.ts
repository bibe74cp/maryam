// The shapes shared by the connection tester, its engine adapters and the routes that call it.

export const DATABASE_ENGINES = ['SQL Server', 'PostgreSQL'] as const;
export type DatabaseEngine = (typeof DATABASE_ENGINES)[number];

export const FAILURE_CATEGORIES = [
  'Unreachable',
  'LoginFailed',
  'DatabaseNotFound',
  'Timeout',
  'Encryption',
  'UnsupportedAuthentication',
  'Other',
] as const;
export type FailureCategory = (typeof FAILURE_CATEGORIES)[number];

// The non-secret parameters of a connection: what is stored in cfg.Connection, or typed in the wizard.
export interface ConnectionTarget {
  databaseEngine: DatabaseEngine;
  serverName: string;
  // null means the engine's default port.
  port: number | null;
  // null means the engine's default database: the login's default on SQL Server, postgres on PostgreSQL.
  databaseName: string | null;
  authenticationMethod: string;
  // Set for Secret authentication only.
  loginName: string | null;
  requiresEncryption: boolean;
  allowUntrustedCertificate: boolean;
}

// Typed for one test and dropped afterwards: never stored, logged or returned.
export type TestCredential =
  | { kind: 'password'; password: string }
  | { kind: 'windows'; domain: string; userName: string; password: string };

export type TestOutcome =
  | { succeeded: true; serverVersion: string }
  | { succeeded: false; category: FailureCategory; message: string };

export interface TestTimeouts {
  // How long the driver may take to open the connection.
  connectTimeoutMs: number;
  // How long the version query may take.
  queryTimeoutMs: number;
}

// One per engine: opens a single connection, runs a read-only version query, closes the connection in every case
// and resolves with the server version. It closes the connection early when the signal aborts.
export interface EngineAdapter {
  run(target: ConnectionTarget, credential: TestCredential, timeouts: TestTimeouts, signal: AbortSignal): Promise<string>;
}

export const DEFAULT_PORTS: Record<DatabaseEngine, number> = {
  'SQL Server': 1433,
  PostgreSQL: 5432,
};

export function isDatabaseEngine(value: string): value is DatabaseEngine {
  return (DATABASE_ENGINES as readonly string[]).includes(value);
}
