import assert from 'node:assert/strict';
import { Writable } from 'node:stream';
import { test } from 'node:test';
import { AUTHENTICATION_REQUIRED_MESSAGE } from './auth.js';
import { createCredentialCipher } from './credential-encryption.js';
import { createConnectionTester, type ConnectionTester } from './connection-test/tester.js';
import type { ConnectionTarget, EngineAdapter, TestCredential, TestOutcome } from './connection-test/types.js';
import { PENDING_RESULT_TTL_MS, PendingTestResults } from './pending-test-results.js';
import { SESSION_COOKIE_NAME } from './session.js';
import { appWith, bodyOf, get, seededStore, send, sessionCookie, type Payload } from './testing/fake-configuration-store.js';

// A tester that records its calls and answers with the given outcome (or throws the given error).
function fakeTester(answer: TestOutcome | Error = { succeeded: true, serverVersion: 'Microsoft SQL Server 2025 (RTM) - 17.0.5075.4' }) {
  const calls: Array<{ target: ConnectionTarget; credential: TestCredential | undefined }> = [];
  const tester: ConnectionTester = async (target, credential) => {
    calls.push({ target, credential });
    if (answer instanceof Error) throw answer;
    return answer;
  };
  return { tester, calls };
}

const unsavedSqlServer: Payload = {
  clientCode: 'acme',
  connectionName: 'acme-crm',
  databaseEngine: 'SQL Server',
  serverName: 'sqlserver',
  port: 1433,
  databaseName: 'CRM',
  authenticationMethod: 'Secret',
  loginName: 'crm_reader',
  requiresEncryption: true,
  allowUntrustedCertificate: true,
};

test('both test endpoints require a session and attempt nothing without one', async () => {
  const { tester, calls } = fakeTester();
  const app = appWith(seededStore(), { connectionTester: tester });
  for (const url of ['/api/connections/test', '/api/connections/3/test']) {
    const response = await app.inject({ method: 'POST', url, payload: { ...unsavedSqlServer, password: 'x' } });
    assert.equal(response.statusCode, 401, url);
    assert.deepEqual(response.json(), { error: AUTHENTICATION_REQUIRED_MESSAGE });
  }
  assert.equal(calls.length, 0);
});

test('an unsaved test validates with the procedure rules, tests, answers the outcome and stores nothing', async () => {
  const store = seededStore();
  const { tester, calls } = fakeTester();
  const app = appWith(store, { connectionTester: tester });

  const response = await send(app, 'POST', '/api/connections/test', { ...unsavedSqlServer, password: 'Pa55word!' });
  assert.equal(response.statusCode, 200);
  const body = bodyOf(response);
  assert.deepEqual(body.outcome, { succeeded: true, serverVersion: 'Microsoft SQL Server 2025 (RTM) - 17.0.5075.4' });
  assert.match(String(body.testedTs), /^\d{4}-\d{2}-\d{2}T/);

  assert.equal(store.validations, 1);
  assert.equal(store.connections.size, 1, 'no connection was stored');
  assert.deepEqual(store.recordedTests, [], 'no test result was stored');
  assert.deepEqual(calls, [
    {
      target: {
        databaseEngine: 'SQL Server',
        serverName: 'sqlserver',
        port: 1433,
        databaseName: 'CRM',
        authenticationMethod: 'Secret',
        loginName: 'crm_reader',
        requiresEncryption: true,
        allowUntrustedCertificate: true,
      },
      credential: { kind: 'password', password: 'Pa55word!' },
    },
  ]);
});

test('an unsaved test that fails answers 200 with the category and message', async () => {
  const { tester } = fakeTester({ succeeded: false, category: 'LoginFailed', message: "The server refused the login for user 'crm_reader'." });
  const app = appWith(seededStore(), { connectionTester: tester });
  const response = await send(app, 'POST', '/api/connections/test', { ...unsavedSqlServer, password: 'wrong' });
  assert.equal(response.statusCode, 200);
  assert.deepEqual(bodyOf(response).outcome, {
    succeeded: false,
    category: 'LoginFailed',
    message: "The server refused the login for user 'crm_reader'.",
  });
});

test('unsaved values that break a rule answer 400 naming the value, and nothing is attempted', async () => {
  const { tester, calls } = fakeTester();
  const app = appWith(seededStore(), { connectionTester: tester });
  const cases: Array<[Payload, string, RegExp]> = [
    [{ ...unsavedSqlServer, databaseEngine: 'PostgreSQL', authenticationMethod: 'Integrated', loginName: null }, '51028', /'Integrated' is not allowed for database engine 'PostgreSQL'/],
    [{ ...unsavedSqlServer, databaseEngine: 'MySQL' }, '51027', /Database engine 'MySQL'/],
    [{ ...unsavedSqlServer, port: 99999 }, '51029', /Port '99999'/],
    [{ ...unsavedSqlServer, loginName: null }, '51080', /needs a login name/],
    [{ ...unsavedSqlServer, connectionName: 'acme-warehouse' }, '51021', /already has a connection named 'acme-warehouse'/],
  ];
  for (const [payload, code, message] of cases) {
    const response = await send(app, 'POST', '/api/connections/test', { ...payload, password: 'Pa55word!' });
    assert.equal(response.statusCode, 400, code);
    assert.equal(bodyOf(response).code, code);
    assert.match(String(bodyOf(response).error), message);
  }
  assert.equal(calls.length, 0);
});

test('a missing credential, or one the method does not take, answers 400 and nothing is attempted', async () => {
  const { tester, calls } = fakeTester();
  const app = appWith(seededStore(), { connectionTester: tester });
  const integrated = { ...unsavedSqlServer, authenticationMethod: 'Integrated', loginName: null };
  const managed = { ...unsavedSqlServer, authenticationMethod: 'ManagedIdentity', loginName: null };
  const cases: Array<[Payload, string, RegExp]> = [
    [unsavedSqlServer, '51081', /A password is needed to test connection 'acme-crm'/],
    [{ ...unsavedSqlServer, password: '' }, '51081', /A password is needed/],
    [{ ...unsavedSqlServer, password: 'x', domain: 'CORP' }, '51082', /give only a password/],
    [{ ...integrated, password: 'x', windowsUserName: 'alice' }, '51081', /A domain, a Windows user name and a password are needed/],
    [{ ...integrated, domain: 'CORP', windowsUserName: 'alice' }, '51081', /A domain, a Windows user name and a password are needed/],
    [{ ...managed, password: 'x' }, '51082', /ManagedIdentity authentication, which takes no password/],
  ];
  for (const [payload, code, message] of cases) {
    const response = await send(app, 'POST', '/api/connections/test', payload);
    assert.equal(response.statusCode, 400, JSON.stringify(payload));
    assert.equal(bodyOf(response).code, code, JSON.stringify(payload));
    assert.match(String(bodyOf(response).error), message);
  }
  const saved = await send(app, 'POST', '/api/connections/3/test', {});
  assert.equal(saved.statusCode, 400);
  assert.equal(bodyOf(saved).code, '51081');
  assert.equal(calls.length, 0);
});

test('an integrated test passes the typed domain account to the tester', async () => {
  const { tester, calls } = fakeTester();
  const app = appWith(seededStore(), { connectionTester: tester });
  const response = await send(app, 'POST', '/api/connections/test', {
    ...unsavedSqlServer,
    authenticationMethod: 'Integrated',
    loginName: null,
    domain: ' CORP ',
    windowsUserName: 'alice',
    password: ' spaced pass ',
  });
  assert.equal(response.statusCode, 200);
  assert.deepEqual(calls[0]?.credential, { kind: 'windows', domain: 'CORP', userName: 'alice', password: ' spaced pass ' });
});

test('a saved connection is tested with its stored values, and the outcome is recorded and returned', async () => {
  const store = seededStore();
  const { tester, calls } = fakeTester({ succeeded: false, category: 'Unreachable', message: 'The server could not be reached.' });
  const app = appWith(store, { connectionTester: tester });

  const response = await send(app, 'POST', '/api/connections/3/test', { password: 'Pa55word!' });
  assert.equal(response.statusCode, 200);
  const body = bodyOf(response);
  assert.deepEqual(body.outcome, { succeeded: false, category: 'Unreachable', message: 'The server could not be reached.' });
  const connection = body.connection as Payload;
  assert.equal(connection.connectionId, 3);
  assert.deepEqual(connection.lastTest, {
    testedTs: body.testedTs,
    status: 'Failed',
    failureCategory: 'Unreachable',
    message: 'The server could not be reached.',
  });
  assert.equal(calls[0]?.target.serverName, 'sql-acme-01');
  assert.equal(calls[0]?.target.loginName, 'maryam_loader');
  assert.equal(store.recordedTests.length, 1);

  const viewed = await get(app, '/api/connections/3');
  assert.deepEqual(bodyOf(viewed).lastTest, connection.lastTest);
});

test('saved encrypted credentials are reused for tests and sanitized from responses', async () => {
  const store = seededStore();
  const cipher = createCredentialCipher(Buffer.alloc(32));
  await store.saveConnectionCredentialCiphertext(3, cipher.encrypt('saved-password'));
  const seen: Array<TestCredential | undefined> = [];
  const logLines: string[] = [];
  const stream = new Writable({
    write(chunk, _encoding, callback) {
      logLines.push(String(chunk));
      callback();
    },
  });
  const tester: ConnectionTester = async (_target, credential) => {
    seen.push(credential);
    return { succeeded: false, category: 'Other', message: `driver echoed ${credential?.kind === 'password' ? credential.password : ''}` };
  };
  const app = appWith(store, { connectionTester: tester, logger: { level: 'info', stream } });

  const unsaved = await send(app, 'POST', '/api/connections/test', {
    ...unsavedSqlServer,
    password: 'unsaved-password',
  });
  const savedTest = await send(app, 'POST', '/api/connections/3/test', {});

  assert.equal(unsaved.statusCode, 200);
  assert.equal(savedTest.statusCode, 200);
  assert.deepEqual(seen, [
    { kind: 'password', password: 'unsaved-password' },
    { kind: 'password', password: 'saved-password' },
  ]);
  assert.equal(savedTest.body.includes('saved-password'), false);
  assert.equal(savedTest.body.includes('credentialCiphertext'), false);
  assert.equal(logLines.join('\n').includes('saved-password'), false);
  await app.close();
});

test('a successful saved-connection test retains a supplied password as ciphertext', async () => {
  const store = seededStore();
  const cipher = createCredentialCipher(Buffer.alloc(32));
  const { tester, calls } = fakeTester();
  const app = appWith(store, { connectionTester: tester });
  const response = await send(app, 'POST', '/api/connections/3/test', { password: 'first-success-password' });
  assert.equal(response.statusCode, 200);
  assert.deepEqual(calls[0]?.credential, { kind: 'password', password: 'first-success-password' });
  assert.equal(await store.getConnectionCredentialCiphertext(3).then((value) => value && cipher.decrypt(value)), 'first-success-password');
  assert.equal(bodyOf(response).connection && (bodyOf(response).connection as Payload).hasCredential, true);
  assert.equal(response.body.includes('first-success-password'), false);
  assert.equal(response.body.includes('credentialCiphertext'), false);
});

test('a failed test does not retain its supplied password', async () => {
  const store = seededStore();
  const { tester } = fakeTester({ succeeded: false, category: 'LoginFailed', message: 'password echo: transient-failed-password' });
  const app = appWith(store, { connectionTester: tester });
  const response = await send(app, 'POST', '/api/connections/3/test', { password: 'transient-failed-password' });
  assert.equal(response.statusCode, 200);
  assert.equal(response.body.includes('transient-failed-password'), false);
  assert.equal(store.connections.get(3)?.hasCredential, false);
  assert.equal(store.credentialCiphertexts.has(3), false);
});

test('an invalid saved ciphertext fails before reaching the tester', async () => {
  const store = seededStore();
  await store.saveConnectionCredentialCiphertext(3, Buffer.from([0]));
  const { tester, calls } = fakeTester();
  const app = appWith(store, { connectionTester: tester });

  const response = await send(app, 'POST', '/api/connections/3/test', {});
  assert.equal(response.statusCode, 400);
  assert.equal(bodyOf(response).code, '51084');
  assert.equal(calls.length, 0);
  assert.equal(response.body.includes('credentialCiphertext'), false);
});

test('testing a missing connection answers 404 and attempts nothing', async () => {
  const store = seededStore();
  const { tester, calls } = fakeTester();
  const app = appWith(store, { connectionTester: tester });
  for (const url of ['/api/connections/999/test', '/api/connections/abc/test']) {
    const response = await send(app, 'POST', url, { password: 'x' });
    assert.equal(response.statusCode, 404, url);
    assert.equal(bodyOf(response).code, '51904');
  }
  assert.equal(calls.length, 0);
  assert.deepEqual(store.recordedTests, []);
});

test('a managed identity connection reports unsupported authentication without an attempt, recorded only when saved', async () => {
  const store = seededStore();
  const noAttempt: EngineAdapter = {
    run: async () => {
      throw new Error('no connection may be attempted');
    },
  };
  const tester = createConnectionTester({ adapters: { 'SQL Server': noAttempt, PostgreSQL: noAttempt } });
  const app = appWith(store, { connectionTester: tester });

  const unsaved = await send(app, 'POST', '/api/connections/test', {
    ...unsavedSqlServer,
    authenticationMethod: 'ManagedIdentity',
    loginName: null,
  });
  assert.equal(unsaved.statusCode, 200);
  assert.equal((bodyOf(unsaved).outcome as Payload).category, 'UnsupportedAuthentication');
  assert.deepEqual(store.recordedTests, []);

  const created = await send(app, 'POST', '/api/connections', {
    ...unsavedSqlServer,
    connectionName: 'acme-mi',
    authenticationMethod: 'ManagedIdentity',
    loginName: null,
  });
  const id = Number(bodyOf(created).connectionId);
  const saved = await send(app, 'POST', `/api/connections/${id}/test`, {});
  assert.equal(saved.statusCode, 200);
  assert.equal((bodyOf(saved).outcome as Payload).category, 'UnsupportedAuthentication');
  assert.equal(((bodyOf(saved).connection as Payload).lastTest as Payload).failureCategory, 'UnsupportedAuthentication');
});

// The pending wizard result: an unsaved test followed by saving the same values.

function clock(start: string) {
  let now = new Date(start);
  return { now: () => now, advance: (ms: number) => (now = new Date(now.getTime() + ms)) };
}

test('saving the values just tested records the original outcome and time, and removes the entry', async () => {
  const store = seededStore();
  const time = clock('2026-12-21T09:00:00Z');
  const pending = new PendingTestResults(time.now);
  const { tester } = fakeTester({ succeeded: false, category: 'Timeout', message: 'The server did not answer within the time limit.' });
  const app = appWith(store, { connectionTester: tester, pendingTestResults: pending });

  const tested = await send(app, 'POST', '/api/connections/test', { ...unsavedSqlServer, password: 'Pa55word!' });
  const testedTs = String(bodyOf(tested).testedTs);
  assert.equal(pending.snapshot().length, 1);

  time.advance(5 * 60 * 1000);
  const saved = await send(app, 'POST', '/api/connections', { ...unsavedSqlServer, password: 'Pa55word!' });
  assert.equal(saved.statusCode, 201);
  assert.deepEqual(bodyOf(saved).lastTest, {
    testedTs: new Date(Math.floor(new Date(testedTs).getTime() / 1000) * 1000).toISOString(),
    status: 'Failed',
    failureCategory: 'Timeout',
    message: 'The server did not answer within the time limit.',
  });
  assert.equal(store.recordedTests[0]?.testedTs?.toISOString(), testedTs, 'the original time is recorded');
  assert.deepEqual(pending.snapshot(), [], 'the entry is removed after the save');
});

test('changed values, an expired entry or another session record nothing on save', async () => {
  const otherSession = { cookie: `${SESSION_COOKIE_NAME}=another-session-token` };
  const scenarios: Array<[string, (app: ReturnType<typeof appWith>, advance: (ms: number) => void) => Promise<{ statusCode: number; body: string }>]> = [
    ['changed values', (app) => send(app, 'POST', '/api/connections', { ...unsavedSqlServer, databaseName: 'CRM2', password: 'Pa55word!' })],
    [
      'expired entry',
      (app, advance) => {
        advance(PENDING_RESULT_TTL_MS + 1000);
        return send(app, 'POST', '/api/connections', { ...unsavedSqlServer, password: 'Pa55word!' });
      },
    ],
    ['another session', (app) => send(app, 'POST', '/api/connections', { ...unsavedSqlServer, password: 'Pa55word!' }, otherSession)],
  ];
  for (const [name, save] of scenarios) {
    const store = seededStore();
    const time = clock('2026-12-21T09:00:00Z');
    const pending = new PendingTestResults(time.now);
    const app = appWith(store, { connectionTester: fakeTester().tester, pendingTestResults: pending });
    await send(app, 'POST', '/api/connections/test', { ...unsavedSqlServer, password: 'Pa55word!' });
    const saved = await save(app, time.advance);
    assert.equal(saved.statusCode, 201, name);
    assert.equal(bodyOf(saved).lastTest, null, name);
    assert.deepEqual(store.recordedTests, [], name);
  }
});

test('a pending entry holds no password', async () => {
  const pending = new PendingTestResults();
  const password = 'Never-Kept-P@ss-31337';
  const app = appWith(seededStore(), { connectionTester: fakeTester().tester, pendingTestResults: pending });
  await send(app, 'POST', '/api/connections/test', { ...unsavedSqlServer, password });
  assert.equal(pending.snapshot().length, 1);
  assert.equal(JSON.stringify(pending.snapshot()).includes(password), false);
});

// No password ever leaves: not in a response, the store, the pending entry or the log.

test('a distinctive password never appears in a response, the store, the pending entry or the log', async () => {
  const password = 'Leak-Canary-9f3c!Zq';
  const logLines: string[] = [];
  const stream = new Writable({
    write(chunk, _encoding, callback) {
      logLines.push(String(chunk));
      callback();
    },
  });
  const answers: Array<TestOutcome | Error> = [
    { succeeded: false, category: 'Other', message: `driver said: password '${password}' is wrong` },
    { succeeded: false, category: 'LoginFailed', message: `Login failed using ${password}` },
    { succeeded: true, serverVersion: `version ${password}` },
    new Error(`tester crashed holding ${password}`),
  ];
  for (const answer of answers) {
    const store = seededStore();
    const pending = new PendingTestResults();
    const app = appWith(store, {
      connectionTester: fakeTester(answer).tester,
      pendingTestResults: pending,
      logger: { level: 'trace', stream },
    });
    const responses = [
      await send(app, 'POST', '/api/connections/test', { ...unsavedSqlServer, password }),
      await send(app, 'POST', '/api/connections', { ...unsavedSqlServer, password }),
      await send(app, 'POST', '/api/connections/3/test', { password }),
      await get(app, '/api/connections'),
    ];
    for (const response of responses) {
      assert.ok(response.statusCode < 500, response.body);
      assert.equal(response.body.includes(password), false, `response: ${response.body}`);
    }
    assert.equal(store.recordedTests.length, 2, 'the save and the saved test were recorded');
    assert.equal(JSON.stringify(store.recordedTests).includes(password), false, 'stored result');
    assert.equal(JSON.stringify([...store.connections.values()]).includes(password), false, 'stored connections');
    assert.equal(JSON.stringify(pending.snapshot()).includes(password), false, 'pending entry');
    await app.close();
  }
  assert.ok(logLines.some((line) => line.includes('connection test')), 'the tests were logged');
  assert.equal(logLines.join('\n').includes(password), false, 'log output');
});

test('a password in the request is not echoed by the session guard or a malformed request', async () => {
  const password = 'Leak-Canary-guard-77';
  const app = appWith(seededStore(), { connectionTester: fakeTester().tester });
  const unauthenticated = await app.inject({ method: 'POST', url: '/api/connections/test', payload: { password } });
  assert.equal(unauthenticated.body.includes(password), false);
  const malformed = await app.inject({
    method: 'POST',
    url: '/api/connections/test',
    headers: { ...sessionCookie, 'content-type': 'application/json' },
    payload: `{"password":"${password}"`,
  });
  assert.equal(malformed.statusCode, 400);
  assert.equal(malformed.body.includes(password), false);
});
