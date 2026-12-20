// The five configuration records and the store the API routes read and write them through.
// Every write calls a cfg procedure with typed parameters, so the rules and messages stay in SQL.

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

export interface ConnectionInput {
  clientCode: string | null;
  connectionName: string | null;
  serverName: string | null;
  databaseName: string | null;
  authenticationMethod: string | null;
  credentialRef: string | null;
}

export interface ConnectionChange {
  connectionName: string | null;
  serverName: string | null;
  databaseName: string | null;
  authenticationMethod: string | null;
  credentialRef: string | null;
}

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
  // Returns the new connection id.
  addConnection(input: ConnectionInput): Promise<number>;
  updateConnection(connectionId: number, input: ConnectionChange): Promise<void>;
  deleteConnection(connectionId: number): Promise<void>;

  // Ordered by sort order.
  listEnvironments(): Promise<EnvironmentRecord[]>;
  getEnvironment(environmentCode: string): Promise<EnvironmentRecord | undefined>;
  updateEnvironment(environmentCode: string, input: EnvironmentChange): Promise<void>;
}
