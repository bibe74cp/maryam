import assert from 'node:assert/strict';
import { test } from 'node:test';
import { postgresErrors, sqlServerErrors } from './recorded-errors.js';
import { createConnectionTester, credentialProblem, credentialSecrets, DEFAULT_TIMEOUTS, OVERALL_TIMEOUT_MS } from './tester.js';
import type { ConnectionTarget, EngineAdapter } from './types.js';

function target(overrides: Partial<ConnectionTarget> = {}): ConnectionTarget {
  return {
    databaseEngine: 'SQL Server',
    serverName: 'crm-sql01',
    port: null,
    databaseName: 'CRM',
    authenticationMethod: 'Secret',
    loginName: 'crm_reader',
    requiresEncryption: true,
    allowUntrustedCertificate: false,
    ...overrides,
  };
}

const password = { kind: 'password', password: 'Pa55word!' } as const;

function adapter(run: EngineAdapter['run']): EngineAdapter {
  return { run };
}

const unused = adapter(async () => {
  throw new Error('this adapter must not be called');
});

test('the time limits are 15 s to connect, 10 s to query and 25 s overall, inside the 30 s the spec allows', () => {
  assert.deepEqual(DEFAULT_TIMEOUTS, { connectTimeoutMs: 15_000, queryTimeoutMs: 10_000 });
  assert.equal(OVERALL_TIMEOUT_MS, 25_000);
  assert.ok(OVERALL_TIMEOUT_MS < 30_000);
});

test('each engine uses its own adapter, with the default timeouts', async () => {
  const calls: string[] = [];
  const tester = createConnectionTester({
    adapters: {
      'SQL Server': adapter(async (_target, _credential, timeouts) => {
        calls.push(`sql:${timeouts.connectTimeoutMs}`);
        return 'Microsoft SQL Server 2025';
      }),
      PostgreSQL: adapter(async () => {
        calls.push('pg');
        return 'PostgreSQL 17.12';
      }),
    },
  });
  assert.deepEqual(await tester(target(), password), { succeeded: true, serverVersion: 'Microsoft SQL Server 2025' });
  assert.deepEqual(await tester(target({ databaseEngine: 'PostgreSQL' }), password), { succeeded: true, serverVersion: 'PostgreSQL 17.12' });
  assert.deepEqual(calls, ['sql:15000', 'pg']);
});

test('a managed identity connection is not attempted and reports unsupported authentication', async () => {
  const tester = createConnectionTester({ adapters: { 'SQL Server': unused, PostgreSQL: unused } });
  for (const databaseEngine of ['SQL Server', 'PostgreSQL'] as const) {
    const outcome = await tester(target({ databaseEngine, authenticationMethod: 'ManagedIdentity', loginName: null }), undefined);
    assert.equal(outcome.succeeded, false);
    assert.equal(outcome.succeeded === false && outcome.category, 'UnsupportedAuthentication');
  }
});

test('a driver that never answers ends with Timeout at the overall limit, and its connection is told to close', async () => {
  let signal: AbortSignal | undefined;
  const tester = createConnectionTester({
    overallTimeoutMs: 50,
    adapters: {
      'SQL Server': adapter((_target, _credential, _timeouts, abortSignal) => {
        signal = abortSignal;
        return new Promise(() => undefined);
      }),
    },
  });
  const started = Date.now();
  const outcome = await tester(target(), password);
  assert.ok(Date.now() - started < 1000);
  assert.deepEqual(outcome, { succeeded: false, category: 'Timeout', message: 'The server did not answer within the time limit.' });
  assert.equal(signal?.aborted, true);
});

test('failures are categorized with a fixed message that holds no secret', async () => {
  const cases = [
    ['SQL Server', sqlServerErrors.loginFailed, 'LoginFailed'],
    ['SQL Server', sqlServerErrors.databaseNotFound, 'DatabaseNotFound'],
    ['SQL Server', sqlServerErrors.unknownHost, 'Unreachable'],
    ['SQL Server', sqlServerErrors.timeout, 'Timeout'],
    ['SQL Server', sqlServerErrors.untrustedCertificate, 'Encryption'],
    ['PostgreSQL', postgresErrors.loginFailed, 'LoginFailed'],
    ['PostgreSQL', postgresErrors.databaseNotFound, 'DatabaseNotFound'],
    ['PostgreSQL', postgresErrors.noSsl, 'Encryption'],
  ] as const;
  for (const [databaseEngine, error, category] of cases) {
    const tester = createConnectionTester({
      adapters: {
        [databaseEngine]: adapter(async () => {
          throw error;
        }),
      },
    });
    const outcome = await tester(target({ databaseEngine }), password);
    assert.equal(outcome.succeeded, false);
    if (outcome.succeeded) continue;
    assert.equal(outcome.category, category, `${databaseEngine} ${category}`);
    assert.equal(outcome.message.includes(password.password), false);
  }
});

test('a driver message holding the password is sanitized before it leaves the tester', async () => {
  const secret = 'Distinctive-P@ss-4242';
  const tester = createConnectionTester({
    adapters: {
      PostgreSQL: adapter(async () => {
        throw Object.assign(new Error(`unexpected failure with password=${secret} in it`), { code: 'XX000' });
      }),
    },
  });
  const outcome = await tester(target({ databaseEngine: 'PostgreSQL' }), { kind: 'password', password: secret });
  assert.deepEqual(outcome, { succeeded: false, category: 'Other', message: 'unexpected failure with password=*** in it' });
});

test('the tester refuses to run without the credential the method needs', async () => {
  const tester = createConnectionTester({ adapters: { 'SQL Server': unused } });
  await assert.rejects(tester(target(), undefined));
  await assert.rejects(tester(target({ authenticationMethod: 'Integrated', loginName: null }), password));
});

test('credential problems by method', () => {
  const windows = { kind: 'windows', domain: 'CORP', userName: 'alice', password: 'x' } as const;
  assert.equal(credentialProblem('Secret', password), undefined);
  assert.equal(credentialProblem('Secret', undefined), 'missing');
  assert.equal(credentialProblem('Secret', windows), 'unexpected');
  assert.equal(credentialProblem('Integrated', windows), undefined);
  assert.equal(credentialProblem('Integrated', undefined), 'missing');
  assert.equal(credentialProblem('Integrated', password), 'unexpected');
  assert.equal(credentialProblem('ManagedIdentity', undefined), undefined);
  assert.equal(credentialProblem('ManagedIdentity', password), 'unexpected');
});

test('the secrets of a credential include the Windows account', () => {
  assert.deepEqual(credentialSecrets(undefined), []);
  assert.deepEqual(credentialSecrets(password), ['Pa55word!']);
  assert.deepEqual(credentialSecrets({ kind: 'windows', domain: 'CORP', userName: 'alice', password: 'x' }), ['x', 'alice', 'CORP\\alice']);
});
