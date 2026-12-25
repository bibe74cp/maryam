// discoverSchema: opens a read-only schema discovery connection with the engine's adapter, within a hard time
// limit, and reduces any failure to a category and a message without secrets.

import { categorize, failureMessage, sanitizeMessage } from '../connection-test/categorize.js';
import { createPostgresDiscoveryAdapter } from './postgres.js';
import { createSqlServerDiscoveryAdapter } from './sqlserver.js';
import { credentialProblem, credentialSecrets, DEFAULT_TIMEOUTS, OVERALL_TIMEOUT_MS } from '../connection-test/tester.js';
import type { ConnectionTarget, DatabaseEngine, TestCredential, TestTimeouts } from '../connection-test/types.js';
import type { SchemaDiscoverer, SchemaDiscoveryAdapter, SchemaDiscoveryOutcome } from './types.js';

export interface DiscovererOptions {
  timeouts?: TestTimeouts;
  overallTimeoutMs?: number;
  adapters?: Partial<Record<DatabaseEngine, SchemaDiscoveryAdapter>>;
}

export function createSchemaDiscoverer(options: DiscovererOptions = {}): SchemaDiscoverer {
  const timeouts = options.timeouts ?? DEFAULT_TIMEOUTS;
  const overallTimeoutMs = options.overallTimeoutMs ?? OVERALL_TIMEOUT_MS;
  const adapters: Record<DatabaseEngine, SchemaDiscoveryAdapter> = {
    'SQL Server': options.adapters?.['SQL Server'] ?? createSqlServerDiscoveryAdapter(),
    PostgreSQL: options.adapters?.PostgreSQL ?? createPostgresDiscoveryAdapter(),
  };
  return async (target, credential) => {
    if (target.authenticationMethod === 'ManagedIdentity') {
      return {
        succeeded: false,
        category: 'UnsupportedAuthentication',
        message: 'Managed identity connections cannot browse their schema yet.',
      };
    }
    const problem = credentialProblem(target.authenticationMethod, credential);
    if (problem || !credential) {
      throw new Error(`Schema discovery of a ${target.authenticationMethod} connection was called with a ${problem ?? 'missing'} credential.`);
    }

    const secrets = credentialSecrets(credential);
    const context = { loginName: target.loginName, databaseName: target.databaseName };
    const controller = new AbortController();
    let timer: NodeJS.Timeout | undefined;

    const timedOut = new Promise<SchemaDiscoveryOutcome>((resolve) => {
      timer = setTimeout(() => {
        controller.abort();
        resolve({ succeeded: false, category: 'Timeout', message: failureMessage('Timeout', context, undefined, secrets) });
      }, overallTimeoutMs);
    });

    const attempt: Promise<SchemaDiscoveryOutcome> = adapters[target.databaseEngine]
      .discover(target, credential, timeouts, controller.signal)
      .then(
        (result): SchemaDiscoveryOutcome => ({ succeeded: true, result }),
        (error: unknown): SchemaDiscoveryOutcome => {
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

export function sanitizeDiscoveryError(message: string, credential: TestCredential | undefined): string {
  return sanitizeMessage(message, credentialSecrets(credential));
}
