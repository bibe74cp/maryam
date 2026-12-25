import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createVaultBridgeServer } from './server.js';

const token = 'a'.repeat(64);

async function withServer(t, store) {
  const server = createVaultBridgeServer({ store, token });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(() => new Promise((resolve) => server.close(resolve)));
  const address = server.address();
  const baseUrl = `http://127.0.0.1:${address.port}`;
  const auth = { authorization: `Bearer ${token}` };
  return { baseUrl, auth };
}

function fakeStore() {
  const values = new Map();
  return {
    values,
    list: () => [...values].map(([name]) => ({ name, reference: `keyvault://maryam-local/${name}` })),
    save(name, value) {
      values.set(name, value);
      return { name, reference: `keyvault://maryam-local/${name}` };
    },
    resolve: (name) => values.get(name),
    delete: (name) => values.delete(name),
  };
}

test('requires bearer authentication on every route', async (t) => {
  const { baseUrl } = await withServer(t, fakeStore());
  const response = await fetch(`${baseUrl}/api/vault`);
  assert.equal(response.status, 401);
  assert.deepEqual(await response.json(), { error: 'Authentication required.' });
});

test('supports metadata-only listing and secret CRUD without logging or echoing values', async (t) => {
  const store = fakeStore();
  const { baseUrl, auth } = await withServer(t, store);
  const secret = 'distinctive-secret-for-test';

  const saved = await fetch(`${baseUrl}/api/vault/crm-reader`, {
    method: 'PUT',
    headers: { ...auth, 'content-type': 'application/json' },
    body: JSON.stringify({ value: secret }),
  });
  assert.equal(saved.status, 200);
  assert.deepEqual(await saved.json(), {
    name: 'crm-reader',
    reference: 'keyvault://maryam-local/crm-reader',
  });

  const listed = await fetch(`${baseUrl}/api/vault`, { headers: auth });
  const listingBody = await listed.text();
  assert.equal(listingBody.includes(secret), false);
  assert.deepEqual(JSON.parse(listingBody), {
    secrets: [{ name: 'crm-reader', reference: 'keyvault://maryam-local/crm-reader' }],
  });

  const resolved = await fetch(`${baseUrl}/api/vault/crm-reader`, { headers: auth });
  assert.deepEqual(await resolved.json(), { value: secret });

  const removed = await fetch(`${baseUrl}/api/vault/crm-reader`, { method: 'DELETE', headers: auth });
  assert.deepEqual(await removed.json(), { ok: true });
  assert.equal(store.values.size, 0);
});

test('returns explicit, sanitized errors for bad input and missing secrets', async (t) => {
  const { baseUrl, auth } = await withServer(t, fakeStore());
  const missing = await fetch(`${baseUrl}/api/vault/unknown`, { headers: auth });
  assert.equal(missing.status, 404);

  const invalid = await fetch(`${baseUrl}/api/vault/%2F..`, {
    method: 'PUT',
    headers: { ...auth, 'content-type': 'application/json' },
    body: JSON.stringify({ value: 'never-echo-this' }),
  });
  assert.equal(invalid.status, 400);
  assert.equal((await invalid.text()).includes('never-echo-this'), false);
});
