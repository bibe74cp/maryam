// The five configuration records as the backend API returns them, and the values its selectors offer.

export interface Client {
  clientId: number;
  clientCode: string;
  displayName: string;
}

export interface ServerRecord {
  clientId: number;
  clientCode: string;
  serverName: string;
}

export interface ClientDatabaseRecord {
  databaseId: number;
  clientId: number;
  clientCode: string;
  databaseName: string;
  databaseRole: string;
  environmentCode: string | null;
}

// The latest test of a saved connection, as the backend returns it. Metadata only: no secret.
export interface ConnectionTestResult {
  // ISO 8601, UTC.
  testedTs: string;
  status: 'Succeeded' | 'Failed';
  failureCategory: string | null;
  message: string | null;
}

export interface ConnectionRecord {
  connectionId: number;
  clientId: number;
  clientCode: string;
  connectionName: string;
  databaseEngine: string;
  serverName: string;
  port: number | null;
  databaseName: string | null;
  authenticationMethod: string;
  loginName: string | null;
  hasCredential: boolean;
  requiresEncryption: boolean;
  allowUntrustedCertificate: boolean;
  lastTest: ConnectionTestResult | null;
}

export type TestOutcome =
  | { succeeded: true; serverVersion: string }
  | { succeeded: false; category: string; message: string };

export interface UnsavedTestResult {
  outcome: TestOutcome;
  testedTs: string;
}

export interface SavedTestResult extends UnsavedTestResult {
  connection: ConnectionRecord;
}

// Typed for one test and sent once: never stored, carried to another step or shown again.
export interface TestCredentialFields {
  password?: string;
  domain?: string;
  windowsUserName?: string;
}

export type LandingScope = 'COMMON' | 'ENVIRONMENT';

export interface ConnectionSourceColumn {
  columnName: string;
  isSynchronized: boolean;
}

export interface ConnectionSourceTable {
  schemaName: string;
  tableName: string;
  landingScope: LandingScope;
  columns: ConnectionSourceColumn[];
}

export interface ConnectionSourceRecord {
  sourceId: number;
  sourceName: string;
  sourceType: string;
  connectionId: number;
  tables: ConnectionSourceTable[];
}

export interface DiscoveredColumn {
  columnName: string;
  dataType: string;
  isNullable: boolean;
  ordinalPosition: number;
  isPrimaryKey: boolean;
}

export interface DiscoveredTable {
  schemaName: string;
  tableName: string;
  columns: DiscoveredColumn[];
}

export interface SchemaDiscoveryResponse {
  connectionFingerprint: string;
  databaseName: string;
  tables: DiscoveredTable[];
}

export interface SchemaSyncRequest extends TestCredentialFields {
  connectionFingerprint: string;
  databaseName: string;
  sourceId?: number;
  newSourceName?: string;
  tables: Array<ConnectionSourceTableIdentity & {
    landingScope: LandingScope;
    synchronizedColumnNames: string[];
  }>;
}

export interface ConnectionSourceTableIdentity {
  schemaName: string;
  tableName: string;
}

export interface SchemaSyncResult {
  sourceId: number;
  tablesAdded: number;
  tablesUpdated: number;
  columnsAdded: number;
  columnsUpdated: number;
}

export interface EnvironmentRecord {
  environmentCode: string;
  environmentName: string;
  sortOrder: number;
}

export interface ClientInput {
  clientCode: string;
  displayName: string;
}

export interface ServerInput {
  clientCode: string;
  serverName: string;
}

export interface ServerChange {
  serverName: string;
}

export interface ClientDatabaseInput {
  clientCode: string;
  databaseName: string;
  databaseRole: string;
  environmentCode: string | null;
}

export interface ClientDatabaseChange {
  databaseName: string;
  databaseRole: string;
  environmentCode: string | null;
}

export interface ConnectionChange {
  connectionName: string;
  databaseEngine: string;
  serverName: string;
  // As typed: the backend reads digits and names anything else in its error.
  port: string | null;
  databaseName: string | null;
  authenticationMethod: string;
  loginName: string | null;
  requiresEncryption: boolean;
  allowUntrustedCertificate: boolean;
}

export interface ConnectionInput extends ConnectionChange {
  clientCode: string;
}

export interface EnvironmentChange {
  environmentName: string;
  sortOrder: number | null;
}

// The allowed values are fixed by the database check constraints; pages offer them as selectors.
export const DATABASE_ROLES = ['WAREHOUSE', 'COMMON_LANDING'] as const;
export const ENVIRONMENT_CODES = ['DEV', 'QA', 'PROD'] as const;
export const AUTHENTICATION_METHODS = ['Secret', 'ManagedIdentity', 'Integrated'] as const;
export const DATABASE_ENGINES = ['SQL Server', 'PostgreSQL'] as const;

// Integrated (Windows) authentication exists only for SQL Server.
export const AUTHENTICATION_METHODS_BY_ENGINE: Record<string, readonly string[]> = {
  'SQL Server': ['Secret', 'Integrated', 'ManagedIdentity'],
  PostgreSQL: ['Secret', 'ManagedIdentity'],
};

// Used when a connection names no port.
export const DEFAULT_PORTS: Record<string, number> = {
  'SQL Server': 1433,
  PostgreSQL: 5432,
};
