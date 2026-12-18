import Fastify from 'fastify';
import type { DatabaseCheck } from './database.js';

export interface AppOptions {
  checkDatabase: DatabaseCheck;
  // How long the database may take to answer before it counts as down.
  databaseTimeoutMs?: number;
  logger?: boolean;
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

export function buildApp({ checkDatabase, databaseTimeoutMs = 3000, logger = true }: AppOptions) {
  const app = Fastify({ logger });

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
