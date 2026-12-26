import type { ConnectionRecord } from './configuration.js';
import type { DiscoveredColumn } from './schema-discovery/types.js';

export interface ConnectionSourceTable {
  schemaName: string;
  tableName: string;
  landingScope: string;
  columns: ConnectionSourceColumn[];
}

export interface ConnectionSourceColumn {
  columnName: string;
  isSynchronized: boolean;
}

export interface ConnectionSourceRecord {
  sourceId: number;
  sourceName: string;
  sourceType: string;
  connectionId: number;
  tables: ConnectionSourceTable[];
}

export interface SyncSelectedTable extends ConnectionSourceTable {
  columns: SyncDiscoveredColumn[];
}

export interface SyncDiscoveredColumn extends DiscoveredColumn {
  isSynchronized: boolean;
}

export interface SyncSourceTablesInput {
  connection: ConnectionRecord;
  credentialCiphertext?: Buffer | null;
  existingSourceId: number | null;
  newSourceName: string | null;
  tables: SyncSelectedTable[];
}

export interface SyncSourceTablesResult {
  sourceId: number;
  tablesAdded: number;
  tablesUpdated: number;
  columnsAdded: number;
  columnsUpdated: number;
}

export interface SchemaMetadataStore {
  // Sources of this connection and client whose type matches the connection's engine.
  listCompatibleSources(connectionId: number): Promise<ConnectionSourceRecord[]>;
  // Whether the client of this connection already has a source with this name (case-insensitive).
  sourceNameExists(connectionId: number, sourceName: string): Promise<boolean>;
  syncSourceTables(input: SyncSourceTablesInput): Promise<SyncSourceTablesResult>;
}
