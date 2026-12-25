import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createBackendClient } from './backend-client.ts';
import { REQUEST_FAILED_MESSAGE } from './api-error.ts';

interface RecordedRequest {
  url: string;
  method: string;
  headers: Record<string, string>;
  body: string | undefined;
  signal: AbortSignal | null;
}

function fakeFetch(status: number, body: unknown, extraHeaders: Record<string, string> = {}) {
  const calls: RecordedRequest[] = [];
  const impl: typeof fetch = async (input, init) => {
    const headers: Record<string, string> = {};
    for (const [name, value] of Object.entries((init?.headers ?? {}) as Record<string, string>)) {
      headers[name.toLowerCase()] = value;
    }
    calls.push({
      url: String(input),
      method: init?.method ?? 'GET',
      headers,
      body: typeof init?.body === 'string' ? init.body : undefined,
      signal: init?.signal ?? null,
    });
    return new Response(body === undefined ? '' : JSON.stringify(body), { status, headers: extraHeaders });
  };
  return { calls, fetchImpl: impl };
}

test('a list request goes to the backend with only the session cookie', async () => {
  const fake = fakeFetch(200, [{ clientId: 1, clientCode: 'acme', displayName: 'Acme' }]);
  const client = createBackendClient('http://backend:3000/', 'theme=dark; maryam_session=abc', fake.fetchImpl);
  const result = await client.listClients();
  assert.deepEqual(result, { ok: true, value: [{ clientId: 1, clientCode: 'acme', displayName: 'Acme' }] });
  assert.equal(fake.calls[0].url, 'http://backend:3000/api/clients');
  assert.equal(fake.calls[0].method, 'GET');
  assert.equal(fake.calls[0].headers.cookie, 'maryam_session=abc');
  assert.equal(fake.calls[0].headers['content-type'], undefined);
});

test('a create sends JSON and returns the stored record', async () => {
  const created = { clientId: 7, clientCode: 'globex', displayName: 'Globex' };
  const fake = fakeFetch(201, created);
  const client = createBackendClient('http://backend:3000', 'maryam_session=abc', fake.fetchImpl);
  const result = await client.createClient({ clientCode: 'globex', displayName: 'Globex' });
  assert.deepEqual(result, { ok: true, value: created });
  assert.equal(fake.calls[0].method, 'POST');
  assert.equal(fake.calls[0].headers['content-type'], 'application/json');
  assert.deepEqual(JSON.parse(fake.calls[0].body ?? 'null'), { clientCode: 'globex', displayName: 'Globex' });
});

test('record paths carry the identifier for each kind of record', async () => {
  const fake = fakeFetch(200, { ok: true });
  const client = createBackendClient('http://backend:3000', 'maryam_session=abc', fake.fetchImpl);
  await client.getClient(4);
  await client.updateServer(4, { serverName: 'sql-acme-02' });
  await client.deleteClientDatabase(9);
  await client.getConnection(12);
  await client.updateEnvironment('QA', { environmentName: 'Quality', sortOrder: 2 });
  assert.deepEqual(
    fake.calls.map((call) => `${call.method} ${call.url}`),
    [
      'GET http://backend:3000/api/clients/4',
      'PUT http://backend:3000/api/servers/4',
      'DELETE http://backend:3000/api/client-databases/9',
      'GET http://backend:3000/api/connections/12',
      'PUT http://backend:3000/api/environments/QA',
    ],
  );
});

test('a backend error becomes the message and code for the form', async () => {
  const fake = fakeFetch(400, { error: "Client code 'acme' is already in use.", code: '51001' });
  const client = createBackendClient('http://backend:3000', 'maryam_session=abc', fake.fetchImpl);
  assert.deepEqual(await client.createClient({ clientCode: 'acme', displayName: 'Acme' }), {
    ok: false,
    error: { status: 400, message: "Client code 'acme' is already in use.", code: '51001' },
  });
});

test('an unreachable backend is reported without throwing', async () => {
  const unreachable: typeof fetch = async () => {
    throw new TypeError('fetch failed');
  };
  const client = createBackendClient('http://backend:3000', 'maryam_session=abc', unreachable);
  assert.deepEqual(await client.listEnvironments(), {
    ok: false,
    error: { status: 0, message: REQUEST_FAILED_MESSAGE },
  });
});

test('login does not forward an old cookie and returns the cookie headers to relay', async () => {
  const fake = fakeFetch(
    200,
    { userId: 1, username: 'alice' },
    {
      'set-cookie':
        'maryam_session=token; Max-Age=28800; Path=/; Expires=Sun, 20 Dec 2026 12:00:00 GMT; HttpOnly; SameSite=Lax',
    },
  );
  const client = createBackendClient('http://backend:3000', 'maryam_session=old', fake.fetchImpl);
  const result = await client.login('alice', 'a long enough password');
  assert.equal(fake.calls[0].url, 'http://backend:3000/api/auth/login');
  assert.equal(fake.calls[0].method, 'POST');
  assert.equal(fake.calls[0].headers.cookie, undefined);
  assert.deepEqual(JSON.parse(fake.calls[0].body ?? 'null'), { username: 'alice', password: 'a long enough password' });
  assert.equal(result.ok, true);
  if (!result.ok) return;
  assert.deepEqual(result.value.user, { userId: 1, username: 'alice' });
  assert.equal(result.value.setCookies.length, 1);
  assert.match(result.value.setCookies[0], /^maryam_session=token;/);
});

test('a failed login returns the generic message from the backend', async () => {
  const fake = fakeFetch(401, { error: 'Invalid username or password.' });
  const client = createBackendClient('http://backend:3000', undefined, fake.fetchImpl);
  assert.deepEqual(await client.login('alice', 'wrong'), {
    ok: false,
    error: { status: 401, message: 'Invalid username or password.' },
  });
});

test('signing out with an expired session still counts as signed out', async () => {
  const fake = fakeFetch(401, { error: 'Authentication required.' });
  const client = createBackendClient('http://backend:3000', 'maryam_session=old', fake.fetchImpl);
  assert.deepEqual(await client.logout(), { ok: true, value: { setCookies: [] } });
});

test('signing out relays the cookie the backend clears', async () => {
  const fake = fakeFetch(200, { ok: true }, { 'set-cookie': 'maryam_session=; Max-Age=0; Path=/; HttpOnly; SameSite=Lax' });
  const client = createBackendClient('http://backend:3000', 'maryam_session=abc', fake.fetchImpl);
  const result = await client.logout();
  assert.equal(result.ok, true);
  if (!result.ok) return;
  assert.deepEqual(result.value.setCookies, ['maryam_session=; Max-Age=0; Path=/; HttpOnly; SameSite=Lax']);
  assert.equal(fake.calls[0].headers.cookie, 'maryam_session=abc');
});

test('me reports the signed-in user or the 401', async () => {
  const signedIn = fakeFetch(200, { userId: 2, username: 'alice' });
  const client = createBackendClient('http://backend:3000', 'maryam_session=abc', signedIn.fetchImpl);
  assert.deepEqual(await client.me(), { ok: true, value: { userId: 2, username: 'alice' } });

  const anonymous = fakeFetch(401, { error: 'Authentication required.' });
  const other = createBackendClient('http://backend:3000', undefined, anonymous.fetchImpl);
  const result = await other.me();
  assert.equal(result.ok, false);
  if (result.ok) return;
  assert.equal(result.error.status, 401);
  assert.equal(anonymous.calls[0].headers.cookie, undefined);
});

test('connection tests post the values and the credential once, with a longer time limit', async () => {
  const outcome = { succeeded: false, category: 'LoginFailed', message: 'The server refused the login.' };
  const fake = fakeFetch(200, { outcome, testedTs: '2026-12-21T10:00:00.000Z' });
  const client = createBackendClient('http://backend:3000', 'maryam_session=abc', fake.fetchImpl);
  const input = {
    clientCode: 'acme',
    connectionName: 'crm',
    databaseEngine: 'SQL Server',
    serverName: 'sqlserver',
    port: null,
    databaseName: null,
    authenticationMethod: 'Secret',
    loginName: 'sa',
    credentialRef: 'env://SA',
    requiresEncryption: true,
    allowUntrustedCertificate: true,
  };
  const unsaved = await client.testUnsavedConnection(input, { password: 'Pa55word!' });
  assert.deepEqual(unsaved, { ok: true, value: { outcome, testedTs: '2026-12-21T10:00:00.000Z' } });
  assert.equal(fake.calls[0].url, 'http://backend:3000/api/connections/test');
  assert.equal(fake.calls[0].method, 'POST');
  assert.deepEqual(JSON.parse(fake.calls[0].body ?? 'null'), { ...input, password: 'Pa55word!' });

  await client.testSavedConnection(12, { domain: 'CORP', windowsUserName: 'alice', password: 'x' });
  assert.equal(fake.calls[1].url, 'http://backend:3000/api/connections/12/test');
  assert.deepEqual(JSON.parse(fake.calls[1].body ?? 'null'), { domain: 'CORP', windowsUserName: 'alice', password: 'x' });
});

test('schema source, discovery and sync methods forward session and request data without retaining credentials', async () => {
  const fake = fakeFetch(200, {});
  const client = createBackendClient('http://backend:3000', 'maryam_session=abc', fake.fetchImpl);
  const credentials = { domain: 'CORP', windowsUserName: 'alice', password: 'transient-pass' };
  const syncInput = {
    connectionFingerprint: 'fingerprint',
    databaseName: 'CRM',
    sourceId: 12,
    tables: [{ schemaName: 'sales', tableName: 'Orders', landingScope: 'ENVIRONMENT' as const }],
    ...credentials,
  };

  await client.listConnectionSources(12);
  await client.discoverConnectionSchema(12, credentials);
  await client.syncConnectionSchema(12, syncInput);

  assert.deepEqual(
    fake.calls.map(({ url, method, headers }) => ({ url, method, cookie: headers.cookie })),
    [
      { url: 'http://backend:3000/api/connections/12/sources', method: 'GET', cookie: 'maryam_session=abc' },
      { url: 'http://backend:3000/api/connections/12/schema', method: 'POST', cookie: 'maryam_session=abc' },
      { url: 'http://backend:3000/api/connections/12/schema/sync', method: 'POST', cookie: 'maryam_session=abc' },
    ],
  );
  assert.equal(fake.calls[0]?.body, undefined);
  assert.deepEqual(JSON.parse(fake.calls[1]?.body ?? 'null'), credentials);
  assert.deepEqual(JSON.parse(fake.calls[2]?.body ?? 'null'), syncInput);
  assert.equal(fake.calls[1]?.headers['content-type'], 'application/json');
  assert.equal(fake.calls[2]?.headers['content-type'], 'application/json');
  assert.equal(JSON.stringify(fake.calls[1]?.body).includes('fingerprint'), false, 'discovery does not reuse sync state');
});

test('schema discovery and synchronization requests use bounded extended timeouts', async () => {
  const fake = fakeFetch(200, {});
  const client = createBackendClient('http://backend:3000', 'maryam_session=abc', fake.fetchImpl);
  const originalTimeout = AbortSignal.timeout;
  const timeoutValues: number[] = [];
  AbortSignal.timeout = (milliseconds) => {
    timeoutValues.push(milliseconds);
    return originalTimeout(milliseconds);
  };

  try {
    await client.discoverConnectionSchema(12, { password: 'secret' });
    await client.syncConnectionSchema(12, {
      connectionFingerprint: 'fingerprint',
      databaseName: 'CRM',
      newSourceName: 'CRM Source',
      tables: [{ schemaName: 'sales', tableName: 'Orders', landingScope: 'COMMON' }],
      password: 'secret',
    });
  } finally {
    AbortSignal.timeout = originalTimeout;
  }

  assert.deepEqual(timeoutValues, [35_000, 45_000]);
  assert.ok(fake.calls.every((call) => call.signal instanceof AbortSignal));
});

test('vault methods list metadata, save values once and delete an encoded name', async () => {
  const metadata = { name: 'crm-reader', reference: 'keyvault://maryam-local/crm-reader' };
  const list = fakeFetch(200, [metadata]);
  const save = fakeFetch(200, metadata);
  const remove = fakeFetch(200, { ok: true });
  const client = createBackendClient('http://backend:3000', 'maryam_session=abc', list.fetchImpl);
  assert.deepEqual(await client.listVaultSecrets(), { ok: true, value: [metadata] });

  const saveClient = createBackendClient('http://backend:3000', 'maryam_session=abc', save.fetchImpl);
  assert.deepEqual(await saveClient.saveVaultSecret('crm-reader', 'vault-only-value'), { ok: true, value: metadata });

  const deleteClient = createBackendClient('http://backend:3000', 'maryam_session=abc', remove.fetchImpl);
  assert.deepEqual(await deleteClient.deleteVaultSecret('crm reader'), { ok: true, value: { ok: true } });
  assert.deepEqual(
    [list, save, remove].map(({ calls }) => calls[0]).map(({ url, method, headers }) => ({ url, method, cookie: headers.cookie })),
    [
      { url: 'http://backend:3000/api/vault/secrets', method: 'GET', cookie: 'maryam_session=abc' },
      { url: 'http://backend:3000/api/vault/secrets/crm-reader', method: 'PUT', cookie: 'maryam_session=abc' },
      { url: 'http://backend:3000/api/vault/secrets/crm%20reader', method: 'DELETE', cookie: 'maryam_session=abc' },
    ],
  );
  assert.deepEqual(JSON.parse(save.calls[0]?.body ?? 'null'), { value: 'vault-only-value' });
  assert.equal(list.calls[0]?.body, undefined);
  assert.equal(remove.calls[0]?.body, undefined);
});
