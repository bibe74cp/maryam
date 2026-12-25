import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { Writable } from 'node:stream';
import { test } from 'node:test';
import { createVaultBridgeServer } from '../../../tools/vault-bridge/src/server.js';
import { createVaultBridgeClient } from './vault-bridge-client.js';
import type { ConnectionTester } from './connection-test/tester.js';
import { appWith, bodyOf, get, seededStore, send } from './testing/fake-configuration-store.js';
import { localSecretReference } from './local-secret-vault.js';

test('configured bridge supports secret create, select, test, and delete without returning the value', async () => {
  const token = randomBytes(32).toString('hex');
  const values = new Map<string, string>();
  const bridgeStore = {
    list: () => [...values.keys()].sort().map((name) => ({ name, reference: localSecretReference(name) })),
    save: (name: string, value: string) => {
      values.set(name, value);
      return { name, reference: localSecretReference(name) };
    },
    resolve: (name: string) => values.get(name),
    delete: (name: string) => values.delete(name),
  };
  const bridge = createVaultBridgeServer({ store: bridgeStore, token });
  await new Promise<void>((resolve, reject) => {
    bridge.once('error', reject);
    bridge.listen(0, '127.0.0.1', resolve);
  });
  const address = bridge.address();
  assert.ok(address && typeof address === 'object');

  const secretName = 'bridge-e2e';
  const secretValue = 'only-in-windows-credential-store';
  const reference = localSecretReference(secretName);
  const store = seededStore();
  const connection = store.connections.get(3);
  assert.ok(connection);
  const usedPasswords: string[] = [];
  const tester: ConnectionTester = async (_target, credential) => {
    if (credential?.kind === 'password') usedPasswords.push(credential.password);
    return {
      succeeded: false,
      category: 'Other',
      message: `test adapter echoed ${credential?.kind === 'password' ? credential.password : ''}`,
    };
  };
  const logLines: string[] = [];
  const stream = new Writable({
    write(chunk, _encoding, callback) {
      logLines.push(String(chunk));
      callback();
    },
  });
  const app = appWith(store, {
    connectionTester: tester,
    localSecretVault: createVaultBridgeClient({
      baseUrl: `http://127.0.0.1:${address.port}`,
      token,
    }),
    logger: { level: 'info', stream },
  });

  try {
    const saved = await send(app, 'PUT', `/api/vault/secrets/${secretName}`, { value: secretValue });
    assert.equal(saved.statusCode, 200);
    assert.deepEqual(bodyOf(saved), { name: secretName, reference });

    const listed = await get(app, '/api/vault/secrets');
    assert.deepEqual(bodyOf(listed), [{ name: secretName, reference }]);

    const selected = await send(app, 'PUT', '/api/connections/3', {
      connectionName: connection.connectionName,
      databaseEngine: connection.databaseEngine,
      serverName: connection.serverName,
      port: connection.port,
      databaseName: connection.databaseName,
      authenticationMethod: connection.authenticationMethod,
      loginName: connection.loginName,
      credentialRef: reference,
      requiresEncryption: connection.requiresEncryption,
      allowUntrustedCertificate: connection.allowUntrustedCertificate,
    });
    assert.equal(selected.statusCode, 200);
    assert.equal(bodyOf(selected).credentialRef, reference);

    const tested = await send(app, 'POST', '/api/connections/3/test', {});
    assert.equal(tested.statusCode, 200);
    assert.deepEqual(usedPasswords, [secretValue]);
    for (const response of [saved, listed, selected, tested]) {
      assert.equal(response.body.includes(secretValue), false);
    }

    const refused = await send(app, 'DELETE', `/api/vault/secrets/${secretName}`);
    assert.equal(refused.statusCode, 409);
    assert.deepEqual(bodyOf(refused).connections, [{ connectionId: 3, connectionName: connection.connectionName }]);

    const removedConnection = await send(app, 'DELETE', '/api/connections/3');
    assert.equal(removedConnection.statusCode, 200);
    const deleted = await send(app, 'DELETE', `/api/vault/secrets/${secretName}`);
    assert.equal(deleted.statusCode, 200);
    assert.deepEqual(bodyOf(deleted), { ok: true });
    assert.equal(values.has(secretName), false);
    assert.equal(logLines.join('\n').includes(secretValue), false);
  } finally {
    await app.close();
    await new Promise<void>((resolve, reject) => {
      bridge.close((error?: Error) => (error ? reject(error) : resolve()));
    });
  }
});
