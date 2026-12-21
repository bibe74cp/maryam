import assert from 'node:assert/strict';
import { test } from 'node:test';
import type pg from 'pg';
import type sql from 'mssql';
import { createPostgresAdapter, POSTGRES_VERSION_QUERY, postgresConfig, type PostgresClient } from './postgres.js';
import { sqlServerErrors } from './recorded-errors.js';
import { CANNOT_OPEN_DATABASE, createSqlServerAdapter, SQL_SERVER_VERSION_QUERY, sqlServerConfig, type SqlServerPool } from './sqlserver.js';
import type { ConnectionTarget, TestTimeouts } from './types.js';

const timeouts: TestTimeouts = { connectTimeoutMs: 15_000, queryTimeoutMs: 10_000 };

function target(overrides: Partial<ConnectionTarget> = {}): ConnectionTarget {
  return {
    databaseEngine: 'SQL Server',
    serverName: 'crm-sql01',
    port: null,
    databaseName: 'CRM',
    authenticationMethod: 'Secret',
    loginName: 'crm_reader',
    requiresEncryption: true,
    allowUntrustedCertificate: false,
    ...overrides,
  };
}

const password = { kind: 'password', password: 'Pa55word!' } as const;
const windows = { kind: 'windows', domain: 'CORP', userName: 'alice', password: 'Pa55word!' } as const;

test('SQL Server with user and password: login name, password, encryption options and the default port', () => {
  const config = sqlServerConfig(target(), password, timeouts);
  assert.equal(config.server, 'crm-sql01');
  assert.equal(config.port, 1433);
  assert.equal(config.database, 'CRM');
  assert.equal(config.user, 'crm_reader');
  assert.equal(config.password, 'Pa55word!');
  assert.equal(config.authentication, undefined);
  assert.deepEqual(config.options, { encrypt: true, trustServerCertificate: false, appName: 'Maryam connection test' });
  assert.equal(config.connectionTimeout, 15_000);
  assert.equal(config.requestTimeout, 10_000);
  assert.deepEqual(config.pool, { max: 1, min: 0 });
});

test('SQL Server encryption options, an explicit port and no database', () => {
  for (const [requiresEncryption, allowUntrustedCertificate] of [
    [false, false],
    [true, true],
    [false, true],
  ] as const) {
    const config = sqlServerConfig(target({ requiresEncryption, allowUntrustedCertificate, port: 14330, databaseName: null }), password, timeouts);
    assert.equal(config.options?.encrypt, requiresEncryption);
    assert.equal(config.options?.trustServerCertificate, allowUntrustedCertificate);
    assert.equal(config.port, 14330);
    assert.equal('database' in config, false, 'without a database, the login default is used');
  }
});

test('SQL Server integrated authentication uses NTLM with the typed domain account', () => {
  const config = sqlServerConfig(target({ authenticationMethod: 'Integrated', loginName: null }), windows, timeouts);
  assert.equal(config.user, undefined);
  assert.equal(config.password, undefined);
  assert.deepEqual(config.authentication, { type: 'ntlm', options: { domain: 'CORP', userName: 'alice', password: 'Pa55word!' } });
});

test('SQL Server refuses a credential that does not fit the method', () => {
  assert.throws(() => sqlServerConfig(target(), windows, timeouts));
  assert.throws(() => sqlServerConfig(target({ authenticationMethod: 'Integrated' }), password, timeouts));
  assert.throws(() => sqlServerConfig(target({ authenticationMethod: 'ManagedIdentity' }), password, timeouts));
});

test('PostgreSQL: default port and database, login, ssl options and timeouts', () => {
  const config = postgresConfig(target({ databaseEngine: 'PostgreSQL', databaseName: null }), password, timeouts);
  assert.equal(config.host, 'crm-sql01');
  assert.equal(config.port, 5432);
  assert.equal(config.database, 'postgres');
  assert.equal(config.user, 'crm_reader');
  assert.equal(config.password, 'Pa55word!');
  assert.deepEqual(config.ssl, { rejectUnauthorized: true });
  assert.equal(config.connectionTimeoutMillis, 15_000);
  assert.equal(config.query_timeout, 10_000);
  assert.equal(config.statement_timeout, 10_000);

  assert.deepEqual(postgresConfig(target({ databaseEngine: 'PostgreSQL', allowUntrustedCertificate: true }), password, timeouts).ssl, {
    rejectUnauthorized: false,
  });
  assert.equal(postgresConfig(target({ databaseEngine: 'PostgreSQL', requiresEncryption: false }), password, timeouts).ssl, false);
  const explicit = postgresConfig(target({ databaseEngine: 'PostgreSQL', port: 6432, databaseName: 'shop' }), password, timeouts);
  assert.equal(explicit.port, 6432);
  assert.equal(explicit.database, 'shop');
});

test('PostgreSQL accepts only user and password', () => {
  assert.throws(() => postgresConfig(target({ databaseEngine: 'PostgreSQL', authenticationMethod: 'Integrated' }), windows, timeouts));
  assert.throws(() => postgresConfig(target({ databaseEngine: 'PostgreSQL' }), windows, timeouts));
});

// A stand-in pool that records what the adapter did with it.
class FakePool implements SqlServerPool {
  readonly queries: string[] = [];
  closed = 0;
  constructor(
    readonly config: sql.config,
    private readonly connectResult: () => Promise<unknown>,
    private readonly rows: Array<Record<string, unknown>> = [],
  ) {}
  connect() {
    return this.connectResult();
  }
  request() {
    return {
      query: async (text: string) => {
        this.queries.push(text);
        return { recordset: this.rows };
      },
    };
  }
  async close() {
    this.closed += 1;
  }
}

test('the SQL Server adapter runs only the version query and closes the connection after success', async () => {
  const pools: FakePool[] = [];
  const adapter = createSqlServerAdapter((config) => {
    const pool = new FakePool(config, async () => undefined, [
      { ProductVersion: '17.0.5075.4', VersionText: 'Microsoft SQL Server 2025 (RTM) - 17.0.5075.4 (X64)\n\tOct 1 2026\n\tDeveloper Edition' },
    ]);
    pools.push(pool);
    return pool;
  });
  const version = await adapter.run(target(), password, timeouts, new AbortController().signal);
  assert.equal(version, 'Microsoft SQL Server 2025 (RTM) - 17.0.5075.4 (X64)');
  assert.equal(pools.length, 1);
  assert.deepEqual(pools[0]?.queries, [SQL_SERVER_VERSION_QUERY]);
  assert.match(SQL_SERVER_VERSION_QUERY, /^SELECT /);
  assert.equal(pools[0]?.closed, 1);
});

test('the SQL Server adapter closes the connection after a failure', async () => {
  const pools: FakePool[] = [];
  const adapter = createSqlServerAdapter((config) => {
    const pool = new FakePool(config, async () => {
      throw sqlServerErrors.unknownHost;
    });
    pools.push(pool);
    return pool;
  });
  await assert.rejects(adapter.run(target(), password, timeouts, new AbortController().signal), sqlServerErrors.unknownHost);
  assert.equal(pools.length, 1, 'no probe for a failure that is not a login failure');
  assert.equal(pools[0]?.closed, 1);
});

test('a login failure on a named database is a missing database when the login works without it', async () => {
  const pools: FakePool[] = [];
  const adapter = createSqlServerAdapter((config) => {
    const pool = new FakePool(config, async () => {
      if (config.database !== undefined) throw sqlServerErrors.loginFailed;
    });
    pools.push(pool);
    return pool;
  });
  await assert.rejects(adapter.run(target({ databaseName: 'NoSuchDatabase' }), password, timeouts, new AbortController().signal), (error: unknown) => {
    assert.equal((error as { number?: number }).number, CANNOT_OPEN_DATABASE);
    return true;
  });
  assert.equal(pools.length, 2);
  assert.equal('database' in (pools[1]?.config ?? {}), false, 'the probe names no database');
  assert.deepEqual(pools[1]?.queries, [], 'the probe runs no query');
  assert.deepEqual(
    pools.map((pool) => pool.closed),
    [1, 1],
  );
});

test('a login failure that also fails without the database stays a login failure', async () => {
  const pools: FakePool[] = [];
  const adapter = createSqlServerAdapter((config) => {
    const pool = new FakePool(config, async () => {
      throw sqlServerErrors.loginFailed;
    });
    pools.push(pool);
    return pool;
  });
  await assert.rejects(adapter.run(target(), password, timeouts, new AbortController().signal), sqlServerErrors.loginFailed);
  assert.equal(pools.length, 2);
  assert.deepEqual(
    pools.map((pool) => pool.closed),
    [1, 1],
  );
});

test('a login failure without a database name is not probed', async () => {
  let created = 0;
  const adapter = createSqlServerAdapter((config) => {
    created += 1;
    return new FakePool(config, async () => {
      throw sqlServerErrors.loginFailed;
    });
  });
  await assert.rejects(adapter.run(target({ databaseName: null }), password, timeouts, new AbortController().signal), sqlServerErrors.loginFailed);
  assert.equal(created, 1);
});

test('aborting closes a SQL Server connection that is still opening', async () => {
  const controller = new AbortController();
  let pool: FakePool | undefined;
  const adapter = createSqlServerAdapter((config) => {
    pool = new FakePool(config, () => new Promise(() => undefined));
    return pool;
  });
  void adapter.run(target(), password, timeouts, controller.signal).catch(() => undefined);
  await new Promise((resolve) => setImmediate(resolve));
  controller.abort();
  assert.equal(pool?.closed, 1);
});

class FakeClient implements PostgresClient {
  readonly queries: string[] = [];
  ended = 0;
  constructor(
    readonly config: pg.ClientConfig,
    private readonly connectResult: () => Promise<unknown>,
  ) {}
  connect() {
    return this.connectResult();
  }
  async query(text: string) {
    this.queries.push(text);
    return { rows: [{ server_version: '17.12 (Debian 17.12-1.pgdg13+1)' }] };
  }
  async end() {
    this.ended += 1;
  }
}

test('the PostgreSQL adapter runs SHOW server_version and closes the client after success and after failure', async () => {
  const clients: FakeClient[] = [];
  const ok = createPostgresAdapter((config) => {
    const client = new FakeClient(config, async () => undefined);
    clients.push(client);
    return client;
  });
  const pgTarget = target({ databaseEngine: 'PostgreSQL' });
  assert.equal(await ok.run(pgTarget, password, timeouts, new AbortController().signal), 'PostgreSQL 17.12 (Debian 17.12-1.pgdg13+1)');
  assert.deepEqual(clients[0]?.queries, [POSTGRES_VERSION_QUERY]);
  assert.equal(clients[0]?.ended, 1);

  const failure = new Error('connect ECONNREFUSED');
  const failing = createPostgresAdapter((config) => {
    const client = new FakeClient(config, async () => {
      throw failure;
    });
    clients.push(client);
    return client;
  });
  await assert.rejects(failing.run(pgTarget, password, timeouts, new AbortController().signal), failure);
  assert.equal(clients[1]?.ended, 1);
  assert.deepEqual(clients[1]?.queries, []);
});
