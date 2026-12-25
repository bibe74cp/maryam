import assert from 'node:assert/strict';
import { Writable } from 'node:stream';
import { test } from 'node:test';
import { appWith, bodyOf, get, seededStore, send, type Payload } from './testing/fake-configuration-store.js';
import {
  localSecretReference,
  VaultUnavailableError,
  type LocalSecretVault,
} from './local-secret-vault.js';

function fakeVault(): LocalSecretVault & { values: Map<string, string>; deletes: string[] } {
  const values = new Map<string, string>();
  const deletes: string[] = [];
  return {
    values,
    deletes,
    async list() {
      return [...values.keys()].sort().map((name) => ({ name, reference: localSecretReference(name) }));
    },
    async save(name, value) {
      values.set(name, value);
      return { name, reference: localSecretReference(name) };
    },
    async resolve(name) {
      return values.get(name);
    },
    async delete(name) {
      deletes.push(name);
      return values.delete(name);
    },
  };
}

test('vault routes require a signed-in session', async () => {
  const vault = fakeVault();
  const app = appWith(seededStore(), { localSecretVault: vault });
  const response = await get(app, '/api/vault/secrets', {});
  assert.equal(response.statusCode, 401);
  assert.deepEqual(vault.values, new Map());
});

test('save and list return metadata only and never log the submitted value', async () => {
  const vault = fakeVault();
  let logs = '';
  const stream = new Writable({
    write(chunk, _encoding, callback) {
      logs += chunk.toString();
      callback();
    },
  });
  const app = appWith(seededStore(), { localSecretVault: vault, logger: { level: 'info', stream } });
  const secret = 'distinctive-local-password';

  const saved = await send(app, 'PUT', '/api/vault/secrets/crm-reader', { value: secret });
  assert.equal(saved.statusCode, 200);
  assert.deepEqual(bodyOf(saved), {
    name: 'crm-reader',
    reference: 'keyvault://maryam-local/crm-reader',
  });
  assert.equal(JSON.stringify(bodyOf(saved)).includes(secret), false);

  const listed = await get(app, '/api/vault/secrets');
  assert.deepEqual(listed.json(), [{
    name: 'crm-reader',
    reference: 'keyvault://maryam-local/crm-reader',
  }]);
  assert.equal(listed.body.includes(secret), false);
  assert.equal(logs.includes(secret), false);
});

test('deletion is refused while a saved connection references the secret', async () => {
  const store = seededStore();
  const vault = fakeVault();
  store.connections.set(4, {
    ...store.connections.get(3)!,
    connectionId: 4,
    connectionName: 'acme-crm',
    credentialRef: localSecretReference('crm-reader'),
  });
  const app = appWith(store, { localSecretVault: vault });

  const response = await send(app, 'DELETE', '/api/vault/secrets/crm-reader');
  assert.equal(response.statusCode, 409);
  assert.deepEqual(bodyOf(response).connections, [{ connectionId: 4, connectionName: 'acme-crm' }]);
  assert.deepEqual(vault.deletes, []);
});

test('deletion removes an unused secret and returns not-found for a missing one', async () => {
  const vault = fakeVault();
  await vault.save('unused-secret', 'not-returned');
  const app = appWith(seededStore(), { localSecretVault: vault });

  const deleted = await send(app, 'DELETE', '/api/vault/secrets/unused-secret');
  assert.equal(deleted.statusCode, 200);
  assert.deepEqual(bodyOf(deleted), { ok: true });
  assert.equal(vault.values.has('unused-secret'), false);

  const missing = await send(app, 'DELETE', '/api/vault/secrets/missing');
  assert.equal(missing.statusCode, 404);
});

test('vault failures are explicit and do not expose values', async () => {
  const vault: LocalSecretVault = {
    async list() {
      throw new VaultUnavailableError('The local vault bridge is unavailable.');
    },
    async save(_name, _value) {
      throw new VaultUnavailableError('The local vault bridge is unavailable.');
    },
    async resolve() {
      return undefined;
    },
    async delete() {
      throw new VaultUnavailableError('The local vault bridge is unavailable.');
    },
  };
  const app = appWith(seededStore(), { localSecretVault: vault });
  const secret = 'do-not-return-this';

  const response = await send(app, 'PUT', '/api/vault/secrets/crm-reader', { value: secret } as Payload);
  assert.equal(response.statusCode, 503);
  assert.deepEqual(bodyOf(response), { error: 'The local vault bridge is unavailable.' });
  assert.equal(response.body.includes(secret), false);
});
