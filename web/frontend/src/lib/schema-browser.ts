import type {
  ConnectionSourceRecord,
  DiscoveredColumn,
  DiscoveredTable,
  LandingScope,
  SchemaDiscoveryResponse,
} from './configuration.ts';

export interface SelectedSchemaTable {
  schemaName: string;
  tableName: string;
}

export function supportsSchemaDiscoveryAuthentication(method: string): boolean {
  return method === 'Secret' || method === 'Integrated';
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function parseDiscoveredColumn(value: unknown): DiscoveredColumn | undefined {
  if (!isRecord(value)) return undefined;
  if (
    typeof value.columnName !== 'string' ||
    typeof value.dataType !== 'string' ||
    typeof value.isNullable !== 'boolean' ||
    !Number.isInteger(value.ordinalPosition) ||
    Number(value.ordinalPosition) < 1 ||
    typeof value.isPrimaryKey !== 'boolean'
  ) {
    return undefined;
  }
  return {
    columnName: value.columnName,
    dataType: value.dataType,
    isNullable: value.isNullable,
    ordinalPosition: Number(value.ordinalPosition),
    isPrimaryKey: value.isPrimaryKey,
  };
}

function parseDiscoveredTable(value: unknown): DiscoveredTable | undefined {
  if (!isRecord(value) || typeof value.schemaName !== 'string' || typeof value.tableName !== 'string' || !Array.isArray(value.columns)) {
    return undefined;
  }
  const columns: DiscoveredColumn[] = [];
  for (const candidate of value.columns) {
    const column = parseDiscoveredColumn(candidate);
    if (!column) return undefined;
    columns.push(column);
  }
  return {
    schemaName: value.schemaName,
    tableName: value.tableName,
    columns,
  };
}

export function parseSchemaDiscoveryState(raw: string): SchemaDiscoveryResponse | undefined {
  let value: unknown;
  try {
    value = JSON.parse(raw) as unknown;
  } catch {
    return undefined;
  }
  if (
    !isRecord(value) ||
    typeof value.connectionFingerprint !== 'string' ||
    value.connectionFingerprint === '' ||
    typeof value.databaseName !== 'string' ||
    value.databaseName.trim() === '' ||
    !Array.isArray(value.tables)
  ) {
    return undefined;
  }
  const tables: DiscoveredTable[] = [];
  for (const candidate of value.tables) {
    const table = parseDiscoveredTable(candidate);
    if (!table) return undefined;
    tables.push(table);
  }
  return {
    connectionFingerprint: value.connectionFingerprint,
    databaseName: value.databaseName,
    tables,
  };
}

export function schemaTableIdentity(schemaName: string, tableName: string): string {
  return JSON.stringify([schemaName, tableName]);
}

export function schemaTableScopeFieldName(schemaName: string, tableName: string): string {
  return `landingScope:${schemaTableIdentity(schemaName, tableName)}`;
}

export function schemaTableSynchronizedColumnFieldName(schemaName: string, tableName: string): string {
  return `synchronizedColumn:${schemaTableIdentity(schemaName, tableName)}`;
}

export function synchronizedColumnNamesForSchemaTable(
  discoveredTable: DiscoveredTable,
  source: Pick<ConnectionSourceRecord, 'tables'> | undefined,
): Set<string> {
  const registeredTable = source?.tables.find(
    (table) => table.schemaName === discoveredTable.schemaName && table.tableName === discoveredTable.tableName,
  );
  const savedColumns = new Map(registeredTable?.columns.map((column) => [column.columnName, column.isSynchronized]));
  return new Set(
    discoveredTable.columns
      .filter((column) => column.isPrimaryKey || (savedColumns.get(column.columnName) ?? false))
      .map((column) => column.columnName),
  );
}

export function parseSelectedSynchronizedColumnNames(
  values: readonly FormDataEntryValue[],
  discoveredTable: DiscoveredTable,
): string[] | undefined {
  const discovered = new Set(discoveredTable.columns.map((column) => column.columnName));
  const selected = new Set<string>();
  for (const value of values) {
    if (typeof value !== 'string' || !discovered.has(value) || selected.has(value)) return undefined;
    selected.add(value);
  }
  return [...selected];
}

export function landingScopeForSchemaTable(
  schemaName: string,
  tableName: string,
  source: Pick<ConnectionSourceRecord, 'tables'> | undefined,
): LandingScope | undefined {
  return source?.tables.find((table) => table.schemaName === schemaName && table.tableName === tableName)?.landingScope;
}

export function landingScopeForSelection(
  schemaName: string,
  tableName: string,
  source: Pick<ConnectionSourceRecord, 'tables'> | undefined,
  selectedScope?: LandingScope,
): { scope: LandingScope; retained: boolean } {
  const retainedScope = landingScopeForSchemaTable(schemaName, tableName, source);
  return {
    scope: retainedScope ?? selectedScope ?? 'COMMON',
    retained: retainedScope !== undefined,
  };
}

export function selectedSchemaTablesForSource(
  discoveredTables: readonly DiscoveredTable[],
  source: { tables: readonly Pick<ConnectionSourceRecord['tables'][number], 'schemaName' | 'tableName'>[] } | undefined,
): Set<string> {
  if (!source) return new Set();
  const registered = new Set(source.tables.map((table) => schemaTableIdentity(table.schemaName, table.tableName)));
  return new Set(
    discoveredTables
      .filter((table) => registered.has(schemaTableIdentity(table.schemaName, table.tableName)))
      .map((table) => schemaTableIdentity(table.schemaName, table.tableName)),
  );
}

export function parseSelectedSchemaTables(
  values: readonly FormDataEntryValue[],
  discoveredTables: readonly DiscoveredTable[],
): SelectedSchemaTable[] | undefined {
  const discovered = new Map(
    discoveredTables.map((table) => [schemaTableIdentity(table.schemaName, table.tableName), table]),
  );
  const selected = new Set<string>();
  const result: SelectedSchemaTable[] = [];
  for (const value of values) {
    if (typeof value !== 'string') return undefined;
    let identity: unknown;
    try {
      identity = JSON.parse(value) as unknown;
    } catch {
      return undefined;
    }
    if (
      !Array.isArray(identity) ||
      identity.length !== 2 ||
      typeof identity[0] !== 'string' ||
      typeof identity[1] !== 'string'
    ) {
      return undefined;
    }
    const key = schemaTableIdentity(identity[0], identity[1]);
    const table = discovered.get(key);
    if (!table || selected.has(key)) return undefined;
    selected.add(key);
    result.push({ schemaName: table.schemaName, tableName: table.tableName });
  }
  return result;
}
