import assert from 'node:assert/strict';
import { Writable } from 'node:stream';
import { test } from 'node:test';
import { AUTHENTICATION_REQUIRED_MESSAGE } from './auth.js';
import { createCredentialCipher } from './credential-encryption.js';
import type { ConnectionRecord } from './configuration.js';
import { connectionFingerprint } from './pending-test-results.js';
import { createSchemaDiscoverer } from './schema-discovery/discoverer.js';
import type { SchemaDiscoverer, SchemaDiscoveryAdapter, SchemaDiscoveryOutcome } from './schema-discovery/types.js';
import type {
  ConnectionSourceRecord,
  SchemaMetadataStore,
  SyncSourceTablesInput,
  SyncSourceTablesResult,
} from './schema-metadata.js';
import { appWith, bodyOf, get, seededStore, send, sqlError } from './testing/fake-configuration-store.js';

const compatibleSource: ConnectionSourceRecord = {
  sourceId: 20,
  sourceName: 'CRM',
  sourceType: 'SQL Server',
  connectionId: 3,
  tables: [{
    schemaName: 'sales',
    tableName: 'Orders',
    landingScope: 'COMMON',
    columns: [{ columnName: 'OrderId', isSynchronized: true }],
  }],
};

const discovered: SchemaDiscoveryOutcome = {
  succeeded: true,
  result: {
    databaseName: 'AcmeWarehouse',
    tables: [
      {
        schemaName: 'sales',
        tableName: 'Orders',
        columns: [
          {
            columnName: 'OrderId',
            dataType: 'bigint',
            isNullable: false,
            ordinalPosition: 1,
            isPrimaryKey: true,
          },
          {
            columnName: 'Description',
            dataType: 'varchar(100)',
            isNullable: true,
            ordinalPosition: 2,
            isPrimaryKey: false,
          },
          {
            columnName: 'Amount',
            dataType: 'decimal(12,2)',
            isNullable: true,
            ordinalPosition: 3,
            isPrimaryKey: false,
          },
        ],
      },
    ],
  },
};

function fakeMetadataStore(options: {
  sources?: ConnectionSourceRecord[];
  sourceNameExists?: boolean;
  syncResult?: SyncSourceTablesResult;
  syncError?: Error;
} = {}) {
  const calls: { list: number; sourceName: number; sync: number; syncInputs: SyncSourceTablesInput[] } = {
    list: 0,
    sourceName: 0,
    sync: 0,
    syncInputs: [],
  };
  const store: SchemaMetadataStore = {
    async listCompatibleSources() {
      calls.list += 1;
      return options.sources ?? [compatibleSource];
    },
    async sourceNameExists() {
      calls.sourceName += 1;
      return options.sourceNameExists ?? false;
    },
    async syncSourceTables(input) {
      calls.sync += 1;
      calls.syncInputs.push(input);
      if (options.syncError) throw options.syncError;
      return options.syncResult ?? { sourceId: 20, tablesAdded: 0, tablesUpdated: 0, columnsAdded: 0, columnsUpdated: 0 };
    },
  };
  return { store, calls };
}

function fakeDiscoverer(answer: SchemaDiscoveryOutcome = discovered) {
  const calls: Array<{ target: unknown; credential: unknown }> = [];
  const discoverer: SchemaDiscoverer = async (target, credential) => {
    calls.push({ target, credential });
    return answer;
  };
  return { discoverer, calls };
}

function validSyncBody(connection: ConnectionRecord, values: Record<string, unknown> = {}) {
  return {
    password: 'transient-pass',
    connectionFingerprint: connectionFingerprint(connection),
    databaseName: 'AcmeWarehouse',
    newSourceName: 'CRM new',
    tables: [{
      schemaName: 'sales',
      tableName: 'Orders',
      landingScope: 'COMMON',
      synchronizedColumnNames: [],
    }],
    ...values,
  };
}

test('source listing, discovery and synchronization all require a session', async () => {
  const configuration = seededStore();
  const metadata = fakeMetadataStore();
  const { discoverer, calls } = fakeDiscoverer();
  const app = appWith(configuration, { schemaMetadataStore: metadata.store, schemaDiscoverer: discoverer });

  const responses = await Promise.all([
    app.inject({ method: 'GET', url: '/api/connections/3/sources' }),
    app.inject({ method: 'POST', url: '/api/connections/3/schema', payload: { password: 'secret' } }),
    app.inject({ method: 'POST', url: '/api/connections/3/schema/sync', payload: { password: 'secret' } }),
  ]);

  for (const response of responses) {
    assert.equal(response.statusCode, 401);
    assert.deepEqual(response.json(), { error: AUTHENTICATION_REQUIRED_MESSAGE });
  }
  assert.equal(metadata.calls.list, 0);
  assert.equal(metadata.calls.sourceName, 0);
  assert.equal(metadata.calls.sync, 0);
  assert.equal(calls.length, 0);
});

test('schema endpoints return 404 for missing connections without querying metadata or the source database', async () => {
  const configuration = seededStore();
  const metadata = fakeMetadataStore();
  const { discoverer, calls } = fakeDiscoverer();
  const app = appWith(configuration, { schemaMetadataStore: metadata.store, schemaDiscoverer: discoverer });

  const responses = await Promise.all([
    get(app, '/api/connections/999/sources'),
    send(app, 'POST', '/api/connections/abc/schema', { password: 'secret' }),
    send(app, 'POST', '/api/connections/999/schema/sync', { password: 'secret' }),
  ]);

  for (const response of responses) {
    assert.equal(response.statusCode, 404);
    assert.equal(bodyOf(response).code, '51904');
  }
  assert.equal(metadata.calls.list, 0);
  assert.equal(metadata.calls.sourceName, 0);
  assert.equal(metadata.calls.sync, 0);
  assert.equal(calls.length, 0);
});

test('source listing returns compatible Sources and their registered table scopes', async () => {
  const metadata = fakeMetadataStore();
  const { discoverer, calls } = fakeDiscoverer();
  const app = appWith(seededStore(), { schemaMetadataStore: metadata.store, schemaDiscoverer: discoverer });

  const response = await get(app, '/api/connections/3/sources');

  assert.equal(response.statusCode, 200);
  assert.deepEqual(response.json(), [compatibleSource]);
  assert.equal(metadata.calls.list, 1);
  assert.equal(calls.length, 0);
});

test('discovery passes transient credentials to the discoverer and returns only discovery metadata', async () => {
  const configuration = seededStore();
  const { discoverer, calls } = fakeDiscoverer();
  const metadata = fakeMetadataStore();
  const app = appWith(configuration, { schemaMetadataStore: metadata.store, schemaDiscoverer: discoverer });

  const response = await send(app, 'POST', '/api/connections/3/schema', { password: 'transient-pass' });

  assert.equal(response.statusCode, 200);
  const body = bodyOf(response);
  assert.equal(body.databaseName, 'AcmeWarehouse');
  assert.deepEqual(body.tables, discovered.succeeded ? discovered.result.tables : []);
  assert.equal(typeof body.connectionFingerprint, 'string');
  assert.equal(response.body.includes('transient-pass'), false);
  assert.deepEqual(calls[0]?.credential, { kind: 'password', password: 'transient-pass' });
  assert.equal(configuration.connections.get(3)?.hasCredential, true);
  assert.equal(configuration.credentialCiphertexts.has(3), true);
  assert.equal(metadata.calls.sync, 0);
});

test('missing or invalid saved credentials fail before schema discovery', async () => {
  const missingConfiguration = seededStore();
  const missingDiscoverer = fakeDiscoverer();
  const missingApp = appWith(missingConfiguration, {
    schemaMetadataStore: fakeMetadataStore().store,
    schemaDiscoverer: missingDiscoverer.discoverer,
  });
  const missing = await send(missingApp, 'POST', '/api/connections/3/schema', {});
  assert.equal(missing.statusCode, 400);
  assert.equal(bodyOf(missing).code, '51081');
  assert.equal(missingDiscoverer.calls.length, 0);

  const invalidConfiguration = seededStore();
  await invalidConfiguration.saveConnectionCredentialCiphertext(3, Buffer.from([0]));
  const invalidDiscoverer = fakeDiscoverer();
  const invalidApp = appWith(invalidConfiguration, {
    schemaMetadataStore: fakeMetadataStore().store,
    schemaDiscoverer: invalidDiscoverer.discoverer,
  });
  const invalid = await send(invalidApp, 'POST', '/api/connections/3/schema', {});
  assert.equal(invalid.statusCode, 400);
  assert.equal(bodyOf(invalid).code, '51084');
  assert.equal(invalidDiscoverer.calls.length, 0);
});

test('a failed discovery does not retain its supplied password', async () => {
  const configuration = seededStore();
  const { discoverer } = fakeDiscoverer({
    succeeded: false,
    category: 'LoginFailed',
    message: 'The database rejected the login.',
  });
  const app = appWith(configuration, { schemaMetadataStore: fakeMetadataStore().store, schemaDiscoverer: discoverer });
  const response = await send(app, 'POST', '/api/connections/3/schema', { password: 'failed-discovery-password' });
  assert.equal(response.statusCode, 502);
  assert.equal(response.body.includes('failed-discovery-password'), false);
  assert.equal(configuration.connections.get(3)?.hasCredential, false);
  assert.equal(configuration.credentialCiphertexts.has(3), false);
});

test('discovery and synchronization decrypt the saved credential per request and redact failures', async () => {
  const configuration = seededStore();
  const record = configuration.connections.get(3);
  assert.ok(record);
  const cipher = createCredentialCipher(Buffer.alloc(32));
  await configuration.saveConnectionCredentialCiphertext(3, cipher.encrypt('schema-saved-password'));
  const connection = configuration.connections.get(3);
  assert.ok(connection);
  const adapter: SchemaDiscoveryAdapter = {
    async discover(_target, credential) {
      assert.equal(credential?.kind, 'password');
      throw new Error(`driver echoed ${credential?.kind === 'password' ? credential.password : ''}`);
    },
  };
  const discoverer = createSchemaDiscoverer({ adapters: { 'SQL Server': adapter } });
  const logLines: string[] = [];
  const stream = new Writable({
    write(chunk, _encoding, callback) {
      logLines.push(String(chunk));
      callback();
    },
  });
  const metadata = fakeMetadataStore();
  const app = appWith(configuration, {
    schemaMetadataStore: metadata.store,
    schemaDiscoverer: discoverer,
    logger: { level: 'info', stream },
  });

  const browse = await send(app, 'POST', '/api/connections/3/schema', {});
  const synchronize = await send(app, 'POST', '/api/connections/3/schema/sync', validSyncBody(connection, { password: '' }));

  assert.equal(browse.statusCode, 502);
  assert.equal(synchronize.statusCode, 502);
  for (const response of [browse, synchronize]) {
    assert.equal(response.body.includes('schema-saved-password'), false);
  }
  assert.equal(logLines.join('\n').includes('schema-saved-password'), false);
  assert.equal(metadata.calls.sync, 0);
  await app.close();
});

test('malformed, empty, duplicate and invalid-scope selections are rejected before metadata access or discovery', async () => {
  const connection = seededStore().connections.get(3);
  assert.ok(connection);
  const invalidSelections: Array<{ name: string; tables: unknown }> = [
    { name: 'malformed collection', tables: 'sales.Orders' },
    { name: 'empty collection', tables: [] },
    {
      name: 'duplicate identities',
      tables: [
        { schemaName: 'sales', tableName: 'Orders', landingScope: 'COMMON', synchronizedColumnNames: [] },
        { schemaName: 'SALES', tableName: 'orders', landingScope: 'ENVIRONMENT', synchronizedColumnNames: [] },
      ],
    },
    { name: 'invalid landing scope', tables: [{ schemaName: 'sales', tableName: 'Orders', landingScope: 'UNKNOWN', synchronizedColumnNames: [] }] },
    { name: 'malformed table identity', tables: [{ schemaName: '', tableName: 'Orders', landingScope: 'COMMON', synchronizedColumnNames: [] }] },
    { name: 'malformed synchronized columns', tables: [{ schemaName: 'sales', tableName: 'Orders', landingScope: 'COMMON', synchronizedColumnNames: 'Id' }] },
    { name: 'duplicate synchronized columns', tables: [{ schemaName: 'sales', tableName: 'Orders', landingScope: 'COMMON', synchronizedColumnNames: ['Id', 'Id'] }] },
  ];

  for (const selection of invalidSelections) {
    const metadata = fakeMetadataStore();
    const { discoverer, calls } = fakeDiscoverer();
    const app = appWith(seededStore(), { schemaMetadataStore: metadata.store, schemaDiscoverer: discoverer });
    const response = await send(
      app,
      'POST',
      '/api/connections/3/schema/sync',
      validSyncBody(connection, { tables: selection.tables }),
    );

    assert.equal(response.statusCode, 400, selection.name);
    assert.ok(bodyOf(response).code, selection.name);
    assert.equal(metadata.calls.list, 0, selection.name);
    assert.equal(metadata.calls.sourceName, 0, selection.name);
    assert.equal(metadata.calls.sync, 0, selection.name);
    assert.equal(calls.length, 0, selection.name);
  }
});

test('incompatible Sources and client-wide name collisions fail before discovery or writes', async () => {
  const connection = seededStore().connections.get(3);
  assert.ok(connection);

  const incompatibleMetadata = fakeMetadataStore({
    sources: [{ ...compatibleSource, connectionId: 9, sourceType: 'PostgreSQL' }],
  });
  const incompatibleDiscoverer = fakeDiscoverer();
  const incompatibleApp = appWith(seededStore(), {
    schemaMetadataStore: incompatibleMetadata.store,
    schemaDiscoverer: incompatibleDiscoverer.discoverer,
  });
  const incompatible = await send(
    incompatibleApp,
    'POST',
    '/api/connections/3/schema/sync',
    validSyncBody(connection, { sourceId: 20, newSourceName: null }),
  );
  assert.equal(incompatible.statusCode, 400);
  assert.match(String(bodyOf(incompatible).error), /does not belong to connection/);
  assert.equal(incompatibleDiscoverer.calls.length, 0);
  assert.equal(incompatibleMetadata.calls.sync, 0);

  const collisionMetadata = fakeMetadataStore({ sourceNameExists: true });
  const collisionDiscoverer = fakeDiscoverer();
  const collisionApp = appWith(seededStore(), {
    schemaMetadataStore: collisionMetadata.store,
    schemaDiscoverer: collisionDiscoverer.discoverer,
  });
  const collision = await send(
    collisionApp,
    'POST',
    '/api/connections/3/schema/sync',
    validSyncBody(connection, { newSourceName: 'already used' }),
  );
  assert.equal(collision.statusCode, 400);
  assert.equal(bodyOf(collision).code, '51043');
  assert.match(String(bodyOf(collision).error), /already has a source named/);
  assert.equal(collisionDiscoverer.calls.length, 0);
  assert.equal(collisionMetadata.calls.sync, 0);
});

test('ManagedIdentity discovery and synchronization are rejected without external access', async () => {
  const configuration = seededStore();
  const record = configuration.connections.get(3);
  assert.ok(record);
  configuration.connections.set(3, { ...record, authenticationMethod: 'ManagedIdentity', loginName: null });
  const metadata = fakeMetadataStore();
  const { discoverer, calls } = fakeDiscoverer();
  const app = appWith(configuration, { schemaMetadataStore: metadata.store, schemaDiscoverer: discoverer });

  const discovery = await send(app, 'POST', '/api/connections/3/schema', {});
  const synchronization = await send(app, 'POST', '/api/connections/3/schema/sync', {});

  for (const response of [discovery, synchronization]) {
    assert.equal(response.statusCode, 400);
    assert.equal(bodyOf(response).code, '51099');
    assert.match(String(bodyOf(response).error), /Managed identity connections cannot browse their schema yet/);
  }
  assert.equal(metadata.calls.list, 0);
  assert.equal(metadata.calls.sourceName, 0);
  assert.equal(metadata.calls.sync, 0);
  assert.equal(calls.length, 0);
});

test('synchronization refuses stale connection fingerprints before connecting to the source database', async () => {
  const connection = seededStore().connections.get(3);
  assert.ok(connection);
  const metadata = fakeMetadataStore();
  const { discoverer, calls } = fakeDiscoverer();
  const app = appWith(seededStore(), { schemaMetadataStore: metadata.store, schemaDiscoverer: discoverer });

  const response = await send(
    app,
    'POST',
    '/api/connections/3/schema/sync',
    validSyncBody(connection, { connectionFingerprint: 'stale-fingerprint' }),
  );

  assert.equal(response.statusCode, 400);
  assert.equal(bodyOf(response).code, '51091');
  assert.match(String(bodyOf(response).error), /changed after the tables were browsed/);
  assert.equal(calls.length, 0);
  assert.equal(metadata.calls.sync, 0);
});

test('synchronization rejects a changed effective database and a selected table that disappeared', async () => {
  const connection = seededStore().connections.get(3);
  assert.ok(connection);

  const changedDatabaseResult: SchemaDiscoveryOutcome = {
    succeeded: true,
    result: {
      databaseName: 'OtherDatabase',
      tables: discovered.succeeded ? discovered.result.tables : [],
    },
  };
  const changedDatabaseMetadata = fakeMetadataStore();
  const changedDatabaseDiscoverer = fakeDiscoverer(changedDatabaseResult);
  const changedDatabaseApp = appWith(seededStore(), {
    schemaMetadataStore: changedDatabaseMetadata.store,
    schemaDiscoverer: changedDatabaseDiscoverer.discoverer,
  });
  const changedDatabase = await send(
    changedDatabaseApp,
    'POST',
    '/api/connections/3/schema/sync',
    validSyncBody(connection),
  );
  assert.equal(changedDatabase.statusCode, 400);
  assert.equal(bodyOf(changedDatabase).code, '51097');
  assert.match(String(bodyOf(changedDatabase).error), /effective database changed/);
  assert.equal(changedDatabaseMetadata.calls.sync, 0);

  const missingTableResult: SchemaDiscoveryOutcome = {
    succeeded: true,
    result: { databaseName: 'AcmeWarehouse', tables: [] },
  };
  const missingTableMetadata = fakeMetadataStore();
  const missingTableDiscoverer = fakeDiscoverer(missingTableResult);
  const missingTableApp = appWith(seededStore(), {
    schemaMetadataStore: missingTableMetadata.store,
    schemaDiscoverer: missingTableDiscoverer.discoverer,
  });
  const missingTable = await send(
    missingTableApp,
    'POST',
    '/api/connections/3/schema/sync',
    validSyncBody(connection),
  );
  assert.equal(missingTable.statusCode, 400);
  assert.equal(bodyOf(missingTable).code, '51098');
  assert.match(String(bodyOf(missingTable).error), /is no longer visible/);
  assert.equal(missingTableMetadata.calls.sync, 0);
});

test('synchronization uses fresh server-discovered columns, ignores submitted definitions and returns exact counts', async () => {
  const configuration = seededStore();
  const connection = configuration.connections.get(3);
  assert.ok(connection);
  const lastTest = {
    testedTs: '2026-10-01T12:00:00.000Z',
    status: 'Succeeded' as const,
    failureCategory: null,
    message: 'SQL Server version',
  };
  configuration.connections.set(3, { ...connection, lastTest });
  const metadata = fakeMetadataStore({
    syncResult: { sourceId: 20, tablesAdded: 1, tablesUpdated: 2, columnsAdded: 3, columnsUpdated: 4 },
  });
  const { discoverer, calls } = fakeDiscoverer();
  const app = appWith(configuration, { schemaMetadataStore: metadata.store, schemaDiscoverer: discoverer });

  const response = await send(
    app,
    'POST',
    '/api/connections/3/schema/sync',
    validSyncBody(connection, {
      sourceId: 20,
      newSourceName: null,
      tables: [
        {
          schemaName: 'sales',
          tableName: 'Orders',
          landingScope: 'ENVIRONMENT',
          synchronizedColumnNames: ['Description'],
          columns: [{ columnName: 'ForgedColumn', dataType: 'bad', isNullable: true, ordinalPosition: 200, isPrimaryKey: false }],
        },
      ],
    }),
  );

  assert.equal(response.statusCode, 200);
  assert.deepEqual(bodyOf(response), { sourceId: 20, tablesAdded: 1, tablesUpdated: 2, columnsAdded: 3, columnsUpdated: 4 });
  assert.deepEqual(calls[0]?.credential, { kind: 'password', password: 'transient-pass' });
  assert.equal(metadata.calls.sync, 1);
  assert.equal(metadata.calls.syncInputs[0]?.existingSourceId, 20);
  assert.equal(metadata.calls.syncInputs[0]?.newSourceName, null);
  assert.deepEqual(metadata.calls.syncInputs[0]?.tables, [
    {
      schemaName: 'sales',
      tableName: 'Orders',
      landingScope: 'ENVIRONMENT',
      columns: [
        {
          columnName: 'OrderId',
          dataType: 'bigint',
          isNullable: false,
          ordinalPosition: 1,
          isPrimaryKey: true,
          isSynchronized: true,
        },
        {
          columnName: 'Description',
          dataType: 'varchar(100)',
          isNullable: true,
          ordinalPosition: 2,
          isPrimaryKey: false,
          isSynchronized: true,
        },
        {
          columnName: 'Amount',
          dataType: 'decimal(12,2)',
          isNullable: true,
          ordinalPosition: 3,
          isPrimaryKey: false,
          isSynchronized: false,
        },
      ],
    },
  ]);
  assert.ok(Buffer.isBuffer(metadata.calls.syncInputs[0]?.credentialCiphertext));
  assert.equal(response.body.includes('credentialCiphertext'), false);
  assert.equal(response.body.includes('transient-pass'), false);
  assert.equal(metadata.calls.syncInputs[0]?.tables[0]?.columns.some((column) => column.columnName === 'ForgedColumn'), false);
  assert.deepEqual(configuration.connections.get(3)?.lastTest, lastTest);
  assert.deepEqual(configuration.recordedTests, []);
});

test('synchronization rejects a selected column absent from fresh discovery', async () => {
  const connection = seededStore().connections.get(3);
  assert.ok(connection);
  const metadata = fakeMetadataStore();
  const { discoverer, calls } = fakeDiscoverer();
  const app = appWith(seededStore(), { schemaMetadataStore: metadata.store, schemaDiscoverer: discoverer });

  const response = await send(
    app,
    'POST',
    '/api/connections/3/schema/sync',
    validSyncBody(connection, {
      tables: [{
        schemaName: 'sales',
        tableName: 'Orders',
        landingScope: 'COMMON',
        synchronizedColumnNames: ['ForgedColumn'],
      }],
    }),
  );

  assert.equal(response.statusCode, 400);
  assert.equal(bodyOf(response).code, '51093');
  assert.match(String(bodyOf(response).error), /is no longer visible/);
  assert.equal(calls.length, 1);
  assert.equal(metadata.calls.sync, 0);
});

test('atomic metadata conflicts are returned without changing the latest connection test result', async () => {
  const configuration = seededStore();
  const connection = configuration.connections.get(3);
  assert.ok(connection);
  const lastTest = {
    testedTs: '2026-10-01T12:00:00.000Z',
    status: 'Failed' as const,
    failureCategory: 'LoginFailed',
    message: 'The saved test result remains.',
  };
  configuration.connections.set(3, { ...connection, lastTest });
  const metadata = fakeMetadataStore({ syncError: sqlError(51071, 'The retained column conflicts with a discovered column.') });
  const { discoverer } = fakeDiscoverer();
  const app = appWith(configuration, { schemaMetadataStore: metadata.store, schemaDiscoverer: discoverer });

  const response = await send(
    app,
    'POST',
    '/api/connections/3/schema/sync',
    validSyncBody(connection),
  );

  assert.equal(response.statusCode, 400);
  assert.equal(bodyOf(response).code, '51071');
  assert.match(String(bodyOf(response).error), /retained column conflicts/);
  assert.equal(metadata.calls.sync, 1);
  assert.equal(configuration.connections.get(3)?.hasCredential, false);
  assert.equal(configuration.credentialCiphertexts.has(3), false);
  assert.deepEqual(configuration.connections.get(3)?.lastTest, lastTest);
  assert.deepEqual(configuration.recordedTests, []);
});

test('integrated credentials never appear in discovery failure responses or logs', async () => {
  const domain = 'CanaryDomain-771';
  const userName = 'CanaryUser-772';
  const password = 'CanaryPassword-773!Zx';
  const configuration = seededStore();
  const seededConnection = configuration.connections.get(3);
  assert.ok(seededConnection);
  const connection = {
    ...seededConnection,
    authenticationMethod: 'Integrated',
    loginName: null,
  };
  configuration.connections.set(3, connection);
  const adapter: SchemaDiscoveryAdapter = {
    async discover() {
      throw new Error(`Permission denied for ${domain}\\${userName} with password ${password}.`);
    },
  };
  const discoverer = createSchemaDiscoverer({ adapters: { 'SQL Server': adapter } });
  const metadata = fakeMetadataStore();
  const logLines: string[] = [];
  const stream = new Writable({
    write(chunk, _encoding, callback) {
      logLines.push(String(chunk));
      callback();
    },
  });
  const app = appWith(configuration, {
    logger: { level: 'trace', stream },
    schemaMetadataStore: metadata.store,
    schemaDiscoverer: discoverer,
  });
  const credentials = { domain, windowsUserName: userName, password };

  const discovery = await send(app, 'POST', '/api/connections/3/schema', credentials);
  const synchronization = await send(
    app,
    'POST',
    '/api/connections/3/schema/sync',
    validSyncBody(connection, {
      domain,
      windowsUserName: userName,
      password,
    }),
  );
  await app.close();

  for (const response of [discovery, synchronization]) {
    assert.equal(response.statusCode, 502);
    assert.equal(response.body.includes(domain), false);
    assert.equal(response.body.includes(userName), false);
    assert.equal(response.body.includes(password), false);
    assert.match(response.body, /Permission denied/);
  }
  const logs = logLines.join('\n');
  assert.match(logs, /schema discovery/);
  assert.match(logs, /schema synchronization discovery/);
  for (const secret of [domain, userName, password, 'Permission denied']) {
    assert.equal(logs.includes(secret), false, `logs must not include ${secret}`);
  }
  assert.equal(metadata.calls.sync, 0);
});
