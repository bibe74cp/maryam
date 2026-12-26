import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import { mapSqlError } from './api-errors.js';
import type { CredentialCipher } from './credential-encryption.js';
import { connectionInputFromBody, connectionValuesFromBody, type FieldError } from './connection-fields.js';
import { connectionFingerprint, type PendingTestResults } from './pending-test-results.js';
import type {
  ClientDatabaseChange,
  ClientDatabaseInput,
  ClientDatabaseRecord,
  ClientInput,
  Client,
  ConfigurationStore,
  ConnectionRecord,
  EnvironmentChange,
  EnvironmentRecord,
  ServerChange,
  ServerInput,
  ServerRecord,
} from './configuration.js';

type JsonObject = Record<string, unknown>;

// The codes and wordings match the ones the cfg procedures throw, so a missing record reads the same on every route.
const CLIENT_NOT_FOUND = '51901';
const SERVER_NOT_FOUND = '51902';
const DATABASE_NOT_FOUND = '51903';
export const CONNECTION_NOT_FOUND = '51904';
const ENVIRONMENT_NOT_FOUND = '51905';

const clientNotFound = (id: string) => `Client '${id}' does not exist.`;
const serverNotFound = (id: string) => `Server of client '${id}' does not exist.`;
const databaseNotFound = (id: string) => `Database '${id}' does not exist.`;
export const connectionNotFound = (id: string) => `Connection '${id}' does not exist.`;
const environmentNotFound = (code: string) => `Environment '${code}' does not exist. Use DEV, QA or PROD.`;

export function jsonBody(request: FastifyRequest): JsonObject {
  const body: unknown = request.body;
  return body !== null && typeof body === 'object' && !Array.isArray(body) ? (body as JsonObject) : {};
}

// A missing or non-text field becomes null, so the procedure answers with its own validation message.
function textField(body: JsonObject, name: string): string | null {
  const value = body[name];
  return typeof value === 'string' ? value : null;
}

function integerField(body: JsonObject, name: string): number | null {
  const value = body[name];
  if (typeof value === 'number' && Number.isInteger(value)) return value;
  if (typeof value === 'string' && /^-?\d+$/.test(value.trim())) return Number(value.trim());
  return null;
}

// Accepts only positive whole numbers; anything else cannot name a record, so it is answered with a 404.
export function parseId(raw: string): number | undefined {
  return /^[1-9][0-9]*$/.test(raw) ? Number(raw) : undefined;
}

export function notFound(reply: FastifyReply, code: string, error: string): FastifyReply {
  return reply.code(404).send({ error, code });
}

// A cfg procedure error becomes its 400 or 404 with the procedure's message; anything else is rethrown to the
// generic error handler, so the response never carries database details.
export function replyWithMappedError(reply: FastifyReply, error: unknown): FastifyReply {
  const mapped = mapSqlError(error);
  if (!mapped) throw error;
  return reply.code(mapped.statusCode).send({ error: mapped.error, code: mapped.code });
}

export function replyWithFieldError(reply: FastifyReply, error: FieldError): FastifyReply {
  return reply.code(400).send({ error: error.error, code: error.code });
}

export interface ConfigurationRouteOptions {
  // The outcome of an unsaved test, stored with the connection when the same values are saved right afterwards.
  pendingTestResults?: PendingTestResults;
  credentialCipher?: CredentialCipher;
}

export function registerConfigurationRoutes(
  app: FastifyInstance,
  store: ConfigurationStore,
  { pendingTestResults, credentialCipher }: ConfigurationRouteOptions = {},
): void {
  app.get('/api/clients', async () => store.listClients());

  app.post('/api/clients', async (request, reply) => {
    const body = jsonBody(request);
    const input: ClientInput = { clientCode: textField(body, 'clientCode'), displayName: textField(body, 'displayName') };
    try {
      const clientId = await store.addClient(input);
      const created = await store.getClient(clientId);
      if (!created) throw new Error(`Client '${clientId}' was not found after it was created.`);
      return reply.code(201).send(created);
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.get('/api/clients/:clientId', async (request, reply) => {
    const { clientId } = request.params as { clientId: string };
    const id = parseId(clientId);
    const record: Client | undefined = id === undefined ? undefined : await store.getClient(id);
    if (!record) return notFound(reply, CLIENT_NOT_FOUND, clientNotFound(clientId));
    return record;
  });

  app.put('/api/clients/:clientId', async (request, reply) => {
    const { clientId } = request.params as { clientId: string };
    const id = parseId(clientId);
    if (id === undefined) return notFound(reply, CLIENT_NOT_FOUND, clientNotFound(clientId));
    const body = jsonBody(request);
    const input: ClientInput = { clientCode: textField(body, 'clientCode'), displayName: textField(body, 'displayName') };
    try {
      await store.updateClient(id, input);
      const updated = await store.getClient(id);
      if (!updated) return notFound(reply, CLIENT_NOT_FOUND, clientNotFound(clientId));
      return updated;
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.delete('/api/clients/:clientId', async (request, reply) => {
    const { clientId } = request.params as { clientId: string };
    const id = parseId(clientId);
    if (id === undefined) return notFound(reply, CLIENT_NOT_FOUND, clientNotFound(clientId));
    try {
      await store.deleteClient(id);
      return { ok: true };
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.get('/api/servers', async () => store.listServers());

  app.post('/api/servers', async (request, reply) => {
    const body = jsonBody(request);
    const input: ServerInput = { clientCode: textField(body, 'clientCode'), serverName: textField(body, 'serverName') };
    try {
      const clientId = await store.addServer(input);
      const created = await store.getServer(clientId);
      if (!created) throw new Error(`Server of client '${clientId}' was not found after it was created.`);
      return reply.code(201).send(created);
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.get('/api/servers/:clientId', async (request, reply) => {
    const { clientId } = request.params as { clientId: string };
    const id = parseId(clientId);
    const record: ServerRecord | undefined = id === undefined ? undefined : await store.getServer(id);
    if (!record) return notFound(reply, SERVER_NOT_FOUND, serverNotFound(clientId));
    return record;
  });

  // A server is identified by its client, so its location is the client id.
  app.put('/api/servers/:clientId', async (request, reply) => {
    const { clientId } = request.params as { clientId: string };
    const id = parseId(clientId);
    if (id === undefined) return notFound(reply, SERVER_NOT_FOUND, serverNotFound(clientId));
    const body = jsonBody(request);
    const input: ServerChange = { serverName: textField(body, 'serverName') };
    try {
      await store.updateServer(id, input);
      const updated = await store.getServer(id);
      if (!updated) return notFound(reply, SERVER_NOT_FOUND, serverNotFound(clientId));
      return updated;
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.delete('/api/servers/:clientId', async (request, reply) => {
    const { clientId } = request.params as { clientId: string };
    const id = parseId(clientId);
    if (id === undefined) return notFound(reply, SERVER_NOT_FOUND, serverNotFound(clientId));
    try {
      await store.deleteServer(id);
      return { ok: true };
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.get('/api/client-databases', async () => store.listClientDatabases());

  app.post('/api/client-databases', async (request, reply) => {
    const body = jsonBody(request);
    const input: ClientDatabaseInput = {
      clientCode: textField(body, 'clientCode'),
      databaseName: textField(body, 'databaseName'),
      databaseRole: textField(body, 'databaseRole'),
      environmentCode: textField(body, 'environmentCode'),
    };
    try {
      const databaseId = await store.addClientDatabase(input);
      const created = await store.getClientDatabase(databaseId);
      if (!created) throw new Error(`Database '${databaseId}' was not found after it was created.`);
      return reply.code(201).send(created);
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.get('/api/client-databases/:databaseId', async (request, reply) => {
    const { databaseId } = request.params as { databaseId: string };
    const id = parseId(databaseId);
    const record: ClientDatabaseRecord | undefined = id === undefined ? undefined : await store.getClientDatabase(id);
    if (!record) return notFound(reply, DATABASE_NOT_FOUND, databaseNotFound(databaseId));
    return record;
  });

  app.put('/api/client-databases/:databaseId', async (request, reply) => {
    const { databaseId } = request.params as { databaseId: string };
    const id = parseId(databaseId);
    if (id === undefined) return notFound(reply, DATABASE_NOT_FOUND, databaseNotFound(databaseId));
    const body = jsonBody(request);
    const input: ClientDatabaseChange = {
      databaseName: textField(body, 'databaseName'),
      databaseRole: textField(body, 'databaseRole'),
      environmentCode: textField(body, 'environmentCode'),
    };
    try {
      await store.updateClientDatabase(id, input);
      const updated = await store.getClientDatabase(id);
      if (!updated) return notFound(reply, DATABASE_NOT_FOUND, databaseNotFound(databaseId));
      return updated;
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.delete('/api/client-databases/:databaseId', async (request, reply) => {
    const { databaseId } = request.params as { databaseId: string };
    const id = parseId(databaseId);
    if (id === undefined) return notFound(reply, DATABASE_NOT_FOUND, databaseNotFound(databaseId));
    try {
      await store.deleteClientDatabase(id);
      return { ok: true };
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.get('/api/connections', async () => store.listConnections());

  app.post('/api/connections', async (request, reply) => {
    const parsed = connectionInputFromBody(jsonBody(request));
    if ('error' in parsed) return replyWithFieldError(reply, parsed.error);
    const { input } = parsed;
    const credentialCiphertext = encryptConnectionPassword(jsonBody(request), input.authenticationMethod, credentialCipher);
    if ('error' in credentialCiphertext) return replyWithFieldError(reply, credentialCiphertext.error);
    try {
      const connectionId = await store.addConnection(input, credentialCiphertext.value);
      // Saved right after an unsaved test of the same values in this session: that test is its latest result.
      const pending = request.sessionTokenHash && pendingTestResults?.take(request.sessionTokenHash, connectionFingerprint(input));
      if (pending) await store.recordConnectionTest(connectionId, pending.outcome, pending.testedTs);
      const created = await store.getConnection(connectionId);
      if (!created) throw new Error(`Connection '${connectionId}' was not found after it was created.`);
      return reply.code(201).send(created);
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.get('/api/connections/:connectionId', async (request, reply) => {
    const { connectionId } = request.params as { connectionId: string };
    const id = parseId(connectionId);
    const record: ConnectionRecord | undefined = id === undefined ? undefined : await store.getConnection(id);
    if (!record) return notFound(reply, CONNECTION_NOT_FOUND, connectionNotFound(connectionId));
    return record;
  });

  app.put('/api/connections/:connectionId', async (request, reply) => {
    const { connectionId } = request.params as { connectionId: string };
    const id = parseId(connectionId);
    if (id === undefined) return notFound(reply, CONNECTION_NOT_FOUND, connectionNotFound(connectionId));
    const parsed = connectionValuesFromBody(jsonBody(request));
    if ('error' in parsed) return replyWithFieldError(reply, parsed.error);
    const credentialCiphertext = encryptConnectionPassword(jsonBody(request), parsed.values.authenticationMethod, credentialCipher);
    if ('error' in credentialCiphertext) return replyWithFieldError(reply, credentialCiphertext.error);
    try {
      await store.updateConnection(id, parsed.values, credentialCiphertext.value);
      const updated = await store.getConnection(id);
      if (!updated) return notFound(reply, CONNECTION_NOT_FOUND, connectionNotFound(connectionId));
      return updated;
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.delete('/api/connections/:connectionId', async (request, reply) => {
    const { connectionId } = request.params as { connectionId: string };
    const id = parseId(connectionId);
    if (id === undefined) return notFound(reply, CONNECTION_NOT_FOUND, connectionNotFound(connectionId));
    try {
      await store.deleteConnection(id);
      return { ok: true };
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  app.get('/api/environments', async () => store.listEnvironments());

  app.get('/api/environments/:code', async (request, reply) => {
    const { code } = request.params as { code: string };
    const record: EnvironmentRecord | undefined = await store.getEnvironment(code);
    if (!record) return notFound(reply, ENVIRONMENT_NOT_FOUND, environmentNotFound(code));
    return record;
  });

  app.put('/api/environments/:code', async (request, reply) => {
    const { code } = request.params as { code: string };
    const body = jsonBody(request);
    const input: EnvironmentChange = {
      environmentName: textField(body, 'environmentName'),
      sortOrder: integerField(body, 'sortOrder'),
    };
    try {
      await store.updateEnvironment(code, input);
      const updated = await store.getEnvironment(code);
      if (!updated) return notFound(reply, ENVIRONMENT_NOT_FOUND, environmentNotFound(code));
      return updated;
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });

  // The three environments are fixed: only their name and sort order can change, through PUT.
  const environmentWriteNotAllowed = async (_request: FastifyRequest, reply: FastifyReply) =>
    reply.code(405).send({ error: 'Environments are fixed: they cannot be created or deleted.' });
  for (const url of ['/api/environments', '/api/environments/:code']) {
    app.post(url, environmentWriteNotAllowed);
    app.delete(url, environmentWriteNotAllowed);
  }
}

function encryptConnectionPassword(
  body: JsonObject,
  authenticationMethod: string | null,
  cipher: CredentialCipher | undefined,
): { value: Buffer | null } | { error: FieldError } {
  const password = textField(body, 'password');
  if (password === null || password === '') return { value: null };
  if (authenticationMethod !== 'Secret') {
    return {
      error: {
        code: '51082',
        error: `Connection uses ${authenticationMethod ?? 'unknown'} authentication, which does not accept a saved password.`,
      },
    };
  }
  if (!cipher) throw new Error('Connection credential encryption is not configured.');
  return { value: cipher.encrypt(password) };
}
