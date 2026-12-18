import sql from 'mssql';
import type { DatabaseConfig } from './config.js';

export type DatabaseCheck = () => Promise<void>;

// Builds the check behind /health: it runs SELECT 1 on the Maryam database.
// The pool is created on first use, so the backend starts even when the database is down, and a failed connection
// is forgotten so that the next check tries again.
export function createDatabaseCheck(config: DatabaseConfig): DatabaseCheck {
  let pool: Promise<sql.ConnectionPool> | undefined;

  const connect = () => {
    pool ??= new sql.ConnectionPool({
      server: config.host,
      port: config.port,
      user: config.user,
      password: config.password,
      database: config.database,
      connectionTimeout: 3000,
      requestTimeout: 3000,
      // The development SQL Server container has a self-signed certificate. Development only.
      options: { encrypt: true, trustServerCertificate: true },
    })
      .connect()
      .catch((error: unknown) => {
        pool = undefined;
        throw error;
      });
    return pool;
  };

  return async () => {
    const connection = await connect();
    await connection.request().query('SELECT 1 AS up');
  };
}
