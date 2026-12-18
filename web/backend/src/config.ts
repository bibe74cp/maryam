// Settings come from the environment, which docker-compose.yml fills from the same .env as the database.
export interface DatabaseConfig {
  host: string;
  port: number;
  user: string;
  password: string;
  database: string;
}

export function readDatabaseConfig(env: NodeJS.ProcessEnv = process.env): DatabaseConfig {
  return {
    host: env.DB_HOST ?? 'localhost',
    port: Number(env.DB_PORT ?? 1433),
    user: env.DB_USER ?? 'sa',
    password: env.DB_PASSWORD ?? '',
    database: env.DB_NAME ?? 'Maryam',
  };
}
