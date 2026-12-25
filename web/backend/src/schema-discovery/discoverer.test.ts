import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createSchemaDiscoverer } from './discoverer.js';
import type { ConnectionTarget, TestCredential } from '../connection-test/types.js';
import type { SchemaDiscoveryAdapter } from './types.js';

const password = { kind: 'password', password: 'sentinel-password' } as const;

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

test('missing credentials fail before calling an adapter and ManagedIdentity returns unsupported without connecting', async () => {
  let calls = 0;
  const adapter: SchemaDiscoveryAdapter = {
    async discover() {
      calls += 1;
      return { databaseName: 'source', tables: [] };
    },
  };
  const discover = createSchemaDiscoverer({ adapters: { 'SQL Server': adapter, PostgreSQL: adapter } });

  await assert.rejects(discover(target(), undefined), /called with a missing credential/);
  const unsupported = await discover(target({ authenticationMethod: 'ManagedIdentity', loginName: null }), undefined);

  assert.deepEqual(unsupported, {
    succeeded: false,
    category: 'UnsupportedAuthentication',
    message: 'Managed identity connections cannot browse their schema yet.',
  });
  assert.equal(calls, 0);
});

test('query failures are categorized and credential-bearing account/password text is sanitized', async () => {
  const credential: TestCredential = {
    kind: 'windows',
    domain: 'SENTINELDOMAIN',
    userName: 'sentinel-user',
    password: 'sentinel-password',
  };
  const adapter: SchemaDiscoveryAdapter = {
    async discover() {
      throw new Error(`Permission denied for ${credential.domain}\\${credential.userName} using ${credential.password}.`);
    },
  };
  const discover = createSchemaDiscoverer({ adapters: { 'SQL Server': adapter } });

  const outcome = await discover(target({ authenticationMethod: 'Integrated', loginName: null }), credential);

  assert.equal(outcome.succeeded, false);
  if (outcome.succeeded) return;
  assert.equal(outcome.category, 'Other');
  assert.doesNotMatch(outcome.message, /SENTINELDOMAIN|sentinel-user|sentinel-password/i);
  assert.match(outcome.message, /\*\*\*/);
});

test('the overall timeout aborts the adapter and returns an explicit timeout outcome', async () => {
  let aborted = false;
  const adapter: SchemaDiscoveryAdapter = {
    discover(_target, _credential, _timeouts, signal) {
      return new Promise((_resolve, reject) => {
        signal.addEventListener(
          'abort',
          () => {
            aborted = true;
            reject(new Error('query cancelled'));
          },
          { once: true },
        );
      });
    },
  };
  const discover = createSchemaDiscoverer({ overallTimeoutMs: 5, adapters: { 'SQL Server': adapter } });

  const outcome = await discover(target(), password);

  assert.deepEqual(outcome, {
    succeeded: false,
    category: 'Timeout',
    message: 'The server did not answer within the time limit.',
  });
  assert.equal(aborted, true);
});
