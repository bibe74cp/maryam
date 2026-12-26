// Test support shared by the route tests: an in-memory configuration store with the rules and error numbers of
// the cfg procedures, a signed-in auth store, and helpers to call the app. Not used by the running backend.

import type { FastifyServerOptions } from 'fastify';
import { buildApp } from '../app.js';
import type { AuthStore } from '../auth.js';
import type {
  Client,
  ClientDatabaseChange,
  ClientDatabaseInput,
  ClientDatabaseRecord,
  ClientInput,
  ConfigurationStore,
  ConnectionChange,
  ConnectionInput,
  ConnectionRecord,
  ConnectionValues,
  EnvironmentChange,
  EnvironmentRecord,
  ServerChange,
  ServerInput,
  ServerRecord,
} from '../configuration.js';
import type { ConnectionTester } from '../connection-test/tester.js';
import type { TestOutcome } from '../connection-test/types.js';
import type { PendingTestResults } from '../pending-test-results.js';
import type { SchemaDiscoverer } from '../schema-discovery/types.js';
import type { SchemaMetadataStore } from '../schema-metadata.js';
import { createCredentialCipher } from '../credential-encryption.js';
import { SESSION_COOKIE_NAME } from '../session.js';

// A procedure error as mssql presents it: the THROW number and the THROW message.
export function sqlError(number: number, message: string): Error {
  return Object.assign(new Error(message), { number });
}

const CLIENT_CODE = /^[A-Za-z_][A-Za-z0-9_]*$/;
const DATABASE_ROLES = ['WAREHOUSE', 'COMMON_LANDING'];
const AUTHENTICATION_METHODS = ['Secret', 'ManagedIdentity', 'Integrated'];
const DATABASE_ENGINES = ['SQL Server', 'PostgreSQL'];

// An in-memory stand-in for the mssql store that holds the same rules and error numbers as the cfg procedures.
export class FakeConfigurationStore implements ConfigurationStore {
  readonly clients = new Map<number, Client>();
  readonly servers = new Map<number, ServerRecord>();
  readonly databases = new Map<number, ClientDatabaseRecord>();
  readonly connections = new Map<number, ConnectionRecord>();
  readonly credentialCiphertexts = new Map<number, Buffer>();
  // Inserted out of order to show that listing sorts by sort order.
  readonly environments = new Map<string, EnvironmentRecord>([
    ['PROD', { environmentCode: 'PROD', environmentName: 'Production', sortOrder: 3 }],
    ['DEV', { environmentCode: 'DEV', environmentName: 'Development', sortOrder: 1 }],
    ['QA', { environmentCode: 'QA', environmentName: 'Quality assurance', sortOrder: 2 }],
  ]);
  // Every recordConnectionTest call, to check what was stored and that nothing secret was.
  readonly recordedTests: Array<{ connectionId: number; outcome: TestOutcome; testedTs: Date | undefined }> = [];
  validations = 0;
  private nextId = 100;

  private newId(): number {
    const id = this.nextId;
    this.nextId += 1;
    return id;
  }

  private findClientByCode(clientCode: string | null): Client | undefined {
    return [...this.clients.values()].find((client) => client.clientCode === clientCode);
  }

  async listClients(): Promise<Client[]> {
    return [...this.clients.values()].sort((a, b) => a.clientCode.localeCompare(b.clientCode));
  }

  async getClient(clientId: number): Promise<Client | undefined> {
    return this.clients.get(clientId);
  }

  async addClient(input: ClientInput): Promise<number> {
    const { clientCode, displayName } = requireClientFields(input);
    if (this.findClientByCode(clientCode)) {
      throw sqlError(51001, `Client code '${clientCode}' is already in use.`);
    }
    const clientId = this.newId();
    this.clients.set(clientId, { clientId, clientCode, displayName });
    return clientId;
  }

  async updateClient(clientId: number, input: ClientInput): Promise<void> {
    if (!this.clients.has(clientId)) throw sqlError(51901, `Client '${clientId}' does not exist.`);
    const { clientCode, displayName } = requireClientFields(input);
    const other = this.findClientByCode(clientCode);
    if (other && other.clientId !== clientId) {
      throw sqlError(51001, `Client code '${clientCode}' is already in use.`);
    }
    this.clients.set(clientId, { clientId, clientCode, displayName });
  }

  async deleteClient(clientId: number): Promise<void> {
    const client = this.clients.get(clientId);
    if (!client) throw sqlError(51901, `Client '${clientId}' does not exist.`);
    const server = this.servers.get(clientId);
    if (server) {
      throw sqlError(
        51060,
        `Client '${client.clientCode}' still has server '${server.serverName}' recorded. Remove it before removing the client.`,
      );
    }
    this.clients.delete(clientId);
  }

  async listServers(): Promise<ServerRecord[]> {
    return [...this.servers.values()].sort((a, b) => a.serverName.localeCompare(b.serverName));
  }

  async getServer(clientId: number): Promise<ServerRecord | undefined> {
    return this.servers.get(clientId);
  }

  async addServer(input: ServerInput): Promise<number> {
    const clientCode = input.clientCode ?? '';
    const serverName = input.serverName ?? '';
    const client = this.findClientByCode(clientCode);
    if (!client) throw sqlError(51010, `Client '${clientCode}' does not exist.`);
    if (serverName.trim() === '') {
      throw sqlError(51013, `Server name '${serverName}' is not valid: it must not be blank.`);
    }
    if (this.servers.has(client.clientId)) throw sqlError(51011, `Client '${clientCode}' already has a server recorded.`);
    const owner = [...this.servers.values()].find((server) => server.serverName === serverName);
    if (owner) throw sqlError(51012, `Server '${serverName}' is already recorded for client '${owner.clientCode}'.`);
    this.servers.set(client.clientId, { clientId: client.clientId, clientCode, serverName });
    return client.clientId;
  }

  async updateServer(clientId: number, input: ServerChange): Promise<void> {
    const server = this.servers.get(clientId);
    if (!server) throw sqlError(51902, `Server of client '${clientId}' does not exist.`);
    const serverName = input.serverName ?? '';
    if (serverName.trim() === '') {
      throw sqlError(51013, `Server name '${serverName}' is not valid: it must not be blank.`);
    }
    const owner = [...this.servers.values()].find((candidate) => candidate.serverName === serverName && candidate.clientId !== clientId);
    if (owner) throw sqlError(51012, `Server '${serverName}' is already recorded for client '${owner.clientCode}'.`);
    this.servers.set(clientId, { ...server, serverName });
    for (const connection of this.connections.values()) {
      if (connection.clientId !== clientId) continue;
      const moved = connection.serverName !== serverName;
      this.connections.set(connection.connectionId, { ...connection, serverName, lastTest: moved ? null : connection.lastTest });
    }
  }

  async deleteServer(clientId: number): Promise<void> {
    const server = this.servers.get(clientId);
    if (!server) throw sqlError(51902, `Server of client '${clientId}' does not exist.`);
    const database = [...this.databases.values()].find((candidate) => candidate.clientId === clientId);
    if (database) {
      throw sqlError(
        51061,
        `Server '${server.serverName}' of client '${server.clientCode}' still has databases '${database.databaseName}' recorded. Remove them before removing the server.`,
      );
    }
    this.servers.delete(clientId);
  }

  async listClientDatabases(): Promise<ClientDatabaseRecord[]> {
    return [...this.databases.values()].sort((a, b) => a.databaseName.localeCompare(b.databaseName));
  }

  async getClientDatabase(databaseId: number): Promise<ClientDatabaseRecord | undefined> {
    return this.databases.get(databaseId);
  }

  async addClientDatabase(input: ClientDatabaseInput): Promise<number> {
    const clientCode = input.clientCode ?? '';
    const client = this.findClientByCode(clientCode);
    if (!client) throw sqlError(51030, `Client '${clientCode}' does not exist.`);
    if (!this.servers.has(client.clientId)) {
      throw sqlError(51031, `Client '${clientCode}' has no server recorded. Record its server before describing its databases.`);
    }
    const fields = this.requireDatabaseFields(input);
    this.requireNoDatabaseConflict(client, undefined, fields);
    const databaseId = this.newId();
    this.databases.set(databaseId, {
      databaseId,
      clientId: client.clientId,
      clientCode,
      databaseName: fields.databaseName,
      databaseRole: fields.databaseRole,
      environmentCode: fields.environmentCode,
    });
    return databaseId;
  }

  async updateClientDatabase(databaseId: number, input: ClientDatabaseChange): Promise<void> {
    const existing = this.databases.get(databaseId);
    if (!existing) throw sqlError(51903, `Database '${databaseId}' does not exist.`);
    const fields = this.requireDatabaseFields(input);
    const client = this.clients.get(existing.clientId);
    if (client) this.requireNoDatabaseConflict(client, databaseId, fields);
    this.databases.set(databaseId, {
      ...existing,
      databaseName: fields.databaseName,
      databaseRole: fields.databaseRole,
      environmentCode: fields.environmentCode,
    });
  }

  async deleteClientDatabase(databaseId: number): Promise<void> {
    if (!this.databases.has(databaseId)) throw sqlError(51903, `Database '${databaseId}' does not exist.`);
    this.databases.delete(databaseId);
  }

  async listConnections(): Promise<ConnectionRecord[]> {
    return [...this.connections.values()].sort((a, b) => a.connectionName.localeCompare(b.connectionName));
  }

  async getConnection(connectionId: number): Promise<ConnectionRecord | undefined> {
    return this.connections.get(connectionId);
  }

  async getConnectionCredentialCiphertext(connectionId: number): Promise<Buffer | null> {
    const ciphertext = this.credentialCiphertexts.get(connectionId);
    return ciphertext ? Buffer.from(ciphertext) : null;
  }

  async saveConnectionCredentialCiphertext(connectionId: number, credentialCiphertext: Buffer): Promise<void> {
    const existing = this.connections.get(connectionId);
    if (!existing) throw sqlError(51904, `Connection '${connectionId}' does not exist.`);
    if (existing.authenticationMethod !== 'Secret' || credentialCiphertext.length === 0) {
      throw sqlError(51023, 'Connection credentials can be saved only as non-empty encrypted bytes for Secret authentication.');
    }
    this.credentialCiphertexts.set(connectionId, Buffer.from(credentialCiphertext));
    this.connections.set(connectionId, { ...existing, hasCredential: true });
  }

  async addConnection(input: ConnectionInput, credentialCiphertext: Buffer | null): Promise<number> {
    const clientCode = input.clientCode ?? '';
    const client = this.findClientByCode(clientCode);
    if (!client) throw sqlError(51020, `Client '${clientCode}' does not exist.`);
    const fields = requireConnectionFields(input);
    validateCredentialCiphertext(fields.authenticationMethod, credentialCiphertext, fields.connectionName);
    this.requireNoConnectionConflict(client, undefined, fields);
    const connectionId = this.newId();
    this.connections.set(connectionId, {
      connectionId,
      clientId: client.clientId,
      clientCode,
      ...fields,
      hasCredential: credentialCiphertext !== null,
      lastTest: null,
    });
    if (credentialCiphertext !== null) this.credentialCiphertexts.set(connectionId, Buffer.from(credentialCiphertext));
    return connectionId;
  }

  async validateConnection(input: ConnectionInput, credentialCiphertext: Buffer | null): Promise<void> {
    this.validations += 1;
    const clientCode = input.clientCode ?? '';
    const client = this.findClientByCode(clientCode);
    if (!client) throw sqlError(51020, `Client '${clientCode}' does not exist.`);
    const fields = requireConnectionFields(input);
    validateCredentialCiphertext(fields.authenticationMethod, credentialCiphertext, fields.connectionName);
    this.requireNoConnectionConflict(client, undefined, fields);
  }

  async recordConnectionTest(
    connectionId: number,
    outcome: TestOutcome,
    testedTs?: Date,
    credentialCiphertext?: Buffer | null,
  ): Promise<void> {
    const existing = this.connections.get(connectionId);
    if (!existing) throw sqlError(51904, `Connection '${connectionId}' does not exist.`);
    this.recordedTests.push({ connectionId, outcome, testedTs });
    // DATETIME2(0): whole seconds.
    const when = new Date(Math.floor((testedTs ?? new Date()).getTime() / 1000) * 1000);
    this.connections.set(connectionId, {
      ...existing,
      hasCredential:
        outcome.succeeded && credentialCiphertext !== null && credentialCiphertext !== undefined
          ? true
          : existing.hasCredential,
      lastTest: {
        testedTs: when.toISOString(),
        status: outcome.succeeded ? 'Succeeded' : 'Failed',
        failureCategory: outcome.succeeded ? null : outcome.category,
        message: outcome.succeeded ? outcome.serverVersion : outcome.message,
      },
    });
    if (outcome.succeeded && credentialCiphertext) {
      this.credentialCiphertexts.set(connectionId, Buffer.from(credentialCiphertext));
    }
  }

  async updateConnection(connectionId: number, input: ConnectionChange, credentialCiphertext: Buffer | null): Promise<void> {
    const existing = this.connections.get(connectionId);
    if (!existing) throw sqlError(51904, `Connection '${connectionId}' does not exist.`);
    const fields = requireConnectionFields(input);
    const client = this.clients.get(existing.clientId);
    if (client) this.requireNoConnectionConflict(client, connectionId, fields);
    const existingCiphertext = this.credentialCiphertexts.get(connectionId) ?? null;
    const nextCiphertext = fields.authenticationMethod === 'Secret' ? credentialCiphertext ?? existingCiphertext : null;
    validateCredentialCiphertext(fields.authenticationMethod, nextCiphertext, fields.connectionName);
    // Any change to how the database is reached clears the latest test; a rename alone keeps it.
    const reachability = (record: ConnectionFields & Pick<ConnectionRecord, 'hasCredential'>) =>
      JSON.stringify([
        record.databaseEngine,
        record.serverName,
        record.port,
        record.databaseName,
        record.authenticationMethod,
        record.loginName,
        record.hasCredential,
        record.requiresEncryption,
        record.allowUntrustedCertificate,
      ]);
    const changed =
      reachability(existing) !==
        reachability({ ...fields, hasCredential: nextCiphertext !== null }) ||
      !sameCiphertext(existingCiphertext, nextCiphertext);
    this.connections.set(connectionId, {
      ...existing,
      ...fields,
      hasCredential: nextCiphertext !== null,
      lastTest: changed ? null : existing.lastTest,
    });
    if (nextCiphertext === null) this.credentialCiphertexts.delete(connectionId);
    else this.credentialCiphertexts.set(connectionId, Buffer.from(nextCiphertext));
  }

  async deleteConnection(connectionId: number): Promise<void> {
    if (!this.connections.has(connectionId)) throw sqlError(51904, `Connection '${connectionId}' does not exist.`);
    this.connections.delete(connectionId);
  }

  async listEnvironments(): Promise<EnvironmentRecord[]> {
    return [...this.environments.values()].sort((a, b) => a.sortOrder - b.sortOrder);
  }

  async getEnvironment(environmentCode: string): Promise<EnvironmentRecord | undefined> {
    return this.environments.get(environmentCode);
  }

  async updateEnvironment(environmentCode: string, input: EnvironmentChange): Promise<void> {
    const existing = this.environments.get(environmentCode);
    if (!existing) throw sqlError(51905, `Environment '${environmentCode}' does not exist. Use DEV, QA or PROD.`);
    const environmentName = input.environmentName ?? '';
    if (environmentName.trim() === '') {
      throw sqlError(51050, `Environment name '${environmentName}' is not valid: it must not be blank.`);
    }
    if (input.sortOrder === null) {
      throw sqlError(51052, `Sort order 'NULL' is not valid: use a number from 0 to 255.`);
    }
    const owner = [...this.environments.values()].find(
      (candidate) => candidate.sortOrder === input.sortOrder && candidate.environmentCode !== environmentCode,
    );
    if (owner) throw sqlError(51051, `Sort order ${input.sortOrder} is already used by environment '${owner.environmentCode}'.`);
    this.environments.set(environmentCode, { environmentCode, environmentName, sortOrder: input.sortOrder });
  }

  private requireDatabaseFields(input: { databaseName: string | null; databaseRole: string | null; environmentCode: string | null }) {
    const databaseName = input.databaseName ?? '';
    const databaseRole = input.databaseRole ?? 'NULL';
    const environmentCode = input.environmentCode === null ? null : (this.canonicalEnvironment(input.environmentCode) ?? input.environmentCode);
    if (databaseName.trim() === '') {
      throw sqlError(51038, `Database name '${databaseName}' is not valid: it must not be blank.`);
    }
    if (!DATABASE_ROLES.includes(databaseRole)) {
      throw sqlError(51032, `Database role '${databaseRole}' is unknown. Use WAREHOUSE or COMMON_LANDING.`);
    }
    if (databaseRole === 'WAREHOUSE') {
      const environment = environmentCode === null ? undefined : this.environments.get(environmentCode);
      if (!environment) {
        throw sqlError(51033, `Environment '${environmentCode ?? 'NULL'}' is unknown. Use DEV, QA or PROD.`);
      }
      return { databaseName, databaseRole, environmentCode: environment.environmentCode };
    }
    if (environmentCode !== null) {
      throw sqlError(
        51034,
        `The common Landing database cannot be given an environment, but environment '${environmentCode}' was given.`,
      );
    }
    return { databaseName, databaseRole, environmentCode: null };
  }

  private canonicalEnvironment(code: string): string | undefined {
    return [...this.environments.keys()].find((candidate) => candidate.toLowerCase() === code.toLowerCase());
  }

  private requireNoDatabaseConflict(
    client: Client,
    ownDatabaseId: number | undefined,
    fields: { databaseName: string; databaseRole: string; environmentCode: string | null },
  ): void {
    const siblings = [...this.databases.values()].filter(
      (database) => database.clientId === client.clientId && database.databaseId !== ownDatabaseId,
    );
    if (fields.databaseRole === 'WAREHOUSE') {
      const taken = siblings.find((database) => database.environmentCode === fields.environmentCode);
      if (taken) {
        throw sqlError(
          51035,
          `Environment ${fields.environmentCode} of client '${client.clientCode}' already has the warehouse database '${taken.databaseName}'.`,
        );
      }
    } else if (siblings.some((database) => database.databaseRole === 'COMMON_LANDING')) {
      throw sqlError(51036, `Client '${client.clientCode}' already has a common Landing database.`);
    }
    const sameName = siblings.find((database) => database.databaseName === fields.databaseName);
    if (sameName) {
      throw sqlError(51037, `Database '${fields.databaseName}' of client '${client.clientCode}' is already recorded as '${sameName.databaseRole}'.`);
    }
  }

  private requireNoConnectionConflict(
    client: Client,
    ownConnectionId: number | undefined,
    fields: { connectionName: string },
  ): void {
    const taken = [...this.connections.values()].find(
      (connection) =>
        connection.clientId === client.clientId &&
        connection.connectionId !== ownConnectionId &&
        connection.connectionName === fields.connectionName,
    );
    if (taken) {
      throw sqlError(51021, `Client '${client.clientCode}' already has a connection named '${fields.connectionName}'.`);
    }
  }
}

function requireClientFields(input: ClientInput): { clientCode: string; displayName: string } {
  const clientCode = input.clientCode ?? '';
  const displayName = input.displayName ?? '';
  if (!CLIENT_CODE.test(clientCode)) {
    throw sqlError(
      51002,
      `Client code '${clientCode}' is not valid: use only letters, digits and underscore, starting with a letter or underscore.`,
    );
  }
  if (displayName.trim() === '') {
    throw sqlError(51003, `Display name '${displayName}' is not valid: it must not be blank.`);
  }
  return { clientCode, displayName };
}

type ConnectionFields = Pick<
  ConnectionRecord,
  | 'connectionName'
  | 'databaseEngine'
  | 'serverName'
  | 'port'
  | 'databaseName'
  | 'authenticationMethod'
  | 'loginName'
  | 'requiresEncryption'
  | 'allowUntrustedCertificate'
>;

// The rules and messages of cfg.AddConnection and cfg.UpdateConnection, in the same order.
function requireConnectionFields(input: ConnectionValues): ConnectionFields {
  const connectionName = input.connectionName ?? '';
  const databaseEngine = input.databaseEngine ?? 'NULL';
  const serverName = input.serverName ?? '';
  const authenticationMethod = input.authenticationMethod ?? 'NULL';
  const { loginName, port } = input;
  if (connectionName.trim() === '') {
    throw sqlError(51026, `Connection name '${connectionName}' is not valid: it must not be blank.`);
  }
  if (!DATABASE_ENGINES.includes(databaseEngine)) {
    throw sqlError(51027, `Database engine '${databaseEngine}' is not supported. Use SQL Server or PostgreSQL.`);
  }
  if (serverName.trim() === '') {
    throw sqlError(51024, `Server name '${serverName}' is not valid: it must not be blank.`);
  }
  if (port !== null && (port < 1 || port > 65535)) {
    throw sqlError(51029, `Port '${port}' is not valid: use a number from 1 to 65535, or none for the engine's default port.`);
  }
  if (!AUTHENTICATION_METHODS.includes(authenticationMethod)) {
    throw sqlError(51025, `Authentication method '${authenticationMethod}' is unknown. Use Secret, ManagedIdentity or Integrated.`);
  }
  if (databaseEngine === 'PostgreSQL' && authenticationMethod === 'Integrated') {
    throw sqlError(51028, `Authentication method 'Integrated' is not allowed for database engine 'PostgreSQL'. Use Secret or ManagedIdentity.`);
  }
  const hasLogin = loginName !== null && loginName.trim() !== '';
  if ((authenticationMethod === 'Secret') !== hasLogin || (authenticationMethod !== 'Secret' && loginName !== null)) {
    throw sqlError(51080, `Connection '${connectionName}' needs a login name when its authentication method is Secret, and must have none otherwise.`);
  }
  return {
    connectionName,
    databaseEngine,
    serverName,
    port,
    databaseName: input.databaseName,
    authenticationMethod,
    loginName,
    requiresEncryption: input.requiresEncryption,
    allowUntrustedCertificate: input.allowUntrustedCertificate,
  };
}

function validateCredentialCiphertext(authenticationMethod: string, ciphertext: Buffer | null, connectionName: string): void {
  if ((authenticationMethod === 'Secret') !== (ciphertext !== null)) {
    throw sqlError(
      51023,
      `Connection '${connectionName}' needs an encrypted credential when its authentication method is Secret, and must have none otherwise.`,
    );
  }
}

function sameCiphertext(left: Buffer | null, right: Buffer | null): boolean {
  return left === null ? right === null : right !== null && left.equals(right);
}

// Accepts any session token, which lets the route tests call the API as a signed-in user.
export const signedInAuthStore: AuthStore = {
  async findUserForSignIn() {
    return undefined;
  },
  async createSession() {},
  async findSession() {
    return { userId: 1, username: 'alice' };
  },
  async deleteSession() {},
  async deleteExpiredSessions() {},
};

export const sessionCookie = { cookie: `${SESSION_COOKIE_NAME}=test-session-token` };

// A tester that must not be reached: the configuration route tests never test a connection.
const unreachableTester: ConnectionTester = async () => {
  throw new Error('the connection tester must not be called');
};

export interface TestAppOptions {
  logger?: FastifyServerOptions['logger'];
  connectionTester?: ConnectionTester;
  pendingTestResults?: PendingTestResults;
  schemaMetadataStore?: SchemaMetadataStore;
  schemaDiscoverer?: SchemaDiscoverer;
}

export function appWith(
  store: ConfigurationStore,
  {
    logger = false,
    connectionTester = unreachableTester,
    pendingTestResults,
    schemaMetadataStore,
    schemaDiscoverer,
  }: TestAppOptions = {},
) {
  return buildApp({
    checkDatabase: async () => {},
    authStore: signedInAuthStore,
    configurationStore: store,
    credentialCipher: createCredentialCipher(Buffer.alloc(32)),
    logger,
    connectionTester,
    ...(pendingTestResults ? { pendingTestResults } : {}),
    ...(schemaMetadataStore ? { schemaMetadataStore } : {}),
    ...(schemaDiscoverer ? { schemaDiscoverer } : {}),
  });
}

export type TestApp = ReturnType<typeof appWith>;
export type Payload = Record<string, unknown>;

export function get(app: TestApp, url: string, headers: Record<string, string> = sessionCookie) {
  return app.inject({ method: 'GET', url, headers });
}

export function send(app: TestApp, method: 'POST' | 'PUT' | 'DELETE', url: string, payload?: Payload, headers: Record<string, string> = sessionCookie) {
  return app.inject({ method, url, headers, ...(payload === undefined ? {} : { payload }) });
}

export function bodyOf(response: { body: string }): Payload {
  return JSON.parse(response.body) as Payload;
}

export function seededStore(): FakeConfigurationStore {
  const store = new FakeConfigurationStore();
  store.clients.set(1, { clientId: 1, clientCode: 'acme', displayName: 'Acme Corporation' });
  store.servers.set(1, { clientId: 1, clientCode: 'acme', serverName: 'sql-acme-01' });
  store.databases.set(2, {
    databaseId: 2,
    clientId: 1,
    clientCode: 'acme',
    databaseName: 'AcmeWarehouse',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'DEV',
  });
  store.connections.set(3, {
    connectionId: 3,
    clientId: 1,
    clientCode: 'acme',
    connectionName: 'acme-warehouse',
    databaseEngine: 'SQL Server',
    serverName: 'sql-acme-01',
    port: null,
    databaseName: 'AcmeWarehouse',
    authenticationMethod: 'Secret',
    loginName: 'maryam_loader',
    hasCredential: false,
    requiresEncryption: true,
    allowUntrustedCertificate: false,
    lastTest: null,
  });
  return store;
}

