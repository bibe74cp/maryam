import assert from 'node:assert/strict';
import { Writable } from 'node:stream';
import { test } from 'node:test';
import { AUTHENTICATION_REQUIRED_MESSAGE } from './auth.js';
import type { ConfigurationStore } from './configuration.js';
import { appWith, bodyOf, get, seededStore, send, sessionCookie, sqlError } from './testing/fake-configuration-store.js';

test('every configuration route requires a session', async () => {
  // The proxy throws as soon as a route touches the store, so a route reached without a session fails loudly.
  const untouchedStore = new Proxy({} as ConfigurationStore, {
    get() {
      throw new Error('the store must not be called without a session');
    },
  });
  const app = appWith(untouchedStore);
  const routes: Array<['GET' | 'POST' | 'PUT' | 'DELETE', string]> = [
    ['GET', '/api/clients'],
    ['POST', '/api/clients'],
    ['GET', '/api/clients/1'],
    ['PUT', '/api/clients/1'],
    ['DELETE', '/api/clients/1'],
    ['GET', '/api/servers'],
    ['POST', '/api/servers'],
    ['GET', '/api/servers/1'],
    ['PUT', '/api/servers/1'],
    ['DELETE', '/api/servers/1'],
    ['GET', '/api/client-databases'],
    ['POST', '/api/client-databases'],
    ['GET', '/api/client-databases/2'],
    ['PUT', '/api/client-databases/2'],
    ['DELETE', '/api/client-databases/2'],
    ['GET', '/api/connections'],
    ['POST', '/api/connections'],
    ['GET', '/api/connections/3'],
    ['PUT', '/api/connections/3'],
    ['DELETE', '/api/connections/3'],
    ['GET', '/api/environments'],
    ['GET', '/api/environments/DEV'],
    ['PUT', '/api/environments/DEV'],
    ['POST', '/api/environments'],
    ['DELETE', '/api/environments'],
    ['POST', '/api/environments/DEV'],
    ['DELETE', '/api/environments/DEV'],
  ];
  for (const [method, url] of routes) {
    const response = await app.inject({ method, url, payload: method === 'GET' || method === 'DELETE' ? undefined : {} });
    assert.equal(response.statusCode, 401, `${method} ${url}`);
    assert.deepEqual(response.json(), { error: AUTHENTICATION_REQUIRED_MESSAGE }, `${method} ${url}`);
  }
});

test('clients are listed, read, created, changed and deleted', async () => {
  const store = seededStore();
  const app = appWith(store);

  const listed = await get(app, '/api/clients');
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(listed.json(), [{ clientId: 1, clientCode: 'acme', displayName: 'Acme Corporation' }]);

  const viewed = await get(app, '/api/clients/1');
  assert.equal(viewed.statusCode, 200);
  assert.deepEqual(viewed.json(), { clientId: 1, clientCode: 'acme', displayName: 'Acme Corporation' });

  const created = await send(app, 'POST', '/api/clients', { clientCode: 'globex', displayName: 'Globex' });
  assert.equal(created.statusCode, 201);
  assert.deepEqual(created.json(), { clientId: 100, clientCode: 'globex', displayName: 'Globex' });
  assert.deepEqual(await store.getClient(100), { clientId: 100, clientCode: 'globex', displayName: 'Globex' });

  const updated = await send(app, 'PUT', '/api/clients/100', { clientCode: 'globex', displayName: 'Globex International' });
  assert.equal(updated.statusCode, 200);
  assert.deepEqual(updated.json(), { clientId: 100, clientCode: 'globex', displayName: 'Globex International' });

  const removed = await send(app, 'DELETE', '/api/clients/100');
  assert.equal(removed.statusCode, 200);
  assert.deepEqual(removed.json(), { ok: true });
  assert.equal(await store.getClient(100), undefined);
});

test('a missing or malformed client id is a 404 with the procedure wording', async () => {
  const app = appWith(seededStore());
  for (const id of ['999', 'abc', '0', '-1']) {
    const response = await get(app, `/api/clients/${id}`);
    assert.equal(response.statusCode, 404, id);
    assert.deepEqual(response.json(), { error: `Client '${id}' does not exist.`, code: '51901' }, id);
  }
  const changed = await send(app, 'PUT', '/api/clients/abc', { clientCode: 'acme', displayName: 'Acme' });
  assert.equal(changed.statusCode, 404);
  const removed = await send(app, 'DELETE', '/api/clients/abc');
  assert.equal(removed.statusCode, 404);
  assert.deepEqual(removed.json(), { error: "Client 'abc' does not exist.", code: '51901' });
});

test('a client that breaks a rule is a 400 carrying the procedure message and code', async () => {
  const app = appWith(seededStore());

  const duplicate = await send(app, 'POST', '/api/clients', { clientCode: 'acme', displayName: 'Another Acme' });
  assert.equal(duplicate.statusCode, 400);
  assert.deepEqual(duplicate.json(), { error: "Client code 'acme' is already in use.", code: '51001' });

  const badCode = await send(app, 'POST', '/api/clients', { clientCode: 'bad code!', displayName: 'Bad' });
  assert.equal(badCode.statusCode, 400);
  assert.equal(bodyOf(badCode).code, '51002');
  assert.match(String(bodyOf(badCode).error), /not valid/);

  const blankName = await send(app, 'POST', '/api/clients', { clientCode: 'new_client' });
  assert.equal(blankName.statusCode, 400);
  assert.equal(bodyOf(blankName).code, '51003');

  const badUpdate = await send(app, 'PUT', '/api/clients/1', { clientCode: 'acme', displayName: '  ' });
  assert.equal(badUpdate.statusCode, 400);
  assert.equal(bodyOf(badUpdate).code, '51003');
});

test('a client still referenced by its server cannot be deleted', async () => {
  const app = appWith(seededStore());
  const response = await send(app, 'DELETE', '/api/clients/1');
  assert.equal(response.statusCode, 400);
  const body = bodyOf(response);
  assert.equal(body.code, '51060');
  assert.match(String(body.error), /still has server 'sql-acme-01'/);
});

test('servers are listed, read, created, changed and deleted by client id', async () => {
  const store = seededStore();
  store.clients.set(4, { clientId: 4, clientCode: 'globex', displayName: 'Globex' });
  const app = appWith(store);

  const listed = await get(app, '/api/servers');
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(listed.json(), [{ clientId: 1, clientCode: 'acme', serverName: 'sql-acme-01' }]);

  const viewed = await get(app, '/api/servers/1');
  assert.equal(viewed.statusCode, 200);
  assert.deepEqual(viewed.json(), { clientId: 1, clientCode: 'acme', serverName: 'sql-acme-01' });

  const created = await send(app, 'POST', '/api/servers', { clientCode: 'globex', serverName: 'sql-globex-01' });
  assert.equal(created.statusCode, 201);
  assert.deepEqual(created.json(), { clientId: 4, clientCode: 'globex', serverName: 'sql-globex-01' });

  const updated = await send(app, 'PUT', '/api/servers/4', { serverName: 'sql-globex-02' });
  assert.equal(updated.statusCode, 200);
  assert.deepEqual(updated.json(), { clientId: 4, clientCode: 'globex', serverName: 'sql-globex-02' });

  const removed = await send(app, 'DELETE', '/api/servers/4');
  assert.equal(removed.statusCode, 200);
  assert.deepEqual(removed.json(), { ok: true });
  assert.equal(await store.getServer(4), undefined);
});

test('server routes answer 404 for a missing server and 400 for a broken rule', async () => {
  const app = appWith(seededStore());

  for (const [method, id] of [
    ['GET', '999'],
    ['GET', 'abc'],
    ['PUT', '999'],
    ['DELETE', '999'],
  ] as const) {
    const response = method === 'GET' ? await get(app, `/api/servers/${id}`) : await send(app, method, `/api/servers/${id}`, method === 'PUT' ? { serverName: 'x' } : undefined);
    assert.equal(response.statusCode, 404, `${method} ${id}`);
    assert.deepEqual(response.json(), { error: `Server of client '${id}' does not exist.`, code: '51902' }, `${method} ${id}`);
  }

  const unknownClient = await send(app, 'POST', '/api/servers', { clientCode: 'nobody', serverName: 'sql-nobody' });
  assert.equal(unknownClient.statusCode, 400);
  assert.deepEqual(unknownClient.json(), { error: "Client 'nobody' does not exist.", code: '51010' });

  const blank = await send(app, 'POST', '/api/servers', { clientCode: 'acme', serverName: '  ' });
  assert.equal(blank.statusCode, 400);
  assert.equal(bodyOf(blank).code, '51013');

  const secondServer = await send(app, 'POST', '/api/servers', { clientCode: 'acme', serverName: 'sql-acme-02' });
  assert.equal(secondServer.statusCode, 400);
  assert.equal(bodyOf(secondServer).code, '51011');

  const badRename = await send(app, 'PUT', '/api/servers/1', { serverName: '' });
  assert.equal(badRename.statusCode, 400);
  assert.equal(bodyOf(badRename).code, '51013');
});

test('a server with databases cannot be deleted', async () => {
  const app = appWith(seededStore());
  const response = await send(app, 'DELETE', '/api/servers/1');
  assert.equal(response.statusCode, 400);
  const body = bodyOf(response);
  assert.equal(body.code, '51061');
  assert.match(String(body.error), /still has databases 'AcmeWarehouse'/);
});

test('client databases are listed, read, created, changed and deleted', async () => {
  const store = seededStore();
  const app = appWith(store);

  const listed = await get(app, '/api/client-databases');
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(listed.json(), [
    {
      databaseId: 2,
      clientId: 1,
      clientCode: 'acme',
      databaseName: 'AcmeWarehouse',
      databaseRole: 'WAREHOUSE',
      environmentCode: 'DEV',
    },
  ]);

  const viewed = await get(app, '/api/client-databases/2');
  assert.equal(viewed.statusCode, 200);
  assert.equal(bodyOf(viewed).databaseName, 'AcmeWarehouse');

  const created = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'acme',
    databaseName: 'AcmeLanding',
    databaseRole: 'COMMON_LANDING',
    environmentCode: null,
  });
  assert.equal(created.statusCode, 201);
  assert.deepEqual(created.json(), {
    databaseId: 100,
    clientId: 1,
    clientCode: 'acme',
    databaseName: 'AcmeLanding',
    databaseRole: 'COMMON_LANDING',
    environmentCode: null,
  });

  const updated = await send(app, 'PUT', '/api/client-databases/100', {
    databaseName: 'AcmeLanding',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'QA',
  });
  assert.equal(updated.statusCode, 200);
  assert.deepEqual(updated.json(), {
    databaseId: 100,
    clientId: 1,
    clientCode: 'acme',
    databaseName: 'AcmeLanding',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'QA',
  });

  const removed = await send(app, 'DELETE', '/api/client-databases/100');
  assert.equal(removed.statusCode, 200);
  assert.deepEqual(removed.json(), { ok: true });
  assert.equal(await store.getClientDatabase(100), undefined);
});

test('client database routes answer 404 for a missing record and 400 for a broken rule', async () => {
  const app = appWith(seededStore());

  const missing = await get(app, '/api/client-databases/999');
  assert.equal(missing.statusCode, 404);
  assert.deepEqual(missing.json(), { error: "Database '999' does not exist.", code: '51903' });

  const missingUpdate = await send(app, 'PUT', '/api/client-databases/999', {
    databaseName: 'X',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'DEV',
  });
  assert.equal(missingUpdate.statusCode, 404);
  assert.deepEqual(missingUpdate.json(), { error: "Database '999' does not exist.", code: '51903' });

  const missingDelete = await send(app, 'DELETE', '/api/client-databases/999');
  assert.equal(missingDelete.statusCode, 404);
  assert.equal(bodyOf(missingDelete).code, '51903');

  const badRole = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'acme',
    databaseName: 'AcmeReporting',
    databaseRole: 'REPORTING',
  });
  assert.equal(badRole.statusCode, 400);
  assert.deepEqual(badRole.json(), {
    error: "Database role 'REPORTING' is unknown. Use WAREHOUSE or COMMON_LANDING.",
    code: '51032',
  });

  const unknownEnvironment = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'acme',
    databaseName: 'AcmeReporting',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'TEST',
  });
  assert.equal(unknownEnvironment.statusCode, 400);
  assert.equal(bodyOf(unknownEnvironment).code, '51033');

  const landingWithEnvironment = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'acme',
    databaseName: 'AcmeLanding',
    databaseRole: 'COMMON_LANDING',
    environmentCode: 'DEV',
  });
  assert.equal(landingWithEnvironment.statusCode, 400);
  assert.equal(bodyOf(landingWithEnvironment).code, '51034');

  const duplicateWarehouse = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'acme',
    databaseName: 'AnotherWarehouse',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'DEV',
  });
  assert.equal(duplicateWarehouse.statusCode, 400);
  assert.equal(bodyOf(duplicateWarehouse).code, '51035');

  const unknownClient = await send(app, 'POST', '/api/client-databases', {
    clientCode: 'nobody',
    databaseName: 'X',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'DEV',
  });
  assert.equal(unknownClient.statusCode, 400);
  assert.equal(bodyOf(unknownClient).code, '51030');
});

test('connections expose credential presence and save passwords only as ciphertext', async () => {
  const store = seededStore();
  const app = appWith(store);

  const listed = await get(app, '/api/connections');
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(listed.json(), [
    {
      connectionId: 3,
      clientId: 1,
      clientCode: 'acme',
      connectionName: 'acme-warehouse',
      databaseEngine: 'SQL Server',
      serverName: 'sql-acme-01',
      port: null,
      databaseName: 'AcmeWarehouse',
      authenticationMethod: 'Secret',
      loginName: 'maryam_loader',
      hasCredential: false,
      requiresEncryption: true,
      allowUntrustedCertificate: false,
      lastTest: null,
    },
  ]);

  const viewed = await get(app, '/api/connections/3');
  assert.equal(viewed.statusCode, 200);
  assert.equal(bodyOf(viewed).hasCredential, false);
  assert.equal(viewed.body.includes('credentialRef'), false);
  assert.equal(viewed.body.includes('credentialCiphertext'), false);

  // Left out, the engine, port and encryption options take their defaults, and a new connection is untested.
  const created = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-sources',
    serverName: 'sql-acme-01',
    databaseName: null,
    authenticationMethod: 'ManagedIdentity',
  });
  assert.equal(created.statusCode, 201);
  assert.deepEqual(created.json(), {
    connectionId: 100,
    clientId: 1,
    clientCode: 'acme',
    connectionName: 'acme-sources',
    databaseEngine: 'SQL Server',
    serverName: 'sql-acme-01',
    port: null,
    databaseName: null,
    authenticationMethod: 'ManagedIdentity',
    loginName: null,
    hasCredential: false,
    requiresEncryption: true,
    allowUntrustedCertificate: false,
    lastTest: null,
  });

  const updated = await send(app, 'PUT', '/api/connections/100', {
    connectionName: 'acme-sources',
    databaseEngine: 'PostgreSQL',
    serverName: 'pg-acme-01',
    port: '6432',
    databaseName: 'AcmeSources',
    authenticationMethod: 'Secret',
    loginName: 'sources_reader',
    password: 'source-password',
    requiresEncryption: false,
    allowUntrustedCertificate: true,
  });
  assert.equal(updated.statusCode, 200);
  assert.deepEqual(updated.json(), {
    connectionId: 100,
    clientId: 1,
    clientCode: 'acme',
    connectionName: 'acme-sources',
    databaseEngine: 'PostgreSQL',
    serverName: 'pg-acme-01',
    port: 6432,
    databaseName: 'AcmeSources',
    authenticationMethod: 'Secret',
    loginName: 'sources_reader',
    hasCredential: true,
    requiresEncryption: false,
    allowUntrustedCertificate: true,
    lastTest: null,
  });
  assert.equal(updated.body.includes('source-password'), false);
  assert.equal(updated.body.includes('credentialCiphertext'), false);
  assert.equal(store.credentialCiphertexts.has(100), true);

  const removed = await send(app, 'DELETE', '/api/connections/100');
  assert.equal(removed.statusCode, 200);
  assert.deepEqual(removed.json(), { ok: true });
  assert.equal(await store.getConnection(100), undefined);
});

test('a PostgreSQL connection round-trips its engine and saves an encrypted password', async () => {
  const app = appWith(seededStore());
  const created = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-shop',
    databaseEngine: 'PostgreSQL',
    serverName: 'pg-acme-01',
    port: 5432,
    databaseName: 'shop',
    authenticationMethod: 'Secret',
    loginName: 'shop_reader',
    password: 'shop-password',
    requiresEncryption: true,
    allowUntrustedCertificate: true,
  });
  assert.equal(created.statusCode, 201);
  const body = bodyOf(created);
  assert.deepEqual(
    [body.databaseEngine, body.port, body.loginName, body.requiresEncryption, body.allowUntrustedCertificate, body.lastTest],
    ['PostgreSQL', 5432, 'shop_reader', true, true, null],
  );

  const viewed = await get(app, `/api/connections/${String(body.connectionId)}`);
  assert.deepEqual(viewed.json(), body);
});

test('the connection rules for engine, method, port and login name answer 400 with the procedure message', async () => {
  const app = appWith(seededStore());
  const base = { clientCode: 'acme', connectionName: 'acme-new', serverName: 'sql-acme-01', authenticationMethod: 'Integrated' };
  const cases: Array<[Record<string, unknown>, string, RegExp]> = [
    [{ ...base, databaseEngine: 'Oracle' }, '51027', /Database engine 'Oracle' is not supported/],
    [{ ...base, databaseEngine: 'PostgreSQL' }, '51028', /Authentication method 'Integrated' is not allowed for database engine 'PostgreSQL'/],
    [{ ...base, port: 0 }, '51029', /Port '0' is not valid/],
    [{ ...base, port: 70000 }, '51029', /Port '70000' is not valid/],
    [{ ...base, port: 'abc' }, '51029', /Port 'abc' is not valid/],
    [{ ...base, authenticationMethod: 'Secret' }, '51080', /Connection 'acme-new' needs a login name/],
    [{ ...base, loginName: 'someone' }, '51080', /Connection 'acme-new' needs a login name/],
  ];
  for (const [payload, code, message] of cases) {
    for (const [method, url, body] of [
      ['POST', '/api/connections', payload],
      ['PUT', '/api/connections/3', { ...payload, connectionName: 'acme-warehouse' }],
    ] as const) {
      const response = await send(app, method, url, body);
      assert.equal(response.statusCode, 400, `${method} ${JSON.stringify(payload)}`);
      assert.equal(bodyOf(response).code, code, `${method} ${JSON.stringify(payload)}`);
      assert.match(String(bodyOf(response).error).replace('acme-warehouse', 'acme-new'), message);
    }
  }
});

test('changing how a tested connection is reached makes it untested, a rename keeps the result', async () => {
  const store = seededStore();
  const app = appWith(store);
  await store.saveConnectionCredentialCiphertext(3, Buffer.from([1, 2, 3]));
  await store.recordConnectionTest(3, { succeeded: true, serverVersion: 'Microsoft SQL Server 2025' }, new Date('2026-12-01T10:00:00Z'));
  const kept = {
    databaseEngine: 'SQL Server',
    serverName: 'sql-acme-01',
    databaseName: 'AcmeWarehouse',
    authenticationMethod: 'Secret',
    loginName: 'maryam_loader',
  };

  const renamed = await send(app, 'PUT', '/api/connections/3', { ...kept, connectionName: 'acme-dwh' });
  assert.deepEqual(bodyOf(renamed).lastTest, {
    testedTs: '2026-12-01T10:00:00.000Z',
    status: 'Succeeded',
    failureCategory: null,
    message: 'Microsoft SQL Server 2025',
  });

  const moved = await send(app, 'PUT', '/api/connections/3', { ...kept, connectionName: 'acme-dwh', serverName: 'sql-acme-02' });
  assert.equal(bodyOf(moved).lastTest, null);
});

test('a connection password is encrypted before persistence and never returned', async () => {
  const store = seededStore();
  const app = appWith(store);
  const secretValue = 'P@ssw0rd-not-a-reference';
  const response = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-secret',
    serverName: 'sql-acme-01',
    databaseName: 'AcmeWarehouse',
    authenticationMethod: 'Secret',
    loginName: 'secret_reader',
    password: secretValue,
  });
  assert.equal(response.statusCode, 201);
  assert.equal(store.credentialCiphertexts.has(100), true);
  assert.equal(bodyOf(response).hasCredential, true);
  assert.equal(response.body.includes('credentialCiphertext'), false);
  assert.equal(response.body.includes(secretValue), false, 'the response echoes the secret value');
});

test('connection routes answer 404 for a missing record and 400 for a broken rule', async () => {
  const app = appWith(seededStore());

  const missing = await get(app, '/api/connections/999');
  assert.equal(missing.statusCode, 404);
  assert.deepEqual(missing.json(), { error: "Connection '999' does not exist.", code: '51904' });

  const missingUpdate = await send(app, 'PUT', '/api/connections/999', {
    connectionName: 'x',
    serverName: 'sql-acme-01',
    authenticationMethod: 'Integrated',
  });
  assert.equal(missingUpdate.statusCode, 404);
  assert.equal(bodyOf(missingUpdate).code, '51904');

  const missingDelete = await send(app, 'DELETE', '/api/connections/999');
  assert.equal(missingDelete.statusCode, 404);
  assert.equal(bodyOf(missingDelete).code, '51904');

  const duplicate = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-warehouse',
    serverName: 'sql-acme-01',
    authenticationMethod: 'Integrated',
  });
  assert.equal(duplicate.statusCode, 400);
  assert.deepEqual(duplicate.json(), {
    error: "Client 'acme' already has a connection named 'acme-warehouse'.",
    code: '51021',
  });

  const unknownMethod = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-other',
    serverName: 'sql-acme-01',
    authenticationMethod: 'Password',
  });
  assert.equal(unknownMethod.statusCode, 400);
  assert.equal(bodyOf(unknownMethod).code, '51025');

  const missingCredential = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-other',
    serverName: 'sql-acme-01',
    authenticationMethod: 'Secret',
    loginName: 'secret_reader',
  });
  assert.equal(missingCredential.statusCode, 400);
  assert.equal(bodyOf(missingCredential).code, '51023');

  const unexpectedPassword = await send(app, 'POST', '/api/connections', {
    clientCode: 'acme',
    connectionName: 'acme-other',
    serverName: 'sql-acme-01',
    authenticationMethod: 'Integrated',
    password: 'not-allowed',
  });
  assert.equal(unexpectedPassword.statusCode, 400);
  assert.equal(bodyOf(unexpectedPassword).code, '51082');
});

test('environments are listed in sort order and read by code', async () => {
  const app = appWith(seededStore());

  const listed = await get(app, '/api/environments');
  assert.equal(listed.statusCode, 200);
  assert.deepEqual(listed.json(), [
    { environmentCode: 'DEV', environmentName: 'Development', sortOrder: 1 },
    { environmentCode: 'QA', environmentName: 'Quality assurance', sortOrder: 2 },
    { environmentCode: 'PROD', environmentName: 'Production', sortOrder: 3 },
  ]);

  const viewed = await get(app, '/api/environments/QA');
  assert.equal(viewed.statusCode, 200);
  assert.deepEqual(viewed.json(), { environmentCode: 'QA', environmentName: 'Quality assurance', sortOrder: 2 });

  const unknown = await get(app, '/api/environments/TEST');
  assert.equal(unknown.statusCode, 404);
  assert.deepEqual(unknown.json(), {
    error: "Environment 'TEST' does not exist. Use DEV, QA or PROD.",
    code: '51905',
  });
});

test('an environment can only have its name and sort order changed', async () => {
  const store = seededStore();
  const app = appWith(store);

  const updated = await send(app, 'PUT', '/api/environments/QA', { environmentName: 'Test', sortOrder: 2 });
  assert.equal(updated.statusCode, 200);
  assert.deepEqual(updated.json(), { environmentCode: 'QA', environmentName: 'Test', sortOrder: 2 });

  // A sort order typed as text in a form is accepted.
  const reordered = await send(app, 'PUT', '/api/environments/PROD', { environmentName: 'Production', sortOrder: '4' });
  assert.equal(reordered.statusCode, 200);
  assert.equal(bodyOf(reordered).sortOrder, 4);

  const duplicateSortOrder = await send(app, 'PUT', '/api/environments/QA', { environmentName: 'Test', sortOrder: 1 });
  assert.equal(duplicateSortOrder.statusCode, 400);
  assert.deepEqual(duplicateSortOrder.json(), {
    error: "Sort order 1 is already used by environment 'DEV'.",
    code: '51051',
  });

  const blankName = await send(app, 'PUT', '/api/environments/QA', { environmentName: ' ', sortOrder: 2 });
  assert.equal(blankName.statusCode, 400);
  assert.equal(bodyOf(blankName).code, '51050');

  const missingSortOrder = await send(app, 'PUT', '/api/environments/QA', { environmentName: 'Test' });
  assert.equal(missingSortOrder.statusCode, 400);
  assert.equal(bodyOf(missingSortOrder).code, '51052');

  const unknown = await send(app, 'PUT', '/api/environments/TEST', { environmentName: 'Test', sortOrder: 2 });
  assert.equal(unknown.statusCode, 404);
  assert.deepEqual(unknown.json(), {
    error: "Environment 'TEST' does not exist. Use DEV, QA or PROD.",
    code: '51905',
  });
});

test('creating or deleting an environment is not allowed', async () => {
  const store = seededStore();
  const app = appWith(store);
  const before = await store.listEnvironments();

  const requests: Array<['POST' | 'DELETE', string]> = [
    ['POST', '/api/environments'],
    ['DELETE', '/api/environments'],
    ['POST', '/api/environments/DEV'],
    ['DELETE', '/api/environments/DEV'],
  ];
  for (const [method, url] of requests) {
    const response = await send(app, method, url, method === 'POST' ? { environmentCode: 'TEST' } : undefined);
    assert.equal(response.statusCode, 405, `${method} ${url}`);
    assert.match(String(bodyOf(response).error), /cannot be created or deleted/);
  }
  assert.deepEqual(await store.listEnvironments(), before);
});

test('an unexpected error is a generic 500 logged server-side without database details', async () => {
  const entries: string[] = [];
  const stream = new Writable({
    write(chunk, _encoding, callback) {
      entries.push(String(chunk));
      callback();
    },
  });
  const store = seededStore();
  store.listClients = async () => {
    throw new Error("connect ECONNREFUSED 10.0.0.5:1433 while reading cfg.Client for value 'secret-ish'");
  };
  const app = appWith(store, { logger: { level: 'error', stream } });

  const response = await get(app, '/api/clients');
  assert.equal(response.statusCode, 500);
  assert.deepEqual(response.json(), { error: 'Internal server error.' });
  for (const text of ['ECONNREFUSED', '1433', 'cfg.Client', 'secret-ish']) {
    assert.equal(response.body.includes(text), false, `the response body mentions "${text}"`);
  }
  assert.equal(entries.some((entry) => entry.includes('ECONNREFUSED')), true, 'the failure was not logged');
});

test('an unexpected procedure error is also a generic 500', async () => {
  const store = seededStore();
  store.addClient = async () => {
    throw sqlError(50000, 'A procedure error outside the 51xxx blocks.');
  };
  const app = appWith(store);
  const response = await send(app, 'POST', '/api/clients', { clientCode: 'new_client', displayName: 'New' });
  assert.equal(response.statusCode, 500);
  assert.deepEqual(response.json(), { error: 'Internal server error.' });
});

test('a malformed JSON body is still a 400', async () => {
  const app = appWith(seededStore());
  const response = await app.inject({
    method: 'POST',
    url: '/api/clients',
    headers: { ...sessionCookie, 'content-type': 'application/json' },
    payload: '{"clientCode":',
  });
  assert.equal(response.statusCode, 400);
});
