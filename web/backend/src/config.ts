import { parseCredentialEncryptionKey } from './credential-encryption.js';

// Settings come from the environment, which docker-compose.yml fills from the same .env as the database.
export interface DatabaseConfig {
  host: string;
  port: number;
  user: string;
  password: string;
  database: string;
}

function required(env: NodeJS.ProcessEnv, name: string): string {
  const value = env[name];
  if (value === undefined || value === '') throw new Error(`${name} must be set (the application database user, not sa).`);
  return value;
}

export function readDatabaseConfig(env: NodeJS.ProcessEnv = process.env): DatabaseConfig {
  return {
    host: env.DB_HOST ?? 'localhost',
    port: Number(env.DB_PORT ?? 1433),
    user: required(env, 'DB_USER'),
    password: required(env, 'DB_PASSWORD'),
    database: env.DB_NAME ?? 'Maryam',
  };
}

export function readCredentialEncryptionKey(env: NodeJS.ProcessEnv = process.env): Buffer {
  return parseCredentialEncryptionKey(env.CONNECTION_CREDENTIAL_ENCRYPTION_KEY);
}

export const DEFAULT_SESSION_TTL_HOURS = 8;

// Lifetime of a session in hours. Optional: defaults to 8. Any value that is not a positive number stops startup.
export function readSessionTtlHours(env: NodeJS.ProcessEnv = process.env): number {
  const raw = env.SESSION_TTL_HOURS;
  if (raw === undefined || raw.trim() === '') return DEFAULT_SESSION_TTL_HOURS;
  const hours = Number(raw);
  if (!Number.isFinite(hours) || hours <= 0) {
    throw new Error(`SESSION_TTL_HOURS must be a positive number (got "${raw}").`);
  }
  return hours;
}
