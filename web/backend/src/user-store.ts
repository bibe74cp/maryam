import sql from 'mssql';
import type { DatabasePool } from './database.js';
import type { UserAdminStore } from './user-cli.js';

export function createSqlUserAdminStore(pool: DatabasePool): UserAdminStore {
  return {
    async addUser(username: string, passwordHash: string): Promise<number> {
      const result = await (await pool())
        .request()
        .input('Username', sql.NVarChar(100), username)
        .input('PasswordHash', sql.VarChar(256), passwordHash)
        .output('UserId', sql.Int)
        .execute('app.AddUser');
      return result.output.UserId as number;
    },

    async setPassword(username: string, passwordHash: string): Promise<void> {
      await (await pool())
        .request()
        .input('Username', sql.NVarChar(100), username)
        .input('PasswordHash', sql.VarChar(256), passwordHash)
        .execute('app.SetUserPassword');
    },

    async setActive(username: string, isActive: boolean): Promise<void> {
      await (await pool())
        .request()
        .input('Username', sql.NVarChar(100), username)
        .input('IsActive', sql.Bit, isActive)
        .execute('app.SetUserActive');
    },
  };
}
