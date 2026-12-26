// Creates uniquely named fixture databases on the isolated test containers. Nothing runs unless explicitly enabled:
//
//   docker-compose --profile test up -d sqlserver-test postgres-test
//   docker-compose run --rm --no-deps -e SCHEMA_DISCOVERY_TARGETS=1 `
//     -e POSTGRES_TEST_PASSWORD=Maryam-Dev-Postgres-1 backend `
//     npx tsx --test src/schema-discovery/integration.test.ts
//
// SQL Server uses MSSQL_SA_PASSWORD, the sa password of the SQL Server test container (the backend itself runs as an
// application user, so pass it with -e). Set
// POSTGRES_TEST_PASSWORD to the same value as the postgres-test container when it differs from its default.

import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import { test } from 'node:test';
import pg from 'pg';
import sql from 'mssql';
import { createSchemaDiscoverer } from './discoverer.js';
import { postgresConfig } from '../connection-test/postgres.js';
import { sqlServerConfig } from '../connection-test/sqlserver.js';
import type { ConnectionTarget, TestCredential } from '../connection-test/types.js';

const enabled = process.env.SCHEMA_DISCOVERY_TARGETS === '1';
const skip = enabled ? false : 'set SCHEMA_DISCOVERY_TARGETS=1 with the isolated sqlserver-test and postgres-test containers running';
const suffix = randomUUID().replaceAll('-', '').slice(0, 16);
const sqlServerPassword = process.env.MSSQL_SA_PASSWORD ?? '';
const postgresPassword = process.env.POSTGRES_TEST_PASSWORD ?? 'Maryam-Dev-Postgres-1';
const timeouts = { connectTimeoutMs: 8_000, queryTimeoutMs: 8_000 };
const discover = createSchemaDiscoverer({ timeouts, overallTimeoutMs: 20_000 });

const sqlServerAdmin: ConnectionTarget = {
  databaseEngine: 'SQL Server',
  serverName: 'sqlserver-test',
  port: null,
  databaseName: 'master',
  authenticationMethod: 'Secret',
  loginName: 'sa',
  requiresEncryption: true,
  allowUntrustedCertificate: true,
};
const postgresAdmin: ConnectionTarget = {
  databaseEngine: 'PostgreSQL',
  serverName: 'postgres-test',
  port: null,
  databaseName: 'postgres',
  authenticationMethod: 'Secret',
  loginName: 'postgres',
  requiresEncryption: false,
  allowUntrustedCertificate: false,
};

async function withSqlPool<T>(target: ConnectionTarget, credential: TestCredential, use: (pool: sql.ConnectionPool) => Promise<T>): Promise<T> {
  const pool = new sql.ConnectionPool(sqlServerConfig(target, credential, timeouts, 'Maryam schema discovery integration'));
  await pool.connect();
  try {
    return await use(pool);
  } finally {
    await pool.close();
  }
}

async function withPostgresClient<T>(target: ConnectionTarget, credential: TestCredential, use: (client: pg.Client) => Promise<T>): Promise<T> {
  const client = new pg.Client(postgresConfig(target, credential, timeouts, 'Maryam schema discovery integration'));
  client.on('error', () => undefined);
  await client.connect();
  try {
    return await use(client);
  } finally {
    await client.end();
  }
}

test('SQL Server discovers native metadata only for tables visible to a restricted login', { skip }, async () => {
  assert.ok(sqlServerPassword, 'set DB_PASSWORD or MSSQL_SA_PASSWORD for the isolated SQL Server test container');
  const adminCredential: TestCredential = { kind: 'password', password: sqlServerPassword };
  const databaseName = `MaryamSchemaDiscovery_${suffix}`;
  const schemaName = `fixture_${suffix}`;
  const hiddenSchemaName = `hidden_${suffix}`;
  const loginName = `sd_${suffix}`;
  const loginPassword = `${randomBytes(24).toString('hex')}Aa!`;
  let databaseCreated = false;
  let loginCreated = false;

  try {
    await withSqlPool(sqlServerAdmin, adminCredential, async (pool) => {
      await pool.request().query(`CREATE DATABASE [${databaseName}]`);
      databaseCreated = true;
      await pool.request().query(`CREATE LOGIN [${loginName}] WITH PASSWORD = N'${loginPassword}'`);
      loginCreated = true;
    });

    const fixtureAdmin = { ...sqlServerAdmin, databaseName };
    await withSqlPool(fixtureAdmin, adminCredential, async (pool) => {
      await pool.request().query(`CREATE USER [${loginName}] FOR LOGIN [${loginName}]`);
      await pool.request().query(`CREATE SCHEMA [${schemaName}]`);
      await pool.request().query(`CREATE SCHEMA [${hiddenSchemaName}]`);
      await pool.request().query(`
CREATE TABLE [${schemaName}].[VisibleTable]
(
  [Id] int NOT NULL CONSTRAINT [PK_${suffix}] PRIMARY KEY,
  [Removed] nvarchar(20) NULL,
  [Amount] decimal(18,2) NULL,
  [Label] nvarchar(50) NULL
);
ALTER TABLE [${schemaName}].[VisibleTable] DROP COLUMN [Removed];
CREATE TABLE [${hiddenSchemaName}].[HiddenTable] ([Id] int NOT NULL);`);
      await pool.request().query(`CREATE VIEW [${schemaName}].[VisibleView] AS SELECT 1 AS [Id]`);
      await pool.request().query(`GRANT SELECT ON OBJECT::[${schemaName}].[VisibleTable] TO [${loginName}]`);
    });

    const outcome = await discover(
      { ...fixtureAdmin, loginName, authenticationMethod: 'Secret' },
      { kind: 'password', password: loginPassword },
    );
    assert.equal(outcome.succeeded, true, JSON.stringify(outcome));
    if (!outcome.succeeded) return;
    assert.equal(outcome.result.databaseName, databaseName);
    assert.deepEqual(outcome.result.tables, [
      {
        schemaName,
        tableName: 'VisibleTable',
        columns: [
          { columnName: 'Id', dataType: 'int', isNullable: false, ordinalPosition: 1, isPrimaryKey: true },
          { columnName: 'Amount', dataType: 'decimal(18,2)', isNullable: true, ordinalPosition: 3, isPrimaryKey: false },
          { columnName: 'Label', dataType: 'nvarchar(50)', isNullable: true, ordinalPosition: 4, isPrimaryKey: false },
        ],
      },
    ]);
  } finally {
    if (databaseCreated) {
      await withSqlPool(sqlServerAdmin, adminCredential, async (pool) => {
        await pool.request().query(`ALTER DATABASE [${databaseName}] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [${databaseName}]`);
      });
    }
    if (loginCreated) {
      await withSqlPool(sqlServerAdmin, adminCredential, async (pool) => {
        await pool.request().query(`DROP LOGIN [${loginName}]`);
      });
    }
  }
});

test('PostgreSQL discovers native metadata only for tables visible to a restricted role', { skip }, async () => {
  const adminCredential: TestCredential = { kind: 'password', password: postgresPassword };
  const databaseName = `maryam_schema_discovery_${suffix}`;
  const schemaName = `fixture_${suffix}`;
  const hiddenSchemaName = `hidden_${suffix}`;
  const roleName = `sd_${suffix}`;
  const rolePassword = `${randomBytes(24).toString('hex')}Aa!`;
  let databaseCreated = false;
  let roleCreated = false;

  try {
    await withPostgresClient(postgresAdmin, adminCredential, async (client) => {
      await client.query(`CREATE DATABASE "${databaseName}"`);
      databaseCreated = true;
      await client.query(`CREATE ROLE "${roleName}" LOGIN PASSWORD '${rolePassword}'`);
      roleCreated = true;
      await client.query(`GRANT CONNECT ON DATABASE "${databaseName}" TO "${roleName}"`);
    });

    const fixtureAdmin = { ...postgresAdmin, databaseName };
    await withPostgresClient(fixtureAdmin, adminCredential, async (client) => {
      await client.query(`
CREATE SCHEMA "${schemaName}";
CREATE SCHEMA "${hiddenSchemaName}";
CREATE TABLE "${schemaName}"."VisibleTable"
(
  "Id" integer PRIMARY KEY,
  "Removed" text,
  "Labels" varchar(50)[],
  "Amount" numeric(18,2)
);
ALTER TABLE "${schemaName}"."VisibleTable" DROP COLUMN "Removed";
CREATE TABLE "${hiddenSchemaName}"."HiddenTable" ("Id" integer);
CREATE VIEW "${schemaName}"."VisibleView" AS SELECT 1 AS "Id";
GRANT USAGE ON SCHEMA "${schemaName}" TO "${roleName}";
GRANT SELECT ON "${schemaName}"."VisibleTable" TO "${roleName}";`);
    });

    const outcome = await discover(
      {
        ...fixtureAdmin,
        loginName: roleName,
        authenticationMethod: 'Secret',
      },
      { kind: 'password', password: rolePassword },
    );
    assert.equal(outcome.succeeded, true, JSON.stringify(outcome));
    if (!outcome.succeeded) return;
    assert.equal(outcome.result.databaseName, databaseName);
    assert.deepEqual(outcome.result.tables, [
      {
        schemaName,
        tableName: 'VisibleTable',
        columns: [
          { columnName: 'Id', dataType: 'integer', isNullable: false, ordinalPosition: 1, isPrimaryKey: true },
          { columnName: 'Labels', dataType: 'character varying(50)[]', isNullable: true, ordinalPosition: 3, isPrimaryKey: false },
          { columnName: 'Amount', dataType: 'numeric(18,2)', isNullable: true, ordinalPosition: 4, isPrimaryKey: false },
        ],
      },
    ]);
  } finally {
    if (databaseCreated) {
      await withPostgresClient(postgresAdmin, adminCredential, async (client) => {
        await client.query(`DROP DATABASE "${databaseName}"`);
      });
    }
    if (roleCreated) {
      await withPostgresClient(postgresAdmin, adminCredential, async (client) => {
        await client.query(`DROP ROLE "${roleName}"`);
      });
    }
  }
});
