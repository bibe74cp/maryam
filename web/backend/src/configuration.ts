// The five configuration records and the store the API routes read and write them through.
// Every write calls a cfg procedure with typed parameters, so the rules and messages stay in SQL.

import type { TestOutcome } from './connection-test/types.js';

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

// The latest test of a saved connection. Metadata only: the message holds no secret.
export interface ConnectionTestResult {
  // ISO 8601, UTC.
  testedTs: string;
  status: 'Succeeded' | 'Failed';
  failureCategory: string | null;
  // The server version on success, a message without secrets on failure.
  message: string | null;
}

export interface ConnectionRecord {
  connectionId: number;
  clientId: number;
  clientCode: string;
  connectionName: string;
  databaseEngine: string;
  serverName: string;
  // null means the engine's default port.
  port: number | null;
  databaseName: string | null;
  authenticationMethod: string;
  // Set for Secret authentication only. Not a secret.
  loginName: string | null;
  hasCredential: boolean;
  requiresEncryption: boolean;
  allowUntrustedCertificate: boolean;
  // null when the connection is untested.
  lastTest: ConnectionTestResult | null;
}

export interface EnvironmentRecord {
  environmentCode: string;
  environmentName: string;
  sortOrder: number;
}

// Inputs carry null for a missing or non-text field, so the procedure reports the invalid value.
export interface ClientInput {
  clientCode: string | null;
  displayName: string | null;
}

export interface ServerInput {
  clientCode: string | null;
  serverName: string | null;
}

export interface ServerChange {
  serverName: string | null;
}

export interface ClientDatabaseInput {
  clientCode: string | null;
  databaseName: string | null;
  databaseRole: string | null;
  environmentCode: string | null;
}

export interface ClientDatabaseChange {
  databaseName: string | null;
  databaseRole: string | null;
  environmentCode: string | null;
}

// The values a connection is recorded with; the stored procedures apply the rules to them.
export interface ConnectionValues {
  connectionName: string | null;
  databaseEngine: string | null;
  serverName: string | null;
  port: number | null;
  databaseName: string | null;
  authenticationMethod: string | null;
  loginName: string | null;
  requiresEncryption: boolean;
  allowUntrustedCertificate: boolean;
}

export interface ConnectionInput extends ConnectionValues {
  clientCode: string | null;
}

export type ConnectionChange = ConnectionValues;

export interface EnvironmentChange {
  environmentName: string | null;
  sortOrder: number | null;
}

export interface ConfigurationStore {
  listClients(): Promise<Client[]>;
  getClient(clientId: number): Promise<Client | undefined>;
  // Returns the new client id.
  addClient(input: ClientInput): Promise<number>;
  updateClient(clientId: number, input: ClientInput): Promise<void>;
  deleteClient(clientId: number): Promise<void>;

  listServers(): Promise<ServerRecord[]>;
  getServer(clientId: number): Promise<ServerRecord | undefined>;
  // Returns the client id of the server that was recorded.
  addServer(input: ServerInput): Promise<number>;
  updateServer(clientId: number, input: ServerChange): Promise<void>;
  deleteServer(clientId: number): Promise<void>;

  listClientDatabases(): Promise<ClientDatabaseRecord[]>;
  getClientDatabase(databaseId: number): Promise<ClientDatabaseRecord | undefined>;
  // Returns the new database id.
  addClientDatabase(input: ClientDatabaseInput): Promise<number>;
  updateClientDatabase(databaseId: number, input: ClientDatabaseChange): Promise<void>;
  deleteClientDatabase(databaseId: number): Promise<void>;

  listConnections(): Promise<ConnectionRecord[]>;
  getConnection(connectionId: number): Promise<ConnectionRecord | undefined>;
  // Internal operation-only access; callers must not return ciphertext from an API.
  getConnectionCredentialCiphertext(connectionId: number): Promise<Buffer | null>;
  saveConnectionCredentialCiphertext(connectionId: number, credentialCiphertext: Buffer): Promise<void>;
  // Returns the new connection id.
  addConnection(input: ConnectionInput, credentialCiphertext: Buffer | null): Promise<number>;
  updateConnection(connectionId: number, input: ConnectionChange, credentialCiphertext: Buffer | null): Promise<void>;
  deleteConnection(connectionId: number): Promise<void>;
  // Applies the rules of addConnection and raises the same errors, without recording anything.
  validateConnection(input: ConnectionInput, credentialCiphertext: Buffer | null): Promise<void>;
  // Replaces the latest test result of a saved connection. testedTs defaults to now.
  recordConnectionTest(
    connectionId: number,
    outcome: TestOutcome,
    testedTs?: Date,
    credentialCiphertext?: Buffer | null,
  ): Promise<void>;

  // Ordered by sort order.
  listEnvironments(): Promise<EnvironmentRecord[]>;
  getEnvironment(environmentCode: string): Promise<EnvironmentRecord | undefined>;
  updateEnvironment(environmentCode: string, input: EnvironmentChange): Promise<void>;
}
