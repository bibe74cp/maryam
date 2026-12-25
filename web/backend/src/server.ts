import { buildApp } from './app.js';
import { createSqlAuthStore } from './auth-store.js';
import { readDatabaseConfig, readSessionTtlHours } from './config.js';
import { createSqlConfigurationStore } from './configuration-store.js';
import { createDatabaseCheck, createDatabasePool } from './database.js';
import { createSqlSchemaMetadataStore } from './schema-metadata-store.js';

const databaseConfig = readDatabaseConfig();
const pool = createDatabasePool(databaseConfig);
const app = buildApp({
  checkDatabase: createDatabaseCheck(databaseConfig),
  authStore: createSqlAuthStore(pool),
  configurationStore: createSqlConfigurationStore(pool),
  schemaMetadataStore: createSqlSchemaMetadataStore(pool),
  sessionTtlHours: readSessionTtlHours(),
});

await app.listen({ host: '0.0.0.0', port: Number(process.env.PORT ?? 3000) });
