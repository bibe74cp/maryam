import assert from 'node:assert/strict';
import sql from 'mssql';
import { test } from 'node:test';
import type { ConnectionRecord } from './configuration.js';
import {
  createSqlSchemaMetadataStore,
  type SchemaMetadataPool,
  type SchemaMetadataRequest,
} from './schema-metadata-store.js';
import type { SyncSourceTablesInput } from './schema-metadata.js';

interface BoundParameter {
  type: unknown;
  value?: unknown;
  output: boolean;
}

class FakeRequest implements SchemaMetadataRequest {
  readonly parameters = new Map<string, BoundParameter>();
  queryText = '';
  procedureName = '';

  constructor(
    private readonly queryResult: Array<Record<string, unknown>>,
    private readonly procedureResult: Record<string, unknown>,
  ) {}

  input(name: string, type: unknown, value: unknown): this {
    this.parameters.set(name, { type, value, output: false });
    return this;
  }

  output(name: string, type: unknown): this {
    this.parameters.set(name, { type, output: true });
    return this;
  }

  async query(text: string) {
    this.queryText = text;
    return { recordset: this.queryResult };
  }

  async execute(name: string) {
    this.procedureName = name;
    return { output: this.procedureResult };
  }
}

function fakePool(
  queryResult: Array<Record<string, unknown>> = [],
  procedureResult: Record<string, unknown> = {},
): { pool: SchemaMetadataPool; requests: FakeRequest[] } {
  const requests: FakeRequest[] = [];
  const pool: SchemaMetadataPool = async () => ({
    request() {
      const request = new FakeRequest(queryResult, procedureResult);
      requests.push(request);
      return request;
    },
  });
  return { pool, requests };
}

test('compatible source listing is bound to the requested connection and groups its registered tables', async () => {
  const { pool, requests } = fakePool([
    { SourceId: 12, SourceName: 'CRM', SourceType: 'SQL Server', ConnectionId: 7, SchemaName: 'archive', TableName: 'Orders', LandingScope: 'ENVIRONMENT', ColumnName: 'OrderId', IsSynchronized: true },
    { SourceId: 12, SourceName: 'CRM', SourceType: 'SQL Server', ConnectionId: 7, SchemaName: 'archive', TableName: 'Orders', LandingScope: 'ENVIRONMENT', ColumnName: 'Amount', IsSynchronized: false },
    { SourceId: 12, SourceName: 'CRM', SourceType: 'SQL Server', ConnectionId: 7, SchemaName: 'sales', TableName: 'Orders', LandingScope: 'COMMON', ColumnName: null, IsSynchronized: null },
    { SourceId: 13, SourceName: 'ERP', SourceType: 'SQL Server', ConnectionId: 7, SchemaName: null, TableName: null, LandingScope: null, ColumnName: null, IsSynchronized: null },
  ]);
  const store = createSqlSchemaMetadataStore(pool);

  const sources = await store.listCompatibleSources(7);

  assert.deepEqual(sources, [
    {
      sourceId: 12,
      sourceName: 'CRM',
      sourceType: 'SQL Server',
      connectionId: 7,
      tables: [
        {
          schemaName: 'archive',
          tableName: 'Orders',
          landingScope: 'ENVIRONMENT',
          columns: [
            { columnName: 'OrderId', isSynchronized: true },
            { columnName: 'Amount', isSynchronized: false },
          ],
        },
        { schemaName: 'sales', tableName: 'Orders', landingScope: 'COMMON', columns: [] },
      ],
    },
    { sourceId: 13, sourceName: 'ERP', sourceType: 'SQL Server', connectionId: 7, tables: [] },
  ]);
  assert.equal(requests[0]?.parameters.get('ConnectionId')?.type, sql.Int);
  assert.equal(requests[0]?.parameters.get('ConnectionId')?.value, 7);
  assert.match(requests[0]?.queryText ?? '', /s\.\[ConnectionId\] = @ConnectionId/);
  assert.match(requests[0]?.queryText ?? '', /s\.\[SourceType\] = cn\.\[DatabaseEngine\]/);
  assert.match(requests[0]?.queryText ?? '', /cn\.\[ClientId\] = s\.\[ClientId\]/);
});

test('source-name checks bind the name and scope uniqueness to the connection client', async () => {
  const { pool, requests } = fakePool([{ Exists: 1 }]);
  const store = createSqlSchemaMetadataStore(pool);

  assert.equal(await store.sourceNameExists(7, 'CRM'), true);
  assert.equal(requests[0]?.parameters.get('ConnectionId')?.value, 7);
  assert.equal(requests[0]?.parameters.get('ConnectionId')?.type, sql.Int);
  assert.equal(requests[0]?.parameters.get('SourceName')?.value, 'CRM');
  assert.deepEqual(requests[0]?.parameters.get('SourceName')?.type, sql.NVarChar(100));
  assert.match(requests[0]?.queryText ?? '', /target\.\[ConnectionId\] = @ConnectionId/);
  assert.match(requests[0]?.queryText ?? '', /s\.\[ClientId\] = target\.\[ClientId\]/);
  assert.doesNotMatch(requests[0]?.queryText ?? '', /s\.\[ConnectionId\]/);
});

test('table synchronization binds the saved connection, complete discovered payload and maps procedure outputs', async () => {
  const { pool, requests } = fakePool([], {
    SourceId: 42,
    TablesAdded: 1,
    TablesUpdated: 2,
    ColumnsAdded: 3,
    ColumnsUpdated: 4,
  });
  const store = createSqlSchemaMetadataStore(pool);
  const connection: ConnectionRecord = {
    connectionId: 7,
    clientId: 3,
    clientCode: 'ACME',
    connectionName: 'CRM',
    databaseEngine: 'SQL Server',
    serverName: 'crm.example',
    port: null,
    databaseName: null,
    authenticationMethod: 'Secret',
    loginName: 'reader',
    hasCredential: false,
    requiresEncryption: true,
    allowUntrustedCertificate: false,
    lastTest: null,
  };
  const input: SyncSourceTablesInput = {
    connection,
    credentialCiphertext: Buffer.from([1, 2, 3]),
    existingSourceId: null,
    newSourceName: 'CRM Source',
    tables: [
      {
        schemaName: 'sales',
        tableName: 'Orders',
        landingScope: 'COMMON',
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
            columnName: 'Amount',
            dataType: 'decimal(18,2)',
            isNullable: true,
            ordinalPosition: 3,
            isPrimaryKey: false,
            isSynchronized: false,
          },
        ],
      },
    ],
  };

  const result = await store.syncSourceTables(input);
  const request = requests[0];

  assert.deepEqual(result, { sourceId: 42, tablesAdded: 1, tablesUpdated: 2, columnsAdded: 3, columnsUpdated: 4 });
  assert.equal(request?.procedureName, 'meta.SyncSourceTables');
  const parameters = request?.parameters;
  assert.equal(parameters?.get('ConnectionId')?.type, sql.Int);
  assert.equal(parameters?.get('ConnectionId')?.value, 7);
  assert.equal(parameters?.get('ExpectedConnectionName')?.value, 'CRM');
  assert.equal(parameters?.get('ExpectedDatabaseEngine')?.value, 'SQL Server');
  assert.equal(parameters?.get('ExpectedServerName')?.value, 'crm.example');
  assert.equal(parameters?.get('ExpectedPort')?.value, null);
  assert.equal(parameters?.get('ExpectedDatabaseName')?.value, null);
  assert.equal(parameters?.get('ExpectedAuthenticationMethod')?.value, 'Secret');
  assert.equal(parameters?.get('ExpectedLoginName')?.value, 'reader');
  assert.deepEqual(parameters?.get('ExpectedHasCredential')?.value, false);
  assert.deepEqual(parameters?.get('CredentialCiphertext')?.value, Buffer.from([1, 2, 3]));
  assert.equal(parameters?.get('ExpectedRequiresEncryption')?.value, true);
  assert.equal(parameters?.get('ExpectedAllowUntrustedCertificate')?.value, false);
  assert.equal(parameters?.get('ExistingSourceId')?.value, null);
  assert.equal(parameters?.get('NewSourceName')?.value, 'CRM Source');
  const payload = JSON.parse(String(parameters?.get('TablesJson')?.value)) as unknown;
  assert.deepEqual(payload, [
    {
      schemaName: 'sales',
      tableName: 'Orders',
      landingScope: 'COMMON',
      columns: input.tables[0]?.columns,
    },
  ]);
  for (const name of ['SourceId', 'TablesAdded', 'TablesUpdated', 'ColumnsAdded', 'ColumnsUpdated']) {
    assert.deepEqual(parameters?.get(name), { type: sql.Int, output: true });
  }
});
