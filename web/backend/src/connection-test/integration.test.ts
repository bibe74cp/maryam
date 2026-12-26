// Runs the real tester against real servers. Skipped unless CONNECTION_TEST_TARGETS=1, because it needs the
// development SQL Server and the postgres-test container on the Compose network:
//
//   docker-compose --profile test up -d postgres-test
//   docker-compose run --rm --no-deps -e CONNECTION_TEST_TARGETS=1 backend npx tsx --test src/connection-test/integration.test.ts
//
// The SQL Server password is MSSQL_SA_PASSWORD (pass it with -e: the backend itself runs as an application user); the PostgreSQL one is
// POSTGRES_TEST_PASSWORD, or its development default. Host names can be changed with CONNECTION_TEST_SQLSERVER_HOST
// and CONNECTION_TEST_POSTGRES_HOST.

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createConnectionTester } from './tester.js';
import type { ConnectionTarget, TestOutcome } from './types.js';

const enabled = process.env.CONNECTION_TEST_TARGETS === '1';
const skip = enabled ? false : 'set CONNECTION_TEST_TARGETS=1 with the sqlserver and postgres-test containers running';

const sqlServerHost = process.env.CONNECTION_TEST_SQLSERVER_HOST ?? 'sqlserver';
const sqlServerPassword = process.env.MSSQL_SA_PASSWORD ?? '';
const postgresHost = process.env.CONNECTION_TEST_POSTGRES_HOST ?? 'postgres-test';
const postgresPassword = process.env.POSTGRES_TEST_PASSWORD ?? 'Maryam-Dev-Postgres-1';

// Short limits: an unreachable host must not hold the suite for the full production timeouts.
const tester = createConnectionTester({ timeouts: { connectTimeoutMs: 8_000, queryTimeoutMs: 8_000 }, overallTimeoutMs: 20_000 });

const sqlServer: ConnectionTarget = {
  databaseEngine: 'SQL Server',
  serverName: sqlServerHost,
  port: null,
  databaseName: 'master',
  authenticationMethod: 'Secret',
  loginName: 'sa',
  requiresEncryption: true,
  // The development SQL Server has a self-signed certificate.
  allowUntrustedCertificate: true,
};

const postgres: ConnectionTarget = {
  databaseEngine: 'PostgreSQL',
  serverName: postgresHost,
  port: null,
  databaseName: null,
  authenticationMethod: 'Secret',
  loginName: 'postgres',
  // postgres-test offers no TLS.
  requiresEncryption: false,
  allowUntrustedCertificate: false,
};

function failure(outcome: TestOutcome): string {
  return outcome.succeeded ? 'Succeeded' : outcome.category;
}

test('SQL Server: correct password succeeds with the server version', { skip }, async () => {
  const outcome = await tester(sqlServer, { kind: 'password', password: sqlServerPassword });
  assert.equal(outcome.succeeded, true, JSON.stringify(outcome));
  assert.match(outcome.succeeded ? outcome.serverVersion : '', /Microsoft SQL Server/);
});

test('SQL Server: no database name connects to the login default', { skip }, async () => {
  const outcome = await tester({ ...sqlServer, databaseName: null }, { kind: 'password', password: sqlServerPassword });
  assert.equal(outcome.succeeded, true, JSON.stringify(outcome));
});

test('SQL Server: wrong password is LoginFailed', { skip }, async () => {
  const outcome = await tester(sqlServer, { kind: 'password', password: 'Wrong-Pa55word-XYZ' });
  assert.equal(failure(outcome), 'LoginFailed');
  assert.equal(JSON.stringify(outcome).includes('Wrong-Pa55word-XYZ'), false);
});

test('SQL Server: missing database is DatabaseNotFound', { skip }, async () => {
  const outcome = await tester({ ...sqlServer, databaseName: 'MaryamNoSuchDatabase' }, { kind: 'password', password: sqlServerPassword });
  assert.equal(failure(outcome), 'DatabaseNotFound');
});

test('SQL Server: missing database with a wrong password stays LoginFailed', { skip }, async () => {
  const outcome = await tester({ ...sqlServer, databaseName: 'MaryamNoSuchDatabase' }, { kind: 'password', password: 'Wrong-Pa55word-XYZ' });
  assert.equal(failure(outcome), 'LoginFailed');
});

test('SQL Server: unknown host is Unreachable', { skip }, async () => {
  const outcome = await tester({ ...sqlServer, serverName: 'maryam-no-such-host.invalid' }, { kind: 'password', password: sqlServerPassword });
  assert.equal(failure(outcome), 'Unreachable');
});

test('SQL Server: a self-signed certificate that is not trusted is Encryption', { skip }, async () => {
  const outcome = await tester({ ...sqlServer, allowUntrustedCertificate: false }, { kind: 'password', password: sqlServerPassword });
  assert.equal(failure(outcome), 'Encryption');
});

test('PostgreSQL: correct password succeeds with the server version', { skip }, async () => {
  const outcome = await tester(postgres, { kind: 'password', password: postgresPassword });
  assert.equal(outcome.succeeded, true, JSON.stringify(outcome));
  assert.match(outcome.succeeded ? outcome.serverVersion : '', /^PostgreSQL 17/);
});

test('PostgreSQL: wrong password is LoginFailed', { skip }, async () => {
  const outcome = await tester(postgres, { kind: 'password', password: 'Wrong-Pa55word-XYZ' });
  assert.equal(failure(outcome), 'LoginFailed');
});

test('PostgreSQL: missing database is DatabaseNotFound', { skip }, async () => {
  const outcome = await tester({ ...postgres, databaseName: 'maryam_no_such_database' }, { kind: 'password', password: postgresPassword });
  assert.equal(failure(outcome), 'DatabaseNotFound');
});

test('PostgreSQL: unknown host is Unreachable', { skip }, async () => {
  const outcome = await tester({ ...postgres, serverName: 'maryam-no-such-host.invalid' }, { kind: 'password', password: postgresPassword });
  assert.equal(failure(outcome), 'Unreachable');
});

test('PostgreSQL: encryption required by a server without TLS is Encryption', { skip }, async () => {
  const outcome = await tester({ ...postgres, requiresEncryption: true }, { kind: 'password', password: postgresPassword });
  assert.equal(failure(outcome), 'Encryption');
});
