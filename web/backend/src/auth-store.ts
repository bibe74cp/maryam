import sql from 'mssql';
import type { AuthenticatedUser, AuthStore, SignInUser } from './auth.js';
import type { DatabasePool } from './database.js';

interface UserRow {
  UserId: number;
  Username: string;
  PasswordHash: string;
}

interface SessionRow {
  UserId: number;
  Username: string;
}

export function createSqlAuthStore(pool: DatabasePool): AuthStore {
  return {
    async findUserForSignIn(username: string): Promise<SignInUser | undefined> {
      const result = await (await pool())
        .request()
        .input('Username', sql.NVarChar(100), username)
        .execute('app.GetUserForSignIn');
      const row = result.recordset?.[0] as UserRow | undefined;
      if (!row) return undefined;
      return { userId: row.UserId, username: row.Username, passwordHash: row.PasswordHash };
    },

    async createSession(tokenHash: Buffer, userId: number, expiresAt: Date): Promise<void> {
      await (await pool())
        .request()
        .input('TokenHash', sql.Binary, tokenHash)
        .input('UserId', sql.Int, userId)
        .input('ExpiresAt', sql.DateTime2, expiresAt)
        .execute('app.CreateSession');
    },

    async findSession(tokenHash: Buffer): Promise<AuthenticatedUser | undefined> {
      const result = await (await pool())
        .request()
        .input('TokenHash', sql.Binary, tokenHash)
        .execute('app.GetSession');
      const row = result.recordset?.[0] as SessionRow | undefined;
      if (!row) return undefined;
      return { userId: row.UserId, username: row.Username };
    },

    async deleteSession(tokenHash: Buffer): Promise<void> {
      await (await pool()).request().input('TokenHash', sql.Binary, tokenHash).execute('app.DeleteSession');
    },

    async deleteExpiredSessions(): Promise<void> {
      await (await pool()).request().execute('app.DeleteExpiredSessions');
    },
  };
}
