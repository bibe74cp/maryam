import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { test } from 'node:test';
import { createCredentialStore } from './credential-store.js';

test('Windows Credential Manager persists and removes a disposable entry', { skip: process.platform !== 'win32' || process.env.VAULT_BRIDGE_NATIVE_TESTS !== '1' }, () => {
  const store = createCredentialStore();
  const name = `test-${randomBytes(8).toString('hex')}`;
  const value = `temporary-${randomBytes(16).toString('hex')}`;
  try {
    store.save(name, value);
    assert.equal(store.resolve(name), value);
    assert.ok(store.list().some((entry) => entry.name === name));
    store.save(name, `${value}-replaced`);
    assert.equal(store.resolve(name), `${value}-replaced`);
  } finally {
    store.delete(name);
  }
  assert.equal(store.resolve(name), undefined);
});
