import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createCredentialStore, InvalidSecretError, localSecretReference, MAX_SECRET_BYTES } from './credential-store.js';

function fakeStore() {
  const values = new Map();
  const store = createCredentialStore({
    entryFor: (name) => ({
      setPassword(value) {
        values.set(name, value);
      },
      getPassword() {
        return values.get(name) ?? null;
      },
      deletePassword() {
        return values.delete(name);
      },
    }),
    enumerate: () => [...values].map(([account, password]) => ({ account, password })),
  });
  return { store, values };
}

test('stores, replaces, lists without values, resolves and deletes entries', () => {
  const { store, values } = fakeStore();
  assert.deepEqual(store.save('crm-reader', 'first-password'), {
    name: 'crm-reader',
    reference: 'keyvault://maryam-local/crm-reader',
  });
  store.save('crm-reader', 'replacement-password');
  assert.equal(store.resolve('crm-reader'), 'replacement-password');
  assert.deepEqual(store.list(), [{ name: 'crm-reader', reference: localSecretReference('crm-reader') }]);
  assert.equal(JSON.stringify(store.list()).includes('replacement-password'), false);
  assert.equal(values.size, 1);
  assert.equal(store.delete('crm-reader'), true);
  assert.equal(store.resolve('crm-reader'), undefined);
  assert.equal(store.delete('crm-reader'), false);
});

test('rejects invalid names, empty values and values beyond the Windows credential limit', () => {
  const { store } = fakeStore();
  assert.throws(() => store.save('../escape', 'password'), InvalidSecretError);
  assert.throws(() => store.save('valid-name', ''), InvalidSecretError);
  assert.throws(() => store.save('valid-name', 'x'.repeat(MAX_SECRET_BYTES + 1)), InvalidSecretError);
});

test('reports native credential-store failures to callers', () => {
  const store = createCredentialStore({
    entryFor: () => ({
      setPassword() {
        throw new Error('native store unavailable');
      },
      getPassword() {
        throw new Error('native store unavailable');
      },
      deletePassword() {
        throw new Error('native store unavailable');
      },
    }),
    enumerate: () => {
      throw new Error('native store unavailable');
    },
  });
  assert.throws(() => store.list(), /native store unavailable/);
  assert.throws(() => store.save('valid-name', 'value'), /native store unavailable/);
  assert.throws(() => store.resolve('valid-name'), /native store unavailable/);
  assert.throws(() => store.delete('valid-name'), /native store unavailable/);
});
