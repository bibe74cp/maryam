import { buildApp } from './app.js';
import { readDatabaseConfig } from './config.js';
import { createDatabaseCheck } from './database.js';

const app = buildApp({ checkDatabase: createDatabaseCheck(readDatabaseConfig()) });

await app.listen({ host: '0.0.0.0', port: Number(process.env.PORT ?? 3000) });
