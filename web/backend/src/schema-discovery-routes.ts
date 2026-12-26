// Schema discovery and synchronization endpoints for a saved connection. They are behind the session guard
// of auth.ts and accept the operation credential per request only.

import type { FastifyInstance, FastifyReply } from 'fastify';
import { mapSqlError } from './api-errors.js';
import type { ConfigurationStore, ConnectionRecord } from './configuration.js';
import {
  connectionTarget,
  type FieldError,
  type JsonObject,
} from './connection-fields.js';
import { connectionOperationCredential } from './connection-operation-credential.js';
import type { CredentialCipher } from './credential-encryption.js';
import type { TestCredential } from './connection-test/types.js';
import { connectionFingerprint } from './pending-test-results.js';
import type { SchemaMetadataStore, SyncSelectedTable } from './schema-metadata.js';
import type { SchemaDiscoverer, SchemaDiscoveryOutcome } from './schema-discovery/types.js';
import {
  CONNECTION_NOT_FOUND,
  connectionNotFound,
  jsonBody,
  notFound,
  parseId,
  replyWithFieldError,
  replyWithMappedError,
} from './configuration-routes.js';

export const UNSUPPORTED_DISCOVERY = '51099';
export const STALE_CONNECTION = '51091';
export const STALE_DATABASE = '51097';
export const TABLE_NOT_FOUND = '51098';
export const SOURCE_NAME_TAKEN = '51043';

interface SelectedTableRequest {
  schemaName: string;
  tableName: string;
  landingScope: string;
  synchronizedColumnNames: string[];
}

function fieldError(code: string, error: string): FieldError {
  return { code, error };
}

function isManagedIdentity(record: ConnectionRecord): boolean {
  return record.authenticationMethod === 'ManagedIdentity';
}

function unsupportedDiscovery(record: ConnectionRecord): FieldError {
  return fieldError(
    UNSUPPORTED_DISCOVERY,
    `Managed identity connections cannot browse their schema yet (connection '${record.connectionName}').`,
  );
}

function parseSourceId(body: JsonObject): { value: number | null } | { error: FieldError } {
  const raw = body.sourceId;
  if (raw === undefined || raw === null || raw === '') return { value: null };
  if (typeof raw === 'number' && Number.isInteger(raw) && raw > 0) return { value: raw };
  if (typeof raw === 'string' && /^[1-9][0-9]*$/.test(raw.trim())) return { value: Number(raw.trim()) };
  return { error: fieldError('51092', 'The selected source is not valid. Choose an existing source or name a new source.') };
}

function parseNewSourceName(body: JsonObject): { value: string | null } | { error: FieldError } {
  const raw = body.newSourceName;
  if (raw === undefined || raw === null || raw === '') return { value: null };
  if (typeof raw !== 'string') {
    return { error: fieldError('51092', 'The new source name must be text.') };
  }
  const trimmed = raw.trim();
  if (trimmed === '') return { value: null };
  if (trimmed.length > 100) {
    return { error: fieldError('51092', `Source name '${trimmed}' has ${trimmed.length} characters; the maximum is 100.`) };
  }
  return { value: trimmed };
}

function validName(value: unknown): value is string {
  return typeof value === 'string' && value.trim() !== '' && value.length <= 128;
}

export function parseSelectedTables(body: JsonObject): { tables: SelectedTableRequest[] } | { error: FieldError } {
  const raw = body.tables;
  if (!Array.isArray(raw) || raw.length === 0) {
    return { error: fieldError('51090', 'Choose at least one table to save.') };
  }
  const tables: SelectedTableRequest[] = [];
  const seen = new Set<string>();
  for (const item of raw) {
    if (item === null || typeof item !== 'object' || Array.isArray(item)) {
      return { error: fieldError('51093', 'A selected table is not valid.') };
    }
    const record = item as JsonObject;
    const schemaName = record.schemaName;
    const tableName = record.tableName;
    const landingScope = record.landingScope;
    const rawSynchronizedColumnNames = record.synchronizedColumnNames;
    if (!validName(schemaName) || !validName(tableName)) {
      return { error: fieldError('51093', 'A selected table has an invalid schema or table name.') };
    }
    if (landingScope !== 'COMMON' && landingScope !== 'ENVIRONMENT') {
      return {
        error: fieldError(
          '51093',
          `Landing scope '${String(landingScope ?? '')}' of table ${schemaName}.${tableName} is not valid. Use COMMON or ENVIRONMENT.`,
        ),
      };
    }
    if (!Array.isArray(rawSynchronizedColumnNames)) {
      return {
        error: fieldError('51093', `Synchronization choices for table ${schemaName}.${tableName} are not valid.`),
      };
    }
    const synchronizedColumnNames: string[] = [];
    for (const name of rawSynchronizedColumnNames) {
      if (!validName(name)) {
        return {
          error: fieldError('51093', `Synchronization choices for table ${schemaName}.${tableName} are not valid.`),
        };
      }
      synchronizedColumnNames.push(name);
    }
    if (new Set(synchronizedColumnNames).size !== synchronizedColumnNames.length) {
      return {
        error: fieldError('51093', `A column of table ${schemaName}.${tableName} is selected more than once.`),
      };
    }
    const key = `${schemaName.toLowerCase()}\u0000${tableName.toLowerCase()}`;
    if (seen.has(key)) {
      return { error: fieldError('51093', `Table ${schemaName}.${tableName} is selected more than once.`) };
    }
    seen.add(key);
    // Keep only identities and user choices: the backend resolves every definition from fresh discovery.
    tables.push({ schemaName, tableName, landingScope, synchronizedColumnNames });
  }
  return { tables };
}

function discoveryReply(reply: FastifyReply, record: ConnectionRecord, outcome: SchemaDiscoveryOutcome): FastifyReply | object {
  if (outcome.succeeded) {
    return {
      connectionFingerprint: connectionFingerprint(record),
      databaseName: outcome.result.databaseName,
      tables: outcome.result.tables,
    };
  }
  if (outcome.category === 'UnsupportedAuthentication') {
    return reply.code(400).send({ error: outcome.message, code: UNSUPPORTED_DISCOVERY });
  }
  return reply.code(502).send({ error: outcome.message, category: outcome.category });
}

async function connectionOf(
  store: ConfigurationStore,
  rawId: string,
  reply: FastifyReply,
): Promise<{ id: number; record: ConnectionRecord } | FastifyReply> {
  const id = parseId(rawId);
  const record = id === undefined ? undefined : await store.getConnection(id);
  if (id === undefined || !record) return notFound(reply, CONNECTION_NOT_FOUND, connectionNotFound(rawId));
  return { id, record };
}

function logOperation(request: { log: { info: (object: unknown, message?: string) => unknown } }, operation: string, connectionId: number, result: string, started: number): void {
  request.log.info({ operation, connection: connectionId, result, durationMs: Date.now() - started }, operation);
}

export interface SchemaDiscoveryRouteOptions {
  store: ConfigurationStore;
  metadataStore: SchemaMetadataStore;
  discoverer: SchemaDiscoverer;
  credentialCipher: CredentialCipher;
}

export function registerSchemaDiscoveryRoutes(
  app: FastifyInstance,
  { store, metadataStore, discoverer, credentialCipher }: SchemaDiscoveryRouteOptions,
): void {
  app.get('/api/connections/:connectionId/sources', async (request, reply) => {
    const { connectionId } = request.params as { connectionId: string };
    const connection = await connectionOf(store, connectionId, reply);
    if ('code' in connection) return connection;
    return metadataStore.listCompatibleSources(connection.id);
  });

  app.post('/api/connections/:connectionId/schema', async (request, reply) => {
    const started = Date.now();
    const { connectionId } = request.params as { connectionId: string };
    const connection = await connectionOf(store, connectionId, reply);
    if ('code' in connection) return connection;
    const { id, record } = connection;
    if (isManagedIdentity(record)) return replyWithFieldError(reply, unsupportedDiscovery(record));

    const body = jsonBody(request);
    const parsedCredential = await connectionOperationCredential(
      credentialCipher,
      store,
      record,
      body,
      'schema discovery',
    );
    if ('error' in parsedCredential) return replyWithFieldError(reply, parsedCredential.error);

    const outcome = await discoverer(connectionTarget(record), parsedCredential.credential);
    logOperation(request, 'schema discovery', id, outcome.succeeded ? 'Succeeded' : outcome.category, started);
    if (outcome.succeeded && parsedCredential.credentialCiphertext !== null) {
      try {
        await store.saveConnectionCredentialCiphertext(id, parsedCredential.credentialCiphertext);
      } catch (error) {
        return replyWithMappedError(reply, error);
      }
    }
    return discoveryReply(reply, record, outcome);
  });

  app.post('/api/connections/:connectionId/schema/sync', async (request, reply) => {
    const started = Date.now();
    const { connectionId } = request.params as { connectionId: string };
    const connection = await connectionOf(store, connectionId, reply);
    if ('code' in connection) return connection;
    const { id, record } = connection;
    if (isManagedIdentity(record)) return replyWithFieldError(reply, unsupportedDiscovery(record));

    const body = jsonBody(request);
    const parsedCredential = await connectionOperationCredential(
      credentialCipher,
      store,
      record,
      body,
      'schema discovery',
    );
    if ('error' in parsedCredential) return replyWithFieldError(reply, parsedCredential.error);

    const expectedFingerprint = body.connectionFingerprint;
    if (typeof expectedFingerprint !== 'string' || expectedFingerprint === '') {
      return replyWithFieldError(reply, fieldError(STALE_CONNECTION, 'The connection changed after the tables were browsed. Browse again.'));
    }
    if (expectedFingerprint !== connectionFingerprint(record)) {
      return replyWithFieldError(
        reply,
        fieldError(STALE_CONNECTION, `Connection '${record.connectionName}' changed after the tables were browsed. Browse again.`),
      );
    }

    const expectedDatabase = body.databaseName;
    if (typeof expectedDatabase !== 'string' || expectedDatabase.trim() === '') {
      return replyWithFieldError(reply, fieldError(STALE_DATABASE, 'The browsed database name is missing. Browse tables again.'));
    }

    const parsedSourceId = parseSourceId(body);
    if ('error' in parsedSourceId) return replyWithFieldError(reply, parsedSourceId.error);
    const parsedNewSource = parseNewSourceName(body);
    if ('error' in parsedNewSource) return replyWithFieldError(reply, parsedNewSource.error);
    if ((parsedSourceId.value === null) === (parsedNewSource.value === null)) {
      return replyWithFieldError(reply, fieldError('51092', 'Choose an existing source or name a new source, not both.'));
    }

    const parsedTables = parseSelectedTables(body);
    if ('error' in parsedTables) return replyWithFieldError(reply, parsedTables.error);

    if (parsedSourceId.value !== null) {
      const sources = await metadataStore.listCompatibleSources(id);
      if (!sources.some(
        (source) =>
          source.sourceId === parsedSourceId.value &&
          source.connectionId === id &&
          source.sourceType === record.databaseEngine,
      )) {
        return replyWithFieldError(
          reply,
          fieldError('51092', `Source '${parsedSourceId.value}' does not belong to connection '${record.connectionName}' with source type '${record.databaseEngine}'.`),
        );
      }
    } else if (parsedNewSource.value !== null) {
      const exists = await metadataStore.sourceNameExists(id, parsedNewSource.value);
      if (exists) {
        return replyWithFieldError(
          reply,
          fieldError(SOURCE_NAME_TAKEN, `Client '${record.clientCode}' already has a source named '${parsedNewSource.value}'.`),
        );
      }
    }

    const credential: TestCredential | undefined = parsedCredential.credential;
    const outcome = await discoverer(connectionTarget(record), credential);
    logOperation(request, 'schema synchronization discovery', id, outcome.succeeded ? 'Succeeded' : outcome.category, started);
    if (!outcome.succeeded) {
      if (outcome.category === 'UnsupportedAuthentication') {
        return replyWithFieldError(reply, fieldError(UNSUPPORTED_DISCOVERY, outcome.message));
      }
      return reply.code(502).send({ error: outcome.message, category: outcome.category });
    }
    if (outcome.result.databaseName !== expectedDatabase) {
      return replyWithFieldError(
        reply,
        fieldError(
          STALE_DATABASE,
          `The effective database changed from '${expectedDatabase}' to '${outcome.result.databaseName}'. Browse tables again before synchronizing.`,
        ),
      );
    }

    const freshByKey = new Map(
      outcome.result.tables.map((table) => [JSON.stringify([table.schemaName, table.tableName]), table]),
    );
    const selectedTables: SyncSelectedTable[] = [];
    for (const selected of parsedTables.tables) {
      const fresh = freshByKey.get(JSON.stringify([selected.schemaName, selected.tableName]));
      if (!fresh) {
        return replyWithFieldError(
          reply,
          fieldError(
            TABLE_NOT_FOUND,
            `Table ${selected.schemaName}.${selected.tableName} is no longer visible on connection '${record.connectionName}'. Browse tables again before synchronizing.`,
          ),
        );
      }
      const freshColumnNames = new Set(fresh.columns.map((column) => column.columnName));
      const unknownColumn = selected.synchronizedColumnNames.find((columnName) => !freshColumnNames.has(columnName));
      if (unknownColumn !== undefined) {
        return replyWithFieldError(
          reply,
          fieldError(
            '51093',
            `Column ${unknownColumn} is no longer visible in table ${selected.schemaName}.${selected.tableName}. Browse tables again before synchronizing.`,
          ),
        );
      }
      const synchronizedColumnNames = new Set(selected.synchronizedColumnNames);
      selectedTables.push({
        schemaName: fresh.schemaName,
        tableName: fresh.tableName,
        landingScope: selected.landingScope,
        columns: fresh.columns.map((column) => ({
          ...column,
          isSynchronized: column.isPrimaryKey || synchronizedColumnNames.has(column.columnName),
        })),
      });
    }

    try {
      const result = await metadataStore.syncSourceTables({
        connection: record,
        credentialCiphertext: parsedCredential.credentialCiphertext,
        existingSourceId: parsedSourceId.value,
        newSourceName: parsedNewSource.value,
        tables: selectedTables,
      });
      logOperation(request, 'schema synchronization', id, 'Succeeded', started);
      return result;
    } catch (error) {
      const mapped = mapSqlError(error);
      logOperation(request, 'schema synchronization', id, mapped ? `Rejected ${mapped.code}` : 'Failed', started);
      if (mapped) return replyWithMappedError(reply, error);
      throw error;
    }
  });
}
