import Fastify, { type FastifyServerOptions } from 'fastify';
import { registerAuth, type AuthStore } from './auth.js';
import { DEFAULT_SESSION_TTL_HOURS } from './config.js';
import { registerConfigurationRoutes } from './configuration-routes.js';
import type { ConfigurationStore } from './configuration.js';
import { registerConnectionTestRoutes } from './connection-test-routes.js';
import { createConnectionTester, type ConnectionTester } from './connection-test/tester.js';
import type { DatabaseCheck } from './database.js';
import { PendingTestResults } from './pending-test-results.js';
import { registerSchemaDiscoveryRoutes } from './schema-discovery-routes.js';
import { createSchemaDiscoverer } from './schema-discovery/discoverer.js';
import type { SchemaDiscoverer } from './schema-discovery/types.js';
import type { SchemaMetadataStore } from './schema-metadata.js';
import { registerLocalSecretVaultRoutes } from './local-secret-vault-routes.js';
import type { LocalSecretVault } from './local-secret-vault.js';

export interface AppOptions {
  checkDatabase: DatabaseCheck;
  authStore: AuthStore;
  configurationStore: ConfigurationStore;
  // Opens real connections to client databases; tests pass a fake.
  connectionTester?: ConnectionTester;
  pendingTestResults?: PendingTestResults;
  schemaMetadataStore?: SchemaMetadataStore;
  schemaDiscoverer?: SchemaDiscoverer;
  localSecretVault?: LocalSecretVault;
  // How long the database may take to answer before it counts as down.
  databaseTimeoutMs?: number;
  // Lifetime of a session in hours; see config.ts. Defaults to 8.
  sessionTtlHours?: number;
  logger?: FastifyServerOptions['logger'];
}

async function answersWithin(check: DatabaseCheck, timeoutMs: number): Promise<void> {
  let timer: NodeJS.Timeout | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new Error(`database did not answer within ${timeoutMs} ms`)), timeoutMs);
  });
  try {
    await Promise.race([check(), timeout]);
  } finally {
    clearTimeout(timer);
  }
}

export function buildApp({
  checkDatabase,
  authStore,
  configurationStore,
  databaseTimeoutMs = 3000,
  sessionTtlHours = DEFAULT_SESSION_TTL_HOURS,
  logger = true,
  connectionTester = createConnectionTester(),
  pendingTestResults = new PendingTestResults(),
  schemaMetadataStore,
  schemaDiscoverer = createSchemaDiscoverer(),
  localSecretVault,
}: AppOptions) {
  const app = Fastify({ logger });

  // A JSON content type with an empty body counts as no body, so a bare POST works with or without the header.
  app.addContentTypeParser('application/json', { parseAs: 'string' }, (_request, body, done) => {
    const text = typeof body === 'string' ? body : body.toString('utf8');
    if (text.trim() === '') {
      done(null, undefined);
      return;
    }
    try {
      done(null, JSON.parse(text));
    } catch {
      done(Object.assign(new Error('Request body is not valid JSON.'), { statusCode: 400 }), undefined);
    }
  });

  // Unexpected failures answer with a generic message and are logged server-side only.
  app.setErrorHandler((error, _request, reply) => {
    const statusCode = (error as { statusCode?: unknown }).statusCode;
    if (typeof statusCode === 'number' && statusCode >= 400 && statusCode < 500) {
      return reply.code(statusCode).send({ error: 'Invalid request.' });
    }
    app.log.error({ err: error }, 'request failed');
    return reply.code(500).send({ error: 'Internal server error.' });
  });

  registerAuth(app, { store: authStore, sessionTtlHours });
  registerConfigurationRoutes(app, configurationStore, { pendingTestResults });
  registerConnectionTestRoutes(app, {
    store: configurationStore,
    tester: connectionTester,
    pendingTestResults,
    vault: localSecretVault,
  });
  if (localSecretVault) registerLocalSecretVaultRoutes(app, localSecretVault, configurationStore);
  if (schemaMetadataStore) {
    registerSchemaDiscoveryRoutes(app, {
      store: configurationStore,
      metadataStore: schemaMetadataStore,
      discoverer: schemaDiscoverer,
      vault: localSecretVault,
    });
  }

  // 200 when the service and the database are up, 503 when the database does not answer.
  // The reason goes to the server log only: the body never carries credentials or connection details.
  app.get('/health', async (_request, reply) => {
    try {
      await answersWithin(checkDatabase, databaseTimeoutMs);
      return { status: 'ok', database: 'up' };
    } catch (error) {
      app.log.error({ err: error }, 'database check failed');
      return reply.code(503).send({ status: 'degraded', database: 'down' });
    }
  });

  return app;
}
