import assert from 'node:assert/strict';
import { test } from 'node:test';
import { buildApp } from './app.js';
import { createCredentialCipher } from './credential-encryption.js';
import type { AuthStore } from './auth.js';
import type { ConfigurationStore } from './configuration.js';
import type { DatabaseCheck } from './database.js';

const secret = 'Sup3r-Secret!';

const noAuthStore: AuthStore = {
  async findUserForSignIn() {
    return undefined;
  },
  async createSession() {},
  async findSession() {
    return undefined;
  },
  async deleteSession() {},
  async deleteExpiredSessions() {},
};

// These tests never call a configuration route, so the store is never used.
const noConfigurationStore = {} as ConfigurationStore;

function appWith(checkDatabase: DatabaseCheck, databaseTimeoutMs = 3000) {
  return buildApp({
    checkDatabase,
    authStore: noAuthStore,
    configurationStore: noConfigurationStore,
    credentialCipher: createCredentialCipher(Buffer.alloc(32)),
    databaseTimeoutMs,
    logger: false,
  });
}

test('health is 200 with the service and the database up', async () => {
  const response = await appWith(async () => {}).inject('/health');
  assert.equal(response.statusCode, 200);
  assert.deepEqual(response.json(), { status: 'ok', database: 'up' });
});

test('health is 503 with the database down', async () => {
  const response = await appWith(async () => {
    throw new Error('connect ECONNREFUSED sqlserver:1433');
  }).inject('/health');
  assert.equal(response.statusCode, 503);
  assert.deepEqual(response.json(), { status: 'degraded', database: 'down' });
});

test('a database that is too slow counts as down', async () => {
  const response = await appWith(() => new Promise<void>(() => {}), 50).inject('/health');
  assert.equal(response.statusCode, 503);
  assert.equal(response.json().database, 'down');
});

test('the body never carries credentials or connection details', async () => {
  const response = await appWith(async () => {
    throw new Error(`Login failed for user 'sa' (password ${secret}) on sqlserver:1433`);
  }).inject('/health');
  assert.equal(response.statusCode, 503);
  for (const text of [secret, 'sqlserver', '1433', 'Login failed']) {
    assert.equal(response.body.includes(text), false, `the body mentions "${text}"`);
  }
});
