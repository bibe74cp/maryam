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

export interface ConnectionRecord {
  connectionId: number;
  clientId: number;
  clientCode: string;
  connectionName: string;
  serverName: string;
  databaseName: string | null;
  authenticationMethod: string;
  credentialRef: string | null;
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

export interface ConnectionInput {
  clientCode: string;
  connectionName: string;
  serverName: string;
  databaseName: string | null;
  authenticationMethod: string;
  credentialRef: string | null;
}

export interface ConnectionChange {
  connectionName: string;
  serverName: string;
  databaseName: string | null;
  authenticationMethod: string;
  credentialRef: string | null;
}

export interface EnvironmentChange {
  environmentName: string;
  sortOrder: number | null;
}

// The allowed values are fixed by the database check constraints; pages offer them as selectors.
export const DATABASE_ROLES = ['WAREHOUSE', 'COMMON_LANDING'] as const;
export const ENVIRONMENT_CODES = ['DEV', 'QA', 'PROD'] as const;
export const AUTHENTICATION_METHODS = ['Secret', 'ManagedIdentity', 'Integrated'] as const;
