// testConnection: the one test path shared by the unsaved test, the saved test and the save after a wizard test.
// It opens one connection with the engine's adapter, reads the server version and closes it, within a hard time
// limit, and reduces any failure to a category and a message without secrets.

import { categorize, failureMessage, sanitizeMessage } from './categorize.js';
import { createPostgresAdapter } from './postgres.js';
import { createSqlServerAdapter } from './sqlserver.js';
import type { ConnectionTarget, DatabaseEngine, EngineAdapter, TestCredential, TestOutcome, TestTimeouts } from './types.js';

export const DEFAULT_TIMEOUTS: TestTimeouts = { connectTimeoutMs: 15_000, queryTimeoutMs: 10_000 };

// Stops waiting for a driver that ignores its own timeouts, well inside the 30 s the spec allows.
export const OVERALL_TIMEOUT_MS = 25_000;

export interface TesterOptions {
  timeouts?: TestTimeouts;
  overallTimeoutMs?: number;
  adapters?: Partial<Record<DatabaseEngine, EngineAdapter>>;
}

export type ConnectionTester = (target: ConnectionTarget, credential: TestCredential | undefined) => Promise<TestOutcome>;

export type CredentialProblem = 'missing' | 'unexpected';

// The credential a method needs for a test: a password for Secret, a domain account for Integrated, none for
// ManagedIdentity (which is not tested). The routes answer 400 for a problem, before anything is attempted.
export function credentialProblem(authenticationMethod: string, credential: TestCredential | undefined): CredentialProblem | undefined {
  if (authenticationMethod === 'Secret') {
    if (!credential) return 'missing';
    return credential.kind === 'password' ? undefined : 'unexpected';
  }
  if (authenticationMethod === 'Integrated') {
    if (!credential) return 'missing';
    return credential.kind === 'windows' ? undefined : 'unexpected';
  }
  return credential ? 'unexpected' : undefined;
}

// Everything secret about a credential, to be removed from any message that leaves the tester. The Windows user
// name is included as the design asks, alone and as DOMAIN\user.
export function credentialSecrets(credential: TestCredential | undefined): string[] {
  if (!credential) return [];
  if (credential.kind === 'password') return [credential.password];
  return [credential.password, credential.userName, `${credential.domain}\\${credential.userName}`];
}

export function createConnectionTester(options: TesterOptions = {}): ConnectionTester {
  const timeouts = options.timeouts ?? DEFAULT_TIMEOUTS;
  const overallTimeoutMs = options.overallTimeoutMs ?? OVERALL_TIMEOUT_MS;
  const adapters: Record<DatabaseEngine, EngineAdapter> = {
    'SQL Server': options.adapters?.['SQL Server'] ?? createSqlServerAdapter(),
    PostgreSQL: options.adapters?.PostgreSQL ?? createPostgresAdapter(),
  };

  return async (target, credential) => {
    if (target.authenticationMethod === 'ManagedIdentity') {
      return { succeeded: false, category: 'UnsupportedAuthentication', message: 'Managed identity connections cannot be tested yet.' };
    }
    const problem = credentialProblem(target.authenticationMethod, credential);
    if (problem || !credential) {
      throw new Error(`The test of a ${target.authenticationMethod} connection was called with a ${problem ?? 'missing'} credential.`);
    }

    const secrets = credentialSecrets(credential);
    const context = { loginName: target.loginName, databaseName: target.databaseName };
    const controller = new AbortController();
    let timer: NodeJS.Timeout | undefined;

    const timedOut = new Promise<TestOutcome>((resolve) => {
      timer = setTimeout(() => {
        controller.abort();
        resolve({ succeeded: false, category: 'Timeout', message: failureMessage('Timeout', context, undefined, secrets) });
      }, overallTimeoutMs);
    });

    const attempt: Promise<TestOutcome> = adapters[target.databaseEngine]
      .run(target, credential, timeouts, controller.signal)
      .then(
        (version): TestOutcome => ({ succeeded: true, serverVersion: sanitizeMessage(version, secrets) }),
        (error: unknown): TestOutcome => {
          const category = categorize(target.databaseEngine, error);
          return { succeeded: false, category, message: failureMessage(category, context, error, secrets) };
        },
      );

    try {
      return await Promise.race([attempt, timedOut]);
    } finally {
      clearTimeout(timer);
    }
  };
}
