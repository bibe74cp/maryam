// The shapes shared by schema discovery, its engine adapters and the metadata routes.

import type { ConnectionTarget, TestCredential, TestTimeouts } from '../connection-test/types.js';

export interface DiscoveredColumn {
  columnName: string;
  dataType: string;
  isNullable: boolean;
  ordinalPosition: number;
  isPrimaryKey: boolean;
}

export interface DiscoveredTable {
  schemaName: string;
  tableName: string;
  columns: DiscoveredColumn[];
}

export interface SchemaDiscoveryResult {
  databaseName: string;
  tables: DiscoveredTable[];
}

export type SchemaDiscoveryOutcome =
  | { succeeded: true; result: SchemaDiscoveryResult }
  | { succeeded: false; category: string; message: string };

// Opens a single connection, reads the visible user tables and their columns, closes the connection in every
// case and resolves with the discovery result. The signal closes the connection early on abort.
export interface SchemaDiscoveryAdapter {
  discover(
    target: ConnectionTarget,
    credential: TestCredential,
    timeouts: TestTimeouts,
    signal: AbortSignal,
  ): Promise<SchemaDiscoveryResult>;
}

export type SchemaDiscoverer = (target: ConnectionTarget, credential: TestCredential | undefined) => Promise<SchemaDiscoveryOutcome>;
