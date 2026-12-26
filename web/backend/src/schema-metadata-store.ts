import sql from 'mssql';
import type {
  ConnectionSourceRecord,
  ConnectionSourceTable,
  SchemaMetadataStore,
  SyncSourceTablesInput,
  SyncSourceTablesResult,
} from './schema-metadata.js';

export interface SchemaMetadataRequest {
  input(name: string, type: unknown, value: unknown): SchemaMetadataRequest;
  output(name: string, type: unknown): SchemaMetadataRequest;
  query(text: string): Promise<{ recordset?: Array<Record<string, unknown>> }>;
  execute(name: string): Promise<{ output?: Record<string, unknown> }>;
}

export interface SchemaMetadataConnection {
  request(): SchemaMetadataRequest;
}

export type SchemaMetadataPool = () => Promise<SchemaMetadataConnection>;

const SOURCE_COLUMNS = `
SELECT s.[SourceId], s.[SourceName], s.[SourceType], s.[ConnectionId],
       t.[SchemaName], t.[TableName], t.[LandingScope],
       c.[ColumnName], c.[IsSynchronized]
FROM [meta].[Source] AS s
JOIN [cfg].[Connection] AS cn ON cn.[ConnectionId] = s.[ConnectionId] AND cn.[ClientId] = s.[ClientId]
LEFT JOIN [meta].[SourceTable] AS t ON t.[SourceId] = s.[SourceId]
LEFT JOIN [meta].[SourceColumn] AS c ON c.[SourceTableId] = t.[SourceTableId]
WHERE s.[ConnectionId] = @ConnectionId
  AND s.[SourceType] = cn.[DatabaseEngine]
ORDER BY s.[SourceName], t.[SchemaName], t.[TableName]`;

function stringField(row: Record<string, unknown>, field: string): string {
  const value = row[field];
  if (typeof value !== 'string') throw new Error(`Schema metadata query returned an invalid ${field}.`);
  return value;
}

function integerField(row: Record<string, unknown>, field: string, minimum = 0): number {
  const value = row[field];
  if (typeof value !== 'number' || !Number.isSafeInteger(value) || value < minimum) {
    throw new Error(`Schema metadata query returned an invalid ${field}.`);
  }
  return value;
}

function nullableStringField(row: Record<string, unknown>, field: string): string | null {
  const value = row[field];
  if (value === null) return null;
  if (typeof value !== 'string') throw new Error(`Schema metadata query returned an invalid ${field}.`);
  return value;
}

function nullableBitField(row: Record<string, unknown>, field: string): boolean | null {
  const value = row[field];
  if (value === null) return null;
  if (value === true || value === 1) return true;
  if (value === false || value === 0) return false;
  throw new Error(`Schema metadata query returned an invalid ${field}.`);
}

function mapSources(rows: Array<Record<string, unknown>>): ConnectionSourceRecord[] {
  const sources = new Map<number, ConnectionSourceRecord>();
  const tables = new Map<number, Map<string, ConnectionSourceTable>>();
  for (const row of rows) {
    const sourceId = integerField(row, 'SourceId', 1);
    let source = sources.get(sourceId);
    if (!source) {
      source = {
        sourceId,
        sourceName: stringField(row, 'SourceName'),
        sourceType: stringField(row, 'SourceType'),
        connectionId: integerField(row, 'ConnectionId', 1),
        tables: [],
      };
      sources.set(sourceId, source);
      tables.set(sourceId, new Map());
    }
    const schemaName = nullableStringField(row, 'SchemaName');
    const tableName = nullableStringField(row, 'TableName');
    const landingScope = nullableStringField(row, 'LandingScope');
    const columnName = nullableStringField(row, 'ColumnName');
    const isSynchronized = nullableBitField(row, 'IsSynchronized');
    if (schemaName !== null && tableName !== null && landingScope !== null) {
      const sourceTables = tables.get(sourceId);
      if (!sourceTables) throw new Error('Schema metadata query returned a source without a table map.');
      const key = JSON.stringify([schemaName, tableName]);
      let table = sourceTables.get(key);
      if (!table) {
        table = { schemaName, tableName, landingScope, columns: [] };
        sourceTables.set(key, table);
        source.tables.push(table);
      } else if (table.landingScope !== landingScope) {
        throw new Error('Schema metadata query returned conflicting source table scopes.');
      }
      if (columnName !== null && isSynchronized !== null) {
        table.columns.push({ columnName, isSynchronized });
      } else if (columnName !== null || isSynchronized !== null) {
        throw new Error('Schema metadata query returned an incomplete source column.');
      }
    } else if (
      schemaName !== null || tableName !== null || landingScope !== null ||
      columnName !== null || isSynchronized !== null
    ) {
      throw new Error('Schema metadata query returned an incomplete source table.');
    }
  }
  return [...sources.values()];
}

function outputNumber(output: Record<string, unknown>, field: string, minimum: number): number {
  return integerField(output, field, minimum);
}

export function createSqlSchemaMetadataStore(pool: SchemaMetadataPool): SchemaMetadataStore {
  return {
    async listCompatibleSources(connectionId: number): Promise<ConnectionSourceRecord[]> {
      const connection = await pool();
      const result = await connection.request().input('ConnectionId', sql.Int, connectionId).query(SOURCE_COLUMNS);
      return mapSources(result.recordset ?? []);
    },

    async sourceNameExists(connectionId: number, sourceName: string): Promise<boolean> {
      const connection = await pool();
      const result = await connection
        .request()
        .input('ConnectionId', sql.Int, connectionId)
        .input('SourceName', sql.NVarChar(100), sourceName)
        .query(
          `SELECT CASE WHEN EXISTS (
             SELECT 1 FROM [meta].[Source] AS s
             JOIN [cfg].[Connection] AS target ON target.[ConnectionId] = @ConnectionId
             WHERE s.[ClientId] = target.[ClientId] AND s.[SourceName] = @SourceName
           ) THEN 1 ELSE 0 END AS [Exists]`,
        );
      const row = result.recordset?.[0];
      const exists = row?.Exists;
      if (exists === true || exists === 1) return true;
      if (exists === false || exists === 0) return false;
      throw new Error('Schema metadata query did not return a valid source-name result.');
    },

    async syncSourceTables(input: SyncSourceTablesInput): Promise<SyncSourceTablesResult> {
      const connection = await pool();
      const tablesJson = JSON.stringify(
        input.tables.map((table) => ({
          schemaName: table.schemaName,
          tableName: table.tableName,
          landingScope: table.landingScope,
          columns: table.columns,
        })),
      );
      const record = input.connection;
      const result = await connection
        .request()
        .input('ConnectionId', sql.Int, record.connectionId)
        .input('ExpectedConnectionName', sql.NVarChar(100), record.connectionName)
        .input('ExpectedDatabaseEngine', sql.VarChar(20), record.databaseEngine)
        .input('ExpectedServerName', sql.NVarChar(256), record.serverName)
        .input('ExpectedPort', sql.Int, record.port)
        .input('ExpectedDatabaseName', sql.NVarChar(128), record.databaseName)
        .input('ExpectedAuthenticationMethod', sql.VarChar(20), record.authenticationMethod)
        .input('ExpectedLoginName', sql.NVarChar(128), record.loginName)
        .input('ExpectedHasCredential', sql.Bit, record.hasCredential)
        .input('ExpectedRequiresEncryption', sql.Bit, record.requiresEncryption)
        .input('ExpectedAllowUntrustedCertificate', sql.Bit, record.allowUntrustedCertificate)
        .input('CredentialCiphertext', sql.VarBinary(sql.MAX), input.credentialCiphertext ?? null)
        .input('ExistingSourceId', sql.Int, input.existingSourceId)
        .input('NewSourceName', sql.NVarChar(100), input.newSourceName)
        .input('TablesJson', sql.NVarChar(sql.MAX), tablesJson)
        .output('SourceId', sql.Int)
        .output('TablesAdded', sql.Int)
        .output('TablesUpdated', sql.Int)
        .output('ColumnsAdded', sql.Int)
        .output('ColumnsUpdated', sql.Int)
        .execute('meta.SyncSourceTables');

      const output = result.output;
      if (!output) throw new Error('The metadata synchronization procedure returned no output values.');
      return {
        sourceId: outputNumber(output, 'SourceId', 1),
        tablesAdded: outputNumber(output, 'TablesAdded', 0),
        tablesUpdated: outputNumber(output, 'TablesUpdated', 0),
        columnsAdded: outputNumber(output, 'ColumnsAdded', 0),
        columnsUpdated: outputNumber(output, 'ColumnsUpdated', 0),
      };
    },
  };
}
