import assert from 'node:assert/strict';
import { test } from 'node:test';
import type { ConnectionSourceRecord, DiscoveredTable, SchemaDiscoveryResponse } from './configuration.ts';
import {
  landingScopeForSelection,
  landingScopeForSchemaTable,
  parseSchemaDiscoveryState,
  parseSelectedSchemaTables,
  schemaTableIdentity,
  schemaTableScopeFieldName,
  selectedSchemaTablesForSource,
  supportsSchemaDiscoveryAuthentication,
} from './schema-browser.ts';

const tables: DiscoveredTable[] = [
  {
    schemaName: 'sales',
    tableName: 'Orders',
    columns: [{ columnName: 'OrderId', dataType: 'bigint', isNullable: false, ordinalPosition: 1, isPrimaryKey: true }],
  },
  {
    schemaName: 'archive',
    tableName: 'Orders',
    columns: [{ columnName: 'OrderId', dataType: 'integer', isNullable: false, ordinalPosition: 1, isPrimaryKey: false }],
  },
];

const discovery: SchemaDiscoveryResponse = {
  connectionFingerprint: 'fingerprint',
  databaseName: 'CRM',
  tables,
};

test('initial source selection matches schema-qualified identities and resets when another source is chosen', () => {
  const salesSource: ConnectionSourceRecord = {
    sourceId: 1,
    sourceName: 'Sales',
    sourceType: 'SQL Server',
    connectionId: 3,
    tables: [{ schemaName: 'sales', tableName: 'Orders', landingScope: 'COMMON' }],
  };
  const archiveSource: ConnectionSourceRecord = {
    sourceId: 2,
    sourceName: 'Archive',
    sourceType: 'SQL Server',
    connectionId: 3,
    tables: [{ schemaName: 'archive', tableName: 'Orders', landingScope: 'ENVIRONMENT' }],
  };

  const salesSelection = selectedSchemaTablesForSource(tables, salesSource);
  assert.deepEqual([...salesSelection], [schemaTableIdentity('sales', 'Orders')]);
  const archiveSelection = selectedSchemaTablesForSource(tables, archiveSource);
  assert.deepEqual([...archiveSelection], [schemaTableIdentity('archive', 'Orders')]);
  assert.notDeepEqual([...salesSelection], [...archiveSelection]);
  assert.deepEqual([...selectedSchemaTablesForSource(tables, undefined)], []);
  assert.equal(landingScopeForSchemaTable('archive', 'Orders', archiveSource), 'ENVIRONMENT');
  assert.equal(landingScopeForSchemaTable('sales', 'Orders', archiveSource), undefined);
  assert.deepEqual(landingScopeForSelection('archive', 'Orders', archiveSource), {
    scope: 'ENVIRONMENT',
    retained: true,
  });
  assert.deepEqual(landingScopeForSelection('sales', 'Orders', salesSource), { scope: 'COMMON', retained: true });
  assert.deepEqual(landingScopeForSelection('sales', 'Orders', undefined), { scope: 'COMMON', retained: false });
  assert.deepEqual(landingScopeForSelection('sales', 'Orders', undefined, 'ENVIRONMENT'), {
    scope: 'ENVIRONMENT',
    retained: false,
  });
  assert.equal(schemaTableScopeFieldName('sales', 'Orders'), 'landingScope:["sales","Orders"]');
  assert.equal(supportsSchemaDiscoveryAuthentication('Secret'), true);
  assert.equal(supportsSchemaDiscoveryAuthentication('Integrated'), true);
  assert.equal(supportsSchemaDiscoveryAuthentication('ManagedIdentity'), false);
});

test('posted selection tuples preserve same-named tables in different schemas and reject forged or duplicate identities', () => {
  assert.deepEqual(
    parseSelectedSchemaTables(
      [JSON.stringify(['sales', 'Orders']), JSON.stringify(['archive', 'Orders'])],
      tables,
    ),
    [
      { schemaName: 'sales', tableName: 'Orders' },
      { schemaName: 'archive', tableName: 'Orders' },
    ],
  );
  assert.equal(parseSelectedSchemaTables([JSON.stringify(['missing', 'Orders'])], tables), undefined);
  assert.equal(parseSelectedSchemaTables([JSON.stringify(['sales', 'Orders']), JSON.stringify(['sales', 'Orders'])], tables), undefined);
});

test('discovery state is validated when carried through a form post', () => {
  assert.deepEqual(parseSchemaDiscoveryState(JSON.stringify(discovery)), discovery);
  assert.deepEqual(parseSchemaDiscoveryState(JSON.stringify({ ...discovery, tables: [] })), {
    ...discovery,
    tables: [],
  });
  assert.equal(parseSchemaDiscoveryState('{'), undefined);
  assert.equal(
    parseSchemaDiscoveryState(
      JSON.stringify({
        ...discovery,
        tables: [{ schemaName: 'sales', tableName: 'Orders', columns: [{ ...tables[0]?.columns[0], ordinalPosition: 0 }] }],
      }),
    ),
    undefined,
  );
});
