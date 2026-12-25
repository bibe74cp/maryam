import assert from 'node:assert/strict';
import { test } from 'node:test';
import type pg from 'pg';
import type sql from 'mssql';
import { createPostgresDiscoveryAdapter, POSTGRES_DISCOVERY_QUERY, type SchemaPostgresClient } from './postgres.js';
import { createSqlServerDiscoveryAdapter, SQL_SERVER_DISCOVERY_QUERY, type SchemaSqlServerPool } from './sqlserver.js';
import type { ConnectionTarget, TestTimeouts } from '../connection-test/types.js';

const timeouts: TestTimeouts = { connectTimeoutMs: 15_000, queryTimeoutMs: 10_000 };
const password = { kind: 'password', password: 'test-password' } as const;

function target(overrides: Partial<ConnectionTarget> = {}): ConnectionTarget {
  return {
    databaseEngine: 'SQL Server',
    serverName: 'source.example',
    port: null,
    databaseName: null,
    authenticationMethod: 'Secret',
    loginName: 'reader',
    requiresEncryption: true,
    allowUntrustedCertificate: false,
    ...overrides,
  };
}

class FakeSqlServerPool implements SchemaSqlServerPool {
  readonly queries: string[] = [];
  closed = 0;

  constructor(
    readonly config: sql.config,
    private readonly rows: Array<Record<string, unknown>>,
  ) {}

  async connect(): Promise<void> {}

  request() {
    return {
      query: async (text: string) => {
        this.queries.push(text);
        return { recordset: this.rows };
      },
    };
  }

  async close(): Promise<void> {
    this.closed += 1;
  }
}

class FakePostgresClient implements SchemaPostgresClient {
  readonly queries: string[] = [];
  ended = 0;

  constructor(
    readonly config: pg.ClientConfig,
    private readonly rows: Array<Record<string, unknown>>,
  ) {}

  async connect(): Promise<void> {}

  async query(text: string) {
    this.queries.push(text);
    return { rows: this.rows };
  }

  async end(): Promise<void> {
    this.ended += 1;
  }
}

test('SQL Server discovery preserves qualified tables, primary keys, ordinal gaps and native type details', async () => {
  const pools: FakeSqlServerPool[] = [];
  const adapter = createSqlServerDiscoveryAdapter((config) => {
    const pool = new FakeSqlServerPool(config, [
      { DatabaseName: 'crm-default', SchemaName: 'archive', TableName: 'Orders', ColumnName: 'LegacyId', DataType: 'bigint', IsNullable: false, OrdinalPosition: 1, IsPrimaryKey: true },
      { DatabaseName: 'crm-default', SchemaName: 'sales', TableName: 'Orders', ColumnName: 'OrderId', DataType: 'nvarchar(100)', IsNullable: false, OrdinalPosition: 1, IsPrimaryKey: true },
      { DatabaseName: 'crm-default', SchemaName: 'sales', TableName: 'Orders', ColumnName: 'Amount', DataType: 'decimal(18,2)', IsNullable: true, OrdinalPosition: 3, IsPrimaryKey: false },
      { DatabaseName: 'crm-default', SchemaName: 'sales', TableName: 'Orders', ColumnName: 'CreatedAt', DataType: 'datetime2(7)', IsNullable: false, OrdinalPosition: 4, IsPrimaryKey: false },
    ]);
    pools.push(pool);
    return pool;
  });

  const result = await adapter.discover(target(), password, timeouts, new AbortController().signal);

  assert.equal(result.databaseName, 'crm-default');
  assert.deepEqual(result.tables, [
    {
      schemaName: 'archive',
      tableName: 'Orders',
      columns: [{ columnName: 'LegacyId', dataType: 'bigint', isNullable: false, ordinalPosition: 1, isPrimaryKey: true }],
    },
    {
      schemaName: 'sales',
      tableName: 'Orders',
      columns: [
        { columnName: 'OrderId', dataType: 'nvarchar(100)', isNullable: false, ordinalPosition: 1, isPrimaryKey: true },
        { columnName: 'Amount', dataType: 'decimal(18,2)', isNullable: true, ordinalPosition: 3, isPrimaryKey: false },
        { columnName: 'CreatedAt', dataType: 'datetime2(7)', isNullable: false, ordinalPosition: 4, isPrimaryKey: false },
      ],
    },
  ]);
  assert.equal('database' in (pools[0]?.config ?? {}), false, 'the server default database is used');
  assert.equal(pools[0]?.closed, 1);
  assert.deepEqual(pools[0]?.queries, [SQL_SERVER_DISCOVERY_QUERY]);
  assert.match(SQL_SERVER_DISCOVERY_QUERY, /DB_NAME\(\)/);
  assert.match(SQL_SERVER_DISCOVERY_QUERY, /JOIN sys\.tables/);
  assert.match(SQL_SERVER_DISCOVERY_QUERY, /JOIN sys\.schemas/);
  assert.match(SQL_SERVER_DISCOVERY_QUERY, /JOIN sys\.types/);
  assert.match(SQL_SERVER_DISCOVERY_QUERY, /sys\.columns/);
  assert.match(SQL_SERVER_DISCOVERY_QUERY, /i\.\[is_primary_key\] = 1/);
  assert.match(SQL_SERVER_DISCOVERY_QUERY, /t\.\[is_ms_shipped\] = 0/);
  assert.doesNotMatch(SQL_SERVER_DISCOVERY_QUERY, /sys\.views/);
});

test('PostgreSQL discovery keeps native type formatting and excludes views, system and dropped columns', async () => {
  const clients: FakePostgresClient[] = [];
  const adapter = createPostgresDiscoveryAdapter((config) => {
    const client = new FakePostgresClient(config, [
      { DatabaseName: 'shop', SchemaName: 'archive', TableName: 'Orders', ColumnName: 'LegacyId', DataType: 'bigint', IsNullable: false, OrdinalPosition: 1, IsPrimaryKey: true },
      { DatabaseName: 'shop', SchemaName: 'sales', TableName: 'Orders', ColumnName: 'OrderId', DataType: 'integer', IsNullable: false, OrdinalPosition: 1, IsPrimaryKey: true },
      { DatabaseName: 'shop', SchemaName: 'sales', TableName: 'Orders', ColumnName: 'Labels', DataType: 'character varying(50)[]', IsNullable: true, OrdinalPosition: 3, IsPrimaryKey: false },
      { DatabaseName: 'shop', SchemaName: 'sales', TableName: 'Orders', ColumnName: 'Amount', DataType: 'numeric(18,2)', IsNullable: true, OrdinalPosition: 4, IsPrimaryKey: false },
    ]);
    clients.push(client);
    return client;
  });

  const result = await adapter.discover(target({ databaseEngine: 'PostgreSQL' }), password, timeouts, new AbortController().signal);

  assert.equal(result.databaseName, 'shop');
  assert.deepEqual(result.tables.map(({ schemaName, tableName }) => [schemaName, tableName]), [
    ['archive', 'Orders'],
    ['sales', 'Orders'],
  ]);
  assert.deepEqual(result.tables[1]?.columns.map(({ dataType, ordinalPosition, isPrimaryKey }) => [dataType, ordinalPosition, isPrimaryKey]), [
    ['integer', 1, true],
    ['character varying(50)[]', 3, false],
    ['numeric(18,2)', 4, false],
  ]);
  assert.equal(clients[0]?.config.database, 'postgres', 'the PostgreSQL default database is used');
  assert.equal(clients[0]?.ended, 1);
  assert.deepEqual(clients[0]?.queries, [POSTGRES_DISCOVERY_QUERY]);
  assert.match(POSTGRES_DISCOVERY_QUERY, /current_database\(\)/);
  assert.match(POSTGRES_DISCOVERY_QUERY, /c\.relkind IN \('r', 'p'\)/);
  assert.match(POSTGRES_DISCOVERY_QUERY, /a\.attisdropped/);
  assert.match(POSTGRES_DISCOVERY_QUERY, /nspname NOT LIKE 'pg_%'/);
  assert.match(POSTGRES_DISCOVERY_QUERY, /information_schema/);
  assert.match(POSTGRES_DISCOVERY_QUERY, /pg_catalog\.pg_index/);
});

test('discovery returns the resolved database when no visible user tables exist', async () => {
  const sqlAdapter = createSqlServerDiscoveryAdapter((config) =>
    new FakeSqlServerPool(config, [
      { DatabaseName: 'empty-sql', SchemaName: null, TableName: null, ColumnName: null, DataType: null, IsNullable: null, OrdinalPosition: null, IsPrimaryKey: null },
    ]),
  );
  const postgresAdapter = createPostgresDiscoveryAdapter((config) =>
    new FakePostgresClient(config, [
      { DatabaseName: 'empty-pg', SchemaName: null, TableName: null, ColumnName: null, DataType: null, IsNullable: null, OrdinalPosition: null, IsPrimaryKey: null },
    ]),
  );

  const [sqlResult, postgresResult] = await Promise.all([
    sqlAdapter.discover(target(), password, timeouts, new AbortController().signal),
    postgresAdapter.discover(target({ databaseEngine: 'PostgreSQL' }), password, timeouts, new AbortController().signal),
  ]);

  assert.deepEqual(sqlResult, { databaseName: 'empty-sql', tables: [] });
  assert.deepEqual(postgresResult, { databaseName: 'empty-pg', tables: [] });
});

test('SQL Server closes the pool when an in-flight discovery query is cancelled', async () => {
  let closeCalls = 0;
  let cancelQuery: (error: Error) => void = () => undefined;
  const adapter = createSqlServerDiscoveryAdapter(() => ({
    async connect() {},
    request() {
      return {
        query: async () =>
          new Promise((_resolve, reject) => {
            cancelQuery = reject;
          }),
      };
    },
    async close() {
      closeCalls += 1;
      cancelQuery(new Error('query cancelled'));
    },
  }));
  const controller = new AbortController();
  const pending = adapter.discover(target(), password, timeouts, controller.signal);
  await new Promise((resolve) => setImmediate(resolve));
  controller.abort();

  await assert.rejects(pending, /query cancelled/);
  assert.ok(closeCalls >= 1);
});

test('PostgreSQL closes the client when an in-flight discovery query is cancelled', async () => {
  let endCalls = 0;
  let cancelQuery: (error: Error) => void = () => undefined;
  const adapter = createPostgresDiscoveryAdapter(() => ({
    on() {
      return this;
    },
    async connect() {},
    query: async () =>
      new Promise((_resolve, reject) => {
        cancelQuery = reject;
      }),
    async end() {
      endCalls += 1;
      cancelQuery(new Error('query cancelled'));
    },
  }));
  const controller = new AbortController();
  const pending = adapter.discover(target({ databaseEngine: 'PostgreSQL' }), password, timeouts, controller.signal);
  await new Promise((resolve) => setImmediate(resolve));
  controller.abort();

  await assert.rejects(pending, /query cancelled/);
  assert.ok(endCalls >= 1);
});
