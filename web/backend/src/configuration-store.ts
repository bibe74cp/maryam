import sql from 'mssql';
import type { TestOutcome } from './connection-test/types.js';
import type {
  Client,
  ClientDatabaseChange,
  ClientDatabaseInput,
  ClientDatabaseRecord,
  ClientInput,
  ConfigurationStore,
  ConnectionChange,
  ConnectionInput,
  ConnectionRecord,
  ConnectionValues,
  EnvironmentChange,
  EnvironmentRecord,
  ServerChange,
  ServerInput,
  ServerRecord,
} from './configuration.js';
import type { DatabasePool } from './database.js';

interface ClientRow {
  ClientId: number;
  ClientCode: string;
  DisplayName: string;
}

interface ServerRow {
  ClientId: number;
  ClientCode: string;
  ServerName: string;
}

interface ClientDatabaseRow {
  DatabaseId: number;
  ClientId: number;
  ClientCode: string;
  DatabaseName: string;
  DatabaseRole: string;
  EnvironmentCode: string | null;
}

interface ConnectionRow {
  ConnectionId: number;
  ClientId: number;
  ClientCode: string;
  ConnectionName: string;
  DatabaseEngine: string;
  ServerName: string;
  Port: number | null;
  DatabaseName: string | null;
  AuthenticationMethod: string;
  LoginName: string | null;
  HasCredential: boolean;
  RequiresEncryption: boolean;
  AllowUntrustedCertificate: boolean;
  LastTestedTs: Date | null;
  LastTestStatus: 'Succeeded' | 'Failed' | null;
  LastTestFailureCategory: string | null;
  LastTestMessage: string | null;
}

interface EnvironmentRow {
  EnvironmentCode: string;
  EnvironmentName: string;
  SortOrder: number;
}

const CLIENT_COLUMNS = 'ClientId, ClientCode, DisplayName';
const SERVER_COLUMNS = 's.ClientId, c.ClientCode, s.ServerName';
const DATABASE_COLUMNS = 'd.DatabaseId, d.ClientId, c.ClientCode, d.DatabaseName, d.DatabaseRole, d.EnvironmentCode';
const CONNECTION_COLUMNS =
  'cn.ConnectionId, cn.ClientId, c.ClientCode, cn.ConnectionName, cn.DatabaseEngine, cn.ServerName, cn.Port, cn.DatabaseName, ' +
  'cn.AuthenticationMethod, cn.LoginName, CONVERT(BIT, CASE WHEN cn.CredentialCiphertext IS NULL THEN 0 ELSE 1 END) AS HasCredential, ' +
  'cn.RequiresEncryption, cn.AllowUntrustedCertificate, ' +
  'cn.LastTestedTs, cn.LastTestStatus, cn.LastTestFailureCategory, cn.LastTestMessage';

function toClient(row: ClientRow): Client {
  return { clientId: row.ClientId, clientCode: row.ClientCode, displayName: row.DisplayName };
}

function toServer(row: ServerRow): ServerRecord {
  return { clientId: row.ClientId, clientCode: row.ClientCode, serverName: row.ServerName };
}

function toClientDatabase(row: ClientDatabaseRow): ClientDatabaseRecord {
  return {
    databaseId: row.DatabaseId,
    clientId: row.ClientId,
    clientCode: row.ClientCode,
    databaseName: row.DatabaseName,
    databaseRole: row.DatabaseRole,
    environmentCode: row.EnvironmentCode,
  };
}

function toConnection(row: ConnectionRow): ConnectionRecord {
  return {
    connectionId: row.ConnectionId,
    clientId: row.ClientId,
    clientCode: row.ClientCode,
    connectionName: row.ConnectionName,
    databaseEngine: row.DatabaseEngine,
    serverName: row.ServerName,
    port: row.Port,
    databaseName: row.DatabaseName,
    authenticationMethod: row.AuthenticationMethod,
    loginName: row.LoginName,
    hasCredential: row.HasCredential,
    requiresEncryption: row.RequiresEncryption,
    allowUntrustedCertificate: row.AllowUntrustedCertificate,
    lastTest:
      row.LastTestedTs === null || row.LastTestStatus === null
        ? null
        : {
            // DATETIME2 holds UTC; mssql reads it as a UTC Date.
            testedTs: row.LastTestedTs.toISOString(),
            status: row.LastTestStatus,
            failureCategory: row.LastTestFailureCategory,
            message: row.LastTestMessage,
          },
  };
}

// The parameters shared by AddConnection, UpdateConnection and ValidateConnection.
function bindConnectionValues(request: sql.Request, input: ConnectionValues): sql.Request {
  return request
    .input('ConnectionName', sql.NVarChar(100), input.connectionName)
    .input('DatabaseEngine', sql.VarChar(20), input.databaseEngine)
    .input('ServerName', sql.NVarChar(256), input.serverName)
    .input('Port', sql.Int, input.port)
    .input('DatabaseName', sql.NVarChar(128), input.databaseName)
    .input('AuthenticationMethod', sql.VarChar(20), input.authenticationMethod)
    .input('LoginName', sql.NVarChar(128), input.loginName)
    .input('RequiresEncryption', sql.Bit, input.requiresEncryption)
    .input('AllowUntrustedCertificate', sql.Bit, input.allowUntrustedCertificate);
}

function toEnvironment(row: EnvironmentRow): EnvironmentRecord {
  return { environmentCode: row.EnvironmentCode, environmentName: row.EnvironmentName, sortOrder: row.SortOrder };
}

// Reads are parameterized SELECTs on the cfg tables; every write calls a cfg procedure with typed parameters,
// so the rules, the checks and the error messages stay in SQL.
export function createSqlConfigurationStore(pool: DatabasePool): ConfigurationStore {
  async function query<T>(text: string, bind: (request: sql.Request) => sql.Request = (request) => request): Promise<T | undefined> {
    const result = await bind((await pool()).request()).query(text);
    return result.recordset?.[0] as T | undefined;
  }

  async function queryAll<T>(text: string, bind: (request: sql.Request) => sql.Request = (request) => request): Promise<T[]> {
    const result = await bind((await pool()).request()).query(text);
    return (result.recordset ?? []) as T[];
  }

  async function execute(name: string, bind: (request: sql.Request) => sql.Request): Promise<sql.IProcedureResult<Record<string, unknown>>> {
    return bind((await pool()).request()).execute(name);
  }

  return {
    async listClients(): Promise<Client[]> {
      const rows = await queryAll<ClientRow>(`SELECT ${CLIENT_COLUMNS} FROM [cfg].[Client] ORDER BY [ClientCode]`);
      return rows.map(toClient);
    },

    async getClient(clientId: number): Promise<Client | undefined> {
      const row = await query<ClientRow>(`SELECT ${CLIENT_COLUMNS} FROM [cfg].[Client] WHERE [ClientId] = @ClientId`, (request) =>
        request.input('ClientId', sql.Int, clientId),
      );
      return row && toClient(row);
    },

    async addClient(input: ClientInput): Promise<number> {
      const result = await execute('cfg.AddClient', (request) =>
        request
          .input('ClientCode', sql.VarChar(30), input.clientCode)
          .input('DisplayName', sql.NVarChar(100), input.displayName)
          .output('ClientId', sql.Int),
      );
      return result.output.ClientId as number;
    },

    async updateClient(clientId: number, input: ClientInput): Promise<void> {
      await execute('cfg.UpdateClient', (request) =>
        request
          .input('ClientId', sql.Int, clientId)
          .input('ClientCode', sql.VarChar(30), input.clientCode)
          .input('DisplayName', sql.NVarChar(100), input.displayName),
      );
    },

    async deleteClient(clientId: number): Promise<void> {
      await execute('cfg.DeleteClient', (request) => request.input('ClientId', sql.Int, clientId));
    },

    async listServers(): Promise<ServerRecord[]> {
      const rows = await queryAll<ServerRow>(
        `SELECT ${SERVER_COLUMNS} FROM [cfg].[Server] AS s JOIN [cfg].[Client] AS c ON c.[ClientId] = s.[ClientId] ORDER BY s.[ServerName]`,
      );
      return rows.map(toServer);
    },

    async getServer(clientId: number): Promise<ServerRecord | undefined> {
      const row = await query<ServerRow>(
        `SELECT ${SERVER_COLUMNS} FROM [cfg].[Server] AS s JOIN [cfg].[Client] AS c ON c.[ClientId] = s.[ClientId] WHERE s.[ClientId] = @ClientId`,
        (request) => request.input('ClientId', sql.Int, clientId),
      );
      return row && toServer(row);
    },

    async addServer(input: ServerInput): Promise<number> {
      // AddServer takes the client code and is identified by that client's id.
      await execute('cfg.AddServer', (request) =>
        request.input('ClientCode', sql.VarChar(30), input.clientCode).input('ServerName', sql.NVarChar(256), input.serverName),
      );
      const row = await query<{ ClientId: number }>(
        `SELECT s.[ClientId] FROM [cfg].[Server] AS s JOIN [cfg].[Client] AS c ON c.[ClientId] = s.[ClientId] WHERE c.[ClientCode] = @ClientCode`,
        (request) => request.input('ClientCode', sql.VarChar(30), input.clientCode),
      );
      if (!row) throw new Error('The server was not found after it was recorded.');
      return row.ClientId;
    },

    async updateServer(clientId: number, input: ServerChange): Promise<void> {
      await execute('cfg.UpdateServer', (request) =>
        request.input('ClientId', sql.Int, clientId).input('ServerName', sql.NVarChar(256), input.serverName),
      );
    },

    async deleteServer(clientId: number): Promise<void> {
      await execute('cfg.DeleteServer', (request) => request.input('ClientId', sql.Int, clientId));
    },

    async listClientDatabases(): Promise<ClientDatabaseRecord[]> {
      const rows = await queryAll<ClientDatabaseRow>(
        `SELECT ${DATABASE_COLUMNS} FROM [cfg].[ClientDatabase] AS d JOIN [cfg].[Client] AS c ON c.[ClientId] = d.[ClientId] ORDER BY c.[ClientCode], d.[DatabaseName]`,
      );
      return rows.map(toClientDatabase);
    },

    async getClientDatabase(databaseId: number): Promise<ClientDatabaseRecord | undefined> {
      const row = await query<ClientDatabaseRow>(
        `SELECT ${DATABASE_COLUMNS} FROM [cfg].[ClientDatabase] AS d JOIN [cfg].[Client] AS c ON c.[ClientId] = d.[ClientId] WHERE d.[DatabaseId] = @DatabaseId`,
        (request) => request.input('DatabaseId', sql.Int, databaseId),
      );
      return row && toClientDatabase(row);
    },

    async addClientDatabase(input: ClientDatabaseInput): Promise<number> {
      const result = await execute('cfg.AddDatabase', (request) =>
        request
          .input('ClientCode', sql.VarChar(30), input.clientCode)
          .input('DatabaseName', sql.NVarChar(128), input.databaseName)
          .input('DatabaseRole', sql.VarChar(15), input.databaseRole)
          .input('EnvironmentCode', sql.VarChar(4), input.environmentCode)
          .output('DatabaseId', sql.Int),
      );
      return result.output.DatabaseId as number;
    },

    async updateClientDatabase(databaseId: number, input: ClientDatabaseChange): Promise<void> {
      await execute('cfg.UpdateDatabase', (request) =>
        request
          .input('DatabaseId', sql.Int, databaseId)
          .input('DatabaseName', sql.NVarChar(128), input.databaseName)
          .input('DatabaseRole', sql.VarChar(15), input.databaseRole)
          .input('EnvironmentCode', sql.VarChar(4), input.environmentCode),
      );
    },

    async deleteClientDatabase(databaseId: number): Promise<void> {
      await execute('cfg.DeleteDatabase', (request) => request.input('DatabaseId', sql.Int, databaseId));
    },

    async listConnections(): Promise<ConnectionRecord[]> {
      const rows = await queryAll<ConnectionRow>(
        `SELECT ${CONNECTION_COLUMNS} FROM [cfg].[Connection] AS cn JOIN [cfg].[Client] AS c ON c.[ClientId] = cn.[ClientId] ORDER BY c.[ClientCode], cn.[ConnectionName]`,
      );
      return rows.map(toConnection);
    },

    async getConnection(connectionId: number): Promise<ConnectionRecord | undefined> {
      const row = await query<ConnectionRow>(
        `SELECT ${CONNECTION_COLUMNS} FROM [cfg].[Connection] AS cn JOIN [cfg].[Client] AS c ON c.[ClientId] = cn.[ClientId] WHERE cn.[ConnectionId] = @ConnectionId`,
        (request) => request.input('ConnectionId', sql.Int, connectionId),
      );
      return row && toConnection(row);
    },

    async getConnectionCredentialCiphertext(connectionId: number): Promise<Buffer | null> {
      const row = await query<{ CredentialCiphertext: Buffer | null }>(
        `SELECT [CredentialCiphertext] FROM [cfg].[Connection] WHERE [ConnectionId] = @ConnectionId`,
        (request) => request.input('ConnectionId', sql.Int, connectionId),
      );
      if (!row) return null;
      if (row.CredentialCiphertext !== null && !Buffer.isBuffer(row.CredentialCiphertext)) {
        throw new Error('Connection credential query returned an invalid ciphertext value.');
      }
      return row.CredentialCiphertext;
    },

    async saveConnectionCredentialCiphertext(connectionId: number, credentialCiphertext: Buffer): Promise<void> {
      await execute('cfg.SaveConnectionCredential', (request) =>
        request
          .input('ConnectionId', sql.Int, connectionId)
          .input('CredentialCiphertext', sql.VarBinary(sql.MAX), credentialCiphertext),
      );
    },

    async addConnection(input: ConnectionInput, credentialCiphertext: Buffer | null): Promise<number> {
      const result = await execute('cfg.AddConnection', (request) =>
        bindConnectionValues(request.input('ClientCode', sql.VarChar(30), input.clientCode), input)
          .input('CredentialCiphertext', sql.VarBinary(sql.MAX), credentialCiphertext)
          .output('ConnectionId', sql.Int),
      );
      return result.output.ConnectionId as number;
    },

    async updateConnection(connectionId: number, input: ConnectionChange, credentialCiphertext: Buffer | null): Promise<void> {
      await execute('cfg.UpdateConnection', (request) =>
        bindConnectionValues(request.input('ConnectionId', sql.Int, connectionId), input).input(
          'CredentialCiphertext',
          sql.VarBinary(sql.MAX),
          credentialCiphertext,
        ),
      );
    },

    async validateConnection(input: ConnectionInput, credentialCiphertext: Buffer | null): Promise<void> {
      await execute('cfg.ValidateConnection', (request) =>
        bindConnectionValues(request.input('ClientCode', sql.VarChar(30), input.clientCode), input).input(
          'CredentialCiphertext',
          sql.VarBinary(sql.MAX),
          credentialCiphertext,
        ),
      );
    },

    async recordConnectionTest(
      connectionId: number,
      outcome: TestOutcome,
      testedTs?: Date,
      credentialCiphertext?: Buffer | null,
    ): Promise<void> {
      await execute('cfg.RecordConnectionTest', (request) =>
        request
          .input('ConnectionId', sql.Int, connectionId)
          .input('Succeeded', sql.Bit, outcome.succeeded)
          .input('FailureCategory', sql.VarChar(30), outcome.succeeded ? null : outcome.category)
          .input('Message', sql.NVarChar(400), outcome.succeeded ? outcome.serverVersion : outcome.message)
          .input('TestedTs', sql.DateTime2(0), testedTs ?? null)
          .input('CredentialCiphertext', sql.VarBinary(sql.MAX), credentialCiphertext ?? null),
      );
    },

    async deleteConnection(connectionId: number): Promise<void> {
      await execute('cfg.DeleteConnection', (request) => request.input('ConnectionId', sql.Int, connectionId));
    },

    async listEnvironments(): Promise<EnvironmentRecord[]> {
      const rows = await queryAll<EnvironmentRow>(
        `SELECT [EnvironmentCode], [EnvironmentName], [SortOrder] FROM [cfg].[Environment] ORDER BY [SortOrder]`,
      );
      return rows.map(toEnvironment);
    },

    async getEnvironment(environmentCode: string): Promise<EnvironmentRecord | undefined> {
      const row = await query<EnvironmentRow>(
        `SELECT [EnvironmentCode], [EnvironmentName], [SortOrder] FROM [cfg].[Environment] WHERE [EnvironmentCode] = @EnvironmentCode`,
        (request) => request.input('EnvironmentCode', sql.VarChar(4), environmentCode),
      );
      return row && toEnvironment(row);
    },

    async updateEnvironment(environmentCode: string, input: EnvironmentChange): Promise<void> {
      await execute('cfg.UpdateEnvironment', (request) =>
        request
          .input('EnvironmentCode', sql.VarChar(4), environmentCode)
          .input('EnvironmentName', sql.NVarChar(50), input.environmentName)
          .input('SortOrder', sql.TinyInt, input.sortOrder),
      );
    },
  };
}
