import assert from 'node:assert/strict';
import type { FastifyServerOptions } from 'fastify';
import { Writable } from 'node:stream';
import { test } from 'node:test';
import { buildApp } from './app.js';
import { AUTHENTICATION_REQUIRED_MESSAGE, type AuthStore } from './auth.js';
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
  EnvironmentChange,
  EnvironmentRecord,
  ServerChange,
  ServerInput,
  ServerRecord,
} from './configuration.js';
import { SESSION_COOKIE_NAME } from './session.js';

// A procedure error as mssql presents it: the THROW number and the THROW message.
function sqlError(number: number, message: string): Error {
  return Object.assign(new Error(message), { number });
}

const CLIENT_CODE = /^[A-Za-z_][A-Za-z0-9_]*$/;
const DATABASE_ROLES = ['WAREHOUSE', 'COMMON_LANDING'];
const AUTHENTICATION_METHODS = ['Secret', 'ManagedIdentity', 'Integrated'];
const CREDENTIAL_REFERENCE = /^[a-z][a-z0-9+.-]*:\/\/\S+$/;

// An in-memory stand-in for the mssql store that holds the same rules and error numbers as the cfg procedures.
class FakeConfigurationStore implements ConfigurationStore {
  readonly clients = new Map<number, Client>();
  readonly servers = new Map<number, ServerRecord>();
  readonly databases = new Map<number, ClientDatabaseRecord>();
  readonly connections = new Map<number, ConnectionRecord>();
  // Inserted out of order to show that listing sorts by sort order.
  readonly environments = new Map<string, EnvironmentRecord>([
    ['PROD', { environmentCode: 'PROD', environmentName: 'Production', sortOrder: 3 }],
    ['DEV', { environmentCode: 'DEV', environmentName: 'Development', sortOrder: 1 }],
    ['QA', { environmentCode: 'QA', environmentName: 'Quality assurance', sortOrder: 2 }],
  ]);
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
      if (connection.clientId === clientId) this.connections.set(connection.connectionId, { ...connection, serverName });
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

  async addConnection(input: ConnectionInput): Promise<number> {
    const clientCode = input.clientCode ?? '';
    const client = this.findClientByCode(clientCode);
    if (!client) throw sqlError(51020, `Client '${clientCode}' does not exist.`);
    const fields = requireConnectionFields(input);
    this.requireNoConnectionConflict(client, undefined, fields);
    const connectionId = this.newId();
    this.connections.set(connectionId, { connectionId, clientId: client.clientId, clientCode, ...fields });
    return connectionId;
  }

  async updateConnection(connectionId: number, input: ConnectionChange): Promise<void> {
    const existing = this.connections.get(connectionId);
    if (!existing) throw sqlError(51904, `Connection '${connectionId}' does not exist.`);
    const fields = requireConnectionFields(input);
    const client = this.clients.get(existing.clientId);
    if (client) this.requireNoConnectionConflict(client, connectionId, fields);
    this.connections.set(connectionId, { ...existing, ...fields });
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

function requireConnectionFields(input: {
  connectionName: string | null;
  serverName: string | null;
  databaseName: string | null;
  authenticationMethod: string | null;
  credentialRef: string | null;
}): {
  connectionName: string;
  serverName: string;
  databaseName: string | null;
  authenticationMethod: string;
  credentialRef: string | null;
} {
  const connectionName = input.connectionName ?? '';
  const serverName = input.serverName ?? '';
  const authenticationMethod = input.authenticationMethod ?? 'NULL';
  const credentialRef = input.credentialRef;
  if (connectionName.trim() === '') {
    throw sqlError(51026, `Connection name '${connectionName}' is not valid: it must not be blank.`);
  }
  if (serverName.trim() === '') {
    throw sqlError(51024, `Server name '${serverName}' is not valid: it must not be blank.`);
  }
  if (!AUTHENTICATION_METHODS.includes(authenticationMethod)) {
    throw sqlError(51025, `Authentication method '${authenticationMethod}' is unknown. Use Secret, ManagedIdentity or Integrated.`);
  }
  if (credentialRef !== null && !CREDENTIAL_REFERENCE.test(credentialRef)) {
    // The rejected value is not echoed: it may be a real secret.
    throw sqlError(
      51022,
      `The credential reference of connection '${connectionName}' must be a reference such as keyvault://vault/secret, not a secret value.`,
    );
  }
  if ((authenticationMethod === 'Secret') !== (credentialRef !== null)) {
    throw sqlError(
      51023,
      `Connection '${connectionName}' needs a credential reference when its authentication method is Secret, and must have none otherwise.`,
    );
  }
  return { connectionName, serverName, databaseName: input.databaseName, authenticationMethod, credentialRef };
}

// Accepts any session token, which lets the route tests call the API as a signed-in user.
const signedInAuthStore: AuthStore = {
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

const sessionCookie = { cookie: `${SESSION_COOKIE_NAME}=test-session-token` };

function appWith(store: ConfigurationStore, logger: FastifyServerOptions['logger'] = false) {
  return buildApp({ checkDatabase: async () => {}, authStore: signedInAuthStore, configurationStore: store, logger });
}

type TestApp = ReturnType<typeof appWith>;
type Payload = Record<string, unknown>;

function get(app: TestApp, url: string) {
  return app.inject({ method: 'GET', url, headers: sessionCookie });
}

function send(app: TestApp, method: 'POST' | 'PUT' | 'DELETE', url: string, payload?: Payload) {
  return app.inject({ method, url, headers: sessionCookie, ...(payload === undefined ? {} : { payload }) });
}

function bodyOf(response: { body: string }): Payload {
  return JSON.parse(response.body) as Payload;
}

function seededStore(): FakeConfigurationStore {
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
    serverName: 'sql-acme-01',
    databaseName: 'AcmeWarehouse',
    authenticationMethod: 'Secret',
    credentialRef: 'keyvault://maryam-dev/sql-password',
  });
  return store;
}

test('every configuration route requires a session', async () => {
  // The proxy throws as soon as a route touches the store, so a route reached without a session fails loudly.
  const untouchedStore = new Proxy({} as ConfigurationStore, {
    get() {
      throw new Error('the store must not be called without a session');
    },
  });
  const app = appWith(untouchedStore);
  const routes: Array<['GET' | 'POST' | 'PUT' | 'DELETE', string]> = [
    ['GET', '/api/clients'],
    ['POST', '/api/clients'],
    ['GET', '/api/clients/1'],
    ['PUT', '/api/clients/1'],
    ['DELETE', '/api/clients/1'],
    ['GET', '/api/servers'],
    ['POST', '/api/servers'],
    ['GET', '/api/servers/1'],
    ['PUT', '/api/servers/1'],
    ['DELETE', '/api/servers/1'],
    ['GET', '/api/client-databases'],
    ['POST', '/api/client-databases'],
    ['GET', '/api/client-databases/2'],
    ['PUT', '/api/client-databases/2'],
    ['DELETE', '/api/client-databases/2'],
    ['GET', '/api/connections'],
    ['POST', '/api/connections'],
    ['GET', '/api/connections/3'],
    ['PUT', '/api/connections/3'],
    ['DELETE', '/api/connections/3'],
    ['GET', '/api/environments'],
    ['GET', '/api/environments/DEV'],
    ['PUT', '/api/environments/DEV'],
    ['POST', '/api/environments'],
    ['DELETE', '/api/environments'],
    ['POST', '/api/environments/DEV'],
    ['DELETE', '/api/environments/DEV'],
  ];
  for (const [method, url] of routes) {
    const response = await app.inject({ method, url, payload: method === 'GET' || method === 'DELETE' ? undefined : {} });
    assert.equal(response.statusCode, 401, `${method} ${url}`);
    assert.deepEqual(response.json(), { error: AUTHENTICATION_REQUIRED_MESSAGE }, `${method} ${url}`);
  }
});

test('clients are listed, read, created, changed and deleted', async () => {
  const store = seededStore();
  const app = appWith(store);

  const listed = await get(app, '/api/clients');
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(listed.json(), [{ clientId: 1, clientCode: 'acme', displayName: 'Acme Corporation' }]);

  const viewed = await get(app, '/api/clients/1');
  assert.equal(viewed.statusCode, 200);
  assert.deepEqual(viewed.json(), { clientId: 1, clientCode: 'acme', displayName: 'Acme Corporation' });

  const created = await send(app, 'POST', '/api/clients', { clientCode: 'globex', displayName: 'Globex' });
  assert.equal(created.statusCode, 201);
  assert.deepEqual(created.json(), { clientId: 100, clientCode: 'globex', displayName: 'Globex' });
  assert.deepEqual(await store.getClient(100), { clientId: 100, clientCode: 'globex', displayName: 'Globex' });

  const updated = await send(app, 'PUT', '/api/clients/100', { clientCode: 'globex', displayName: 'Globex International' });
  assert.equal(updated.statusCode, 200);
  assert.deepEqual(updated.json(), { clientId: 100, clientCode: 'globex', displayName: 'Globex International' });

  const removed = await send(app, 'DELETE', '/api/clients/100');
  assert.equal(removed.statusCode, 200);
  assert.deepEqual(removed.json(), { ok: true });
  assert.equal(await store.getClient(100), undefined);
});

test('a missing or malformed client id is a 404 with the procedure wording', async () => {
  const app = appWith(seededStore());
  for (const id of ['999', 'abc', '0', '-1']) {
    const response = await get(app, `/api/clients/${id}`);
    assert.equal(response.statusCode, 404, id);
    assert.deepEqual(response.json(), { error: `Client '${id}' does not exist.`, code: '51901' }, id);
  }
  const changed = await send(app, 'PUT', '/api/clients/abc', { clientCode: 'acme', displayName: 'Acme' });
  assert.equal(changed.statusCode, 404);
  const removed = await send(app, 'DELETE', '/api/clients/abc');
  assert.equal(removed.statusCode, 404);
  assert.deepEqual(removed.json(), { error: "Client 'abc' does not exist.", code: '51901' });
});

test('a client that breaks a rule is a 400 carrying the procedure message and code', async () => {
  const app = appWith(seededStore());

  const duplicate = await send(app, 'POST', '/api/clients', { clientCode: 'acme', displayName: 'Another Acme' });
  assert.equal(duplicate.statusCode, 400);
  assert.deepEqual(duplicate.json(), { error: "Client code 'acme' is already in use.", code: '51001' });

  const badCode = await send(app, 'POST', '/api/clients', { clientCode: 'bad code!', displayName: 'Bad' });
  assert.equal(badCode.statusCode, 400);
  assert.equal(bodyOf(badCode).code, '51002');
  assert.match(String(bodyOf(badCode).error), /not valid/);

  const blankName = await send(app, 'POST', '/api/clients', { clientCode: 'new_client' });
  assert.equal(blankName.statusCode, 400);
  assert.equal(bodyOf(blankName).code, '51003');

  const badUpdate = await send(app, 'PUT', '/api/clients/1', { clientCode: 'acme', displayName: '  ' });
  assert.equal(badUpdate.statusCode, 400);
  assert.equal(bodyOf(badUpdate).code, '51003');
});

test('a client still referenced by its server cannot be deleted', async () => {
  const app = appWith(seededStore());
  const response = await send(app, 'DELETE', '/api/clients/1');
  assert.equal(response.statusCode, 400);
  const body = bodyOf(response);
  assert.equal(body.code, '51060');
  assert.match(String(body.error), /still has server 'sql-acme-01'/);
});

test('servers are listed, read, created, changed and deleted by client id', async () => {
  const store = seededStore();
  store.clients.set(4, { clientId: 4, clientCode: 'globex', displayName: 'Globex' });
  const app = appWith(store);

  const listed = await get(app, '/api/servers');
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(listed.json(), [{ clientId: 1, clientCode: 'acme', serverName: 'sql-acme-01' }]);

  const viewed = await get(app, '/api/servers/1');
  assert.equal(viewed.statusCode, 200);
  assert.deepEqual(viewed.json(), { clientId: 1, clientCode: 'acme', serverName: 'sql-acme-01' });

  const created = await send(app, 'POST', '/api/servers', { clientCode: 'globex', serverName: 'sql-globex-01' });
  assert.equal(created.statusCode, 201);
  assert.deepEqual(created.json(), { clientId: 4, clientCode: 'globex', serverName: 'sql-globex-01' });

  const updated = await send(app, 'PUT', '/api/servers/4', { serverName: 'sql-globex-02' });
  assert.equal(updated.statusCode, 200);
  assert.deepEqual(updated.json(), { clientId: 4, clientCode: 'globex', serverName: 'sql-globex-02' });

  const removed = await send(app, 'DELETE', '/api/servers/4');
  assert.equal(removed.statusCode, 200);
  assert.deepEqual(removed.json(), { ok: true });
  assert.equal(await store.getServer(4), undefined);
});

test('server routes answer 404 for a missing server and 400 for a broken rule', async () => {
  const app = appWith(seededStore());

  for (const [method, id] of [
    ['GET', '999'],
    ['GET', 'abc'],
    ['PUT', '999'],
    ['DELETE', '999'],
  ] as const) {
    const response = method === 'GET' ? await get(app, `/api/servers/${id}`) : await send(app, method, `/api/servers/${id}`, method === 'PUT' ? { serverName: 'x' } : undefined);
    assert.equal(response.statusCode, 404, `${method} ${id}`);
    assert.deepEqual(response.json(), { error: `Server of client '${id}' does not exist.`, code: '51902' }, `${method} ${id}`);
  }

  const unknownClient = await send(app, 'POST', '/api/servers', { clientCode: 'nobody', serverName: 'sql-nobody' });
  assert.equal(unknownClient.statusCode, 400);
  assert.deepEqual(unknownClient.json(), { error: "Client 'nobody' does not exist.", code: '51010' });

  const blank = await send(app, 'POST', '/api/servers', { clientCode: 'acme', serverName: '  ' });
  assert.equal(blank.statusCode, 400);
  assert.equal(bodyOf(blank).code, '51013');

  const secondServer = await send(app, 'POST', '/api/servers', { clientCode: 'acme', serverName: 'sql-acme-02' });
  assert.equal(secondServer.statusCode, 400);
  assert.equal(bodyOf(secondServer).code, '51011');

  const badRename = await send(app, 'PUT', '/api/servers/1', { serverName: '' });
  assert.equal(badRename.statusCode, 400);
  assert.equal(bodyOf(badRename).code, '51013');
});

test('a server with databases cannot be deleted', async () => {
  const app = appWith(seededStore());
  const response = await send(app, 'DELETE', '/api/servers/1');
  assert.equal(response.statusCode, 400);
  const body = bodyOf(response);
  assert.equal(body.code, '51061');
  assert.match(String(body.error), /still has databases 'AcmeWarehouse'/);
});

test('client databases are listed, read, created, changed and deleted', async () => {
  const store = seededStore();
  const app = appWith(store);

  const listed = await get(app, '/api/client-databases');
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(listed.json(), [
    {
      databaseId: 2,
      clientId: 1,
      clientCode: 'acme',
      databaseName: 'AcmeWarehouse',
      databaseRole: 'WAREHOUSE',
      environmentCode: 'DEV',
    },
  ]);

  const viewed = await get(app, '/api/client-databases/2');
  assert.equal(viewed.statusCode, 200);
  assert.equal(bodyOf(viewed).databaseName, 'AcmeWarehouse');

  const created = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'acme',
    databaseName: 'AcmeLanding',
    databaseRole: 'COMMON_LANDING',
    environmentCode: null,
  });
  assert.equal(created.statusCode, 201);
  assert.deepEqual(created.json(), {
    databaseId: 100,
    clientId: 1,
    clientCode: 'acme',
    databaseName: 'AcmeLanding',
    databaseRole: 'COMMON_LANDING',
    environmentCode: null,
  });

  const updated = await send(app, 'PUT', '/api/client-databases/100', {
    databaseName: 'AcmeLanding',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'QA',
  });
  assert.equal(updated.statusCode, 200);
  assert.deepEqual(updated.json(), {
    databaseId: 100,
    clientId: 1,
    clientCode: 'acme',
    databaseName: 'AcmeLanding',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'QA',
  });

  const removed = await send(app, 'DELETE', '/api/client-databases/100');
  assert.equal(removed.statusCode, 200);
  assert.deepEqual(removed.json(), { ok: true });
  assert.equal(await store.getClientDatabase(100), undefined);
});

test('client database routes answer 404 for a missing record and 400 for a broken rule', async () => {
  const app = appWith(seededStore());

  const missing = await get(app, '/api/client-databases/999');
  assert.equal(missing.statusCode, 404);
  assert.deepEqual(missing.json(), { error: "Database '999' does not exist.", code: '51903' });

  const missingUpdate = await send(app, 'PUT', '/api/client-databases/999', {
    databaseName: 'X',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'DEV',
  });
  assert.equal(missingUpdate.statusCode, 404);
  assert.deepEqual(missingUpdate.json(), { error: "Database '999' does not exist.", code: '51903' });

  const missingDelete = await send(app, 'DELETE', '/api/client-databases/999');
  assert.equal(missingDelete.statusCode, 404);
  assert.equal(bodyOf(missingDelete).code, '51903');

  const badRole = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'acme',
    databaseName: 'AcmeReporting',
    databaseRole: 'REPORTING',
  });
  assert.equal(badRole.statusCode, 400);
  assert.deepEqual(badRole.json(), {
    error: "Database role 'REPORTING' is unknown. Use WAREHOUSE or COMMON_LANDING.",
    code: '51032',
  });

  const unknownEnvironment = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'acme',
    databaseName: 'AcmeReporting',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'TEST',
  });
  assert.equal(unknownEnvironment.statusCode, 400);
  assert.equal(bodyOf(unknownEnvironment).code, '51033');

  const landingWithEnvironment = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'acme',
    databaseName: 'AcmeLanding',
    databaseRole: 'COMMON_LANDING',
    environmentCode: 'DEV',
  });
  assert.equal(landingWithEnvironment.statusCode, 400);
  assert.equal(bodyOf(landingWithEnvironment).code, '51034');

  const duplicateWarehouse = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'acme',
    databaseName: 'AnotherWarehouse',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'DEV',
  });
  assert.equal(duplicateWarehouse.statusCode, 400);
  assert.equal(bodyOf(duplicateWarehouse).code, '51035');

  const unknownClient = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'nobody',
    databaseName: 'X',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'DEV',
  });
  assert.equal(unknownClient.statusCode, 400);
  assert.equal(bodyOf(unknownClient).code, '51030');
});

test('connections are listed, read, created, changed and deleted with the credential reference', async () => {
  const store = seededStore();
  const app = appWith(store);

  const listed = await get(app, '/api/connections');
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(listed.json(), [
    {
      connectionId: 3,
      clientId: 1,
      clientCode: 'acme',
      connectionName: 'acme-warehouse',
      serverName: 'sql-acme-01',
      databaseName: 'AcmeWarehouse',
      authenticationMethod: 'Secret',
      credentialRef: 'keyvault://maryam-dev/sql-password',
    },
  ]);

  const viewed = await get(app, '/api/connections/3');
  assert.equal(viewed.statusCode, 200);
  assert.equal(bodyOf(viewed).credentialRef, 'keyvault://maryam-dev/sql-password');

  const created = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-sources',
    serverName: 'sql-acme-01',
    databaseName: null,
    authenticationMethod: 'ManagedIdentity',
    credentialRef: null,
  });
  assert.equal(created.statusCode, 201);
  assert.deepEqual(created.json(), {
    connectionId: 100,
    clientId: 1,
    clientCode: 'acme',
    connectionName: 'acme-sources',
    serverName: 'sql-acme-01',
    databaseName: null,
    authenticationMethod: 'ManagedIdentity',
    credentialRef: null,
  });

  const updated = await send(app, 'PUT', '/api/connections/100', {
    connectionName: 'acme-sources',
    serverName: 'sql-acme-01',
    databaseName: 'AcmeSources',
    authenticationMethod: 'Secret',
    credentialRef: 'keyvault://maryam-dev/sources-password',
  });
  assert.equal(updated.statusCode, 200);
  assert.deepEqual(updated.json(), {
    connectionId: 100,
    clientId: 1,
    clientCode: 'acme',
    connectionName: 'acme-sources',
    serverName: 'sql-acme-01',
    databaseName: 'AcmeSources',
    authenticationMethod: 'Secret',
    credentialRef: 'keyvault://maryam-dev/sources-password',
  });

  const removed = await send(app, 'DELETE', '/api/connections/100');
  assert.equal(removed.statusCode, 200);
  assert.deepEqual(removed.json(), { ok: true });
  assert.equal(await store.getConnection(100), undefined);
});

test('a connection given a secret value is refused without echoing it', async () => {
  const app = appWith(seededStore());
  const secretValue = 'P@ssw0rd-not-a-reference';
  const response = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-secret',
    serverName: 'sql-acme-01',
    databaseName: 'AcmeWarehouse',
    authenticationMethod: 'Secret',
    credentialRef: secretValue,
  });
  assert.equal(response.statusCode, 400);
  const body = bodyOf(response);
  assert.equal(body.code, '51022');
  assert.match(String(body.error), /must be a reference/);
  assert.equal(response.body.includes(secretValue), false, 'the response echoes the secret value');
});

test('connection routes answer 404 for a missing record and 400 for a broken rule', async () => {
  const app = appWith(seededStore());

  const missing = await get(app, '/api/connections/999');
  assert.equal(missing.statusCode, 404);
  assert.deepEqual(missing.json(), { error: "Connection '999' does not exist.", code: '51904' });

  const missingUpdate = await send(app, 'PUT', '/api/connections/999', {
    connectionName: 'x',
    serverName: 'sql-acme-01',
    authenticationMethod: 'Integrated',
  });
  assert.equal(missingUpdate.statusCode, 404);
  assert.equal(bodyOf(missingUpdate).code, '51904');

  const missingDelete = await send(app, 'DELETE', '/api/connections/999');
  assert.equal(missingDelete.statusCode, 404);
  assert.equal(bodyOf(missingDelete).code, '51904');

  const duplicate = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-warehouse',
    serverName: 'sql-acme-01',
    authenticationMethod: 'Integrated',
  });
  assert.equal(duplicate.statusCode, 400);
  assert.deepEqual(duplicate.json(), {
    error: "Client 'acme' already has a connection named 'acme-warehouse'.",
    code: '51021',
  });

  const unknownMethod = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-other',
    serverName: 'sql-acme-01',
    authenticationMethod: 'Password',
  });
  assert.equal(unknownMethod.statusCode, 400);
  assert.equal(bodyOf(unknownMethod).code, '51025');

  const missingReference = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-other',
    serverName: 'sql-acme-01',
    authenticationMethod: 'Secret',
    credentialRef: null,
  });
  assert.equal(missingReference.statusCode, 400);
  assert.equal(bodyOf(missingReference).code, '51023');

  const unexpectedReference = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-other',
    serverName: 'sql-acme-01',
    authenticationMethod: 'Integrated',
    credentialRef: 'keyvault://maryam-dev/not-needed',
  });
  assert.equal(unexpectedReference.statusCode, 400);
  assert.equal(bodyOf(unexpectedReference).code, '51023');
});

test('environments are listed in sort order and read by code', async () => {
  const app = appWith(seededStore());

  const listed = await get(app, '/api/environments');
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(listed.json(), [
    { environmentCode: 'DEV', environmentName: 'Development', sortOrder: 1 },
    { environmentCode: 'QA', environmentName: 'Quality assurance', sortOrder: 2 },
    { environmentCode: 'PROD', environmentName: 'Production', sortOrder: 3 },
  ]);

  const viewed = await get(app, '/api/environments/QA');
  assert.equal(viewed.statusCode, 200);
  assert.deepEqual(viewed.json(), { environmentCode: 'QA', environmentName: 'Quality assurance', sortOrder: 2 });

  const unknown = await get(app, '/api/environments/TEST');
  assert.equal(unknown.statusCode, 404);
  assert.deepEqual(unknown.json(), {
    error: "Environment 'TEST' does not exist. Use DEV, QA or PROD.",
    code: '51905',
  });
});

test('an environment can only have its name and sort order changed', async () => {
  const store = seededStore();
  const app = appWith(store);

  const updated = await send(app, 'PUT', '/api/environments/QA', { environmentName: 'Test', sortOrder: 2 });
  assert.equal(updated.statusCode, 200);
  assert.deepEqual(updated.json(), { environmentCode: 'QA', environmentName: 'Test', sortOrder: 2 });

  // A sort order typed as text in a form is accepted.
  const reordered = await send(app, 'PUT', '/api/environments/PROD', { environmentName: 'Production', sortOrder: '4' });
  assert.equal(reordered.statusCode, 200);
  assert.equal(bodyOf(reordered).sortOrder, 4);

  const duplicateSortOrder = await send(app, 'PUT', '/api/environments/QA', { environmentName: 'Test', sortOrder: 1 });
  assert.equal(duplicateSortOrder.statusCode, 400);
  assert.deepEqual(duplicateSortOrder.json(), {
    error: "Sort order 1 is already used by environment 'DEV'.",
    code: '51051',
  });

  const blankName = await send(app, 'PUT', '/api/environments/QA', { environmentName: ' ', sortOrder: 2 });
  assert.equal(blankName.statusCode, 400);
  assert.equal(bodyOf(blankName).code, '51050');

  const missingSortOrder = await send(app, 'PUT', '/api/environments/QA', { environmentName: 'Test' });
  assert.equal(missingSortOrder.statusCode, 400);
  assert.equal(bodyOf(missingSortOrder).code, '51052');

  const unknown = await send(app, 'PUT', '/api/environments/TEST', { environmentName: 'Test', sortOrder: 2 });
  assert.equal(unknown.statusCode, 404);
  assert.deepEqual(unknown.json(), {
    error: "Environment 'TEST' does not exist. Use DEV, QA or PROD.",
    code: '51905',
  });
});

test('creating or deleting an environment is not allowed', async () => {
  const store = seededStore();
  const app = appWith(store);
  const before = await store.listEnvironments();

  const requests: Array<['POST' | 'DELETE', string]> = [
    ['POST', '/api/environments'],
    ['DELETE', '/api/environments'],
    ['POST', '/api/environments/DEV'],
    ['DELETE', '/api/environments/DEV'],
  ];
  for (const [method, url] of requests) {
    const response = await send(app, method, url, method === 'POST' ? { environmentCode: 'TEST' } : undefined);
    assert.equal(response.statusCode, 405, `${method} ${url}`);
    assert.match(String(bodyOf(response).error), /cannot be created or deleted/);
  }
  assert.deepEqual(await store.listEnvironments(), before);
});

test('an unexpected error is a generic 500 logged server-side without database details', async () => {
  const entries: string[] = [];
  const stream = new Writable({
    write(chunk, _encoding, callback) {
      entries.push(String(chunk));
      callback();
    },
  });
  const store = seededStore();
  store.listClients = async () => {
    throw new Error("connect ECONNREFUSED 10.0.0.5:1433 while reading cfg.Client for value 'secret-ish'");
  };
  const app = appWith(store, { level: 'error', stream });

  const response = await get(app, '/api/clients');
  assert.equal(response.statusCode, 500);
  assert.deepEqual(response.json(), { error: 'Internal server error.' });
  for (const text of ['ECONNREFUSED', '1433', 'cfg.Client', 'secret-ish']) {
    assert.equal(response.body.includes(text), false, `the response body mentions "${text}"`);
  }
  assert.equal(entries.some((entry) => entry.includes('ECONNREFUSED')), true, 'the failure was not logged');
});

test('an unexpected procedure error is also a generic 500', async () => {
  const store = seededStore();
  store.addClient = async () => {
    throw sqlError(50000, 'A procedure error outside the 51xxx blocks.');
  };
  const app = appWith(store);
  const response = await send(app, 'POST', '/api/clients', { clientCode: 'new_client', displayName: 'New' });
  assert.equal(response.statusCode, 500);
  assert.deepEqual(response.json(), { error: 'Internal server error.' });
});

test('a malformed JSON body is still a 400', async () => {
  const app = appWith(seededStore());
  const response = await app.inject({
    method: 'POST',
    url: '/api/clients',
    headers: { ...sessionCookie, 'content-type': 'application/json' },
    payload: '{"clientCode":',
  });
  assert.equal(response.statusCode, 400);
});
