import type { DiscoveredColumn, DiscoveredTable, SchemaDiscoveryResult } from './types.js';

export function requireString(row: Record<string, unknown>, name: string): string {
  const value = row[name];
  if (typeof value !== 'string' || value.length === 0) throw new Error(`Discovery result field '${name}' is not text.`);
  return value;
}

export function requireBoolean(row: Record<string, unknown>, name: string): boolean {
  const value = row[name];
  if (typeof value === 'boolean') return value;
  if (value === 0 || value === 1) return value === 1;
  throw new Error(`Discovery result field '${name}' is not a flag.`);
}

export function requireInteger(row: Record<string, unknown>, name: string): number {
  const value = row[name];
  if (typeof value === 'number' && Number.isInteger(value) && value > 0) return value;
  throw new Error(`Discovery result field '${name}' is not a positive whole number.`);
}

// The first rowset carries the resolved database and one row per column, ordered by schema, table and position.
export function discoveryFromRows(rows: Array<Record<string, unknown>> | undefined): SchemaDiscoveryResult {
  if (!rows || rows.length === 0) throw new Error('The discovery query returned no result.');
  const databaseName = requireString(rows[0], 'DatabaseName');
  const tables = new Map<string, DiscoveredTable>();
  for (const row of rows) {
    if (row.SchemaName === null && row.TableName === null) continue;
    const schemaName = requireString(row, 'SchemaName');
    const tableName = requireString(row, 'TableName');
    const key = JSON.stringify([schemaName, tableName]);
    let table = tables.get(key);
    if (!table) {
      table = { schemaName, tableName, columns: [] };
      tables.set(key, table);
    }
    const column: DiscoveredColumn = {
      columnName: requireString(row, 'ColumnName'),
      dataType: requireString(row, 'DataType'),
      isNullable: requireBoolean(row, 'IsNullable'),
      ordinalPosition: requireInteger(row, 'OrdinalPosition'),
      isPrimaryKey: requireBoolean(row, 'IsPrimaryKey'),
    };
    table.columns.push(column);
  }
  return { databaseName, tables: [...tables.values()] };
}
