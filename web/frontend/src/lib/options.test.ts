import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  authenticationMethodOptions,
  bySortOrder,
  clientOptions,
  databaseRoleLabel,
  databaseRoleOptions,
  environmentOptions,
  serverSuggestions,
} from './options.ts';

test('clients are offered by code with their display name', () => {
  assert.deepEqual(clientOptions([{ clientId: 1, clientCode: 'acme', displayName: 'Acme Ltd' }]), [
    { value: 'acme', label: 'acme — Acme Ltd' },
  ]);
});

test('roles, environments and authentication methods offer exactly the allowed values', () => {
  assert.deepEqual(databaseRoleOptions().map((option) => option.value), ['WAREHOUSE', 'COMMON_LANDING']);
  assert.equal(databaseRoleLabel('WAREHOUSE'), 'Warehouse (WAREHOUSE)');
  assert.equal(databaseRoleLabel('COMMON_LANDING'), 'Common landing (COMMON_LANDING)');
  assert.equal(databaseRoleLabel('OTHER'), 'OTHER');
  assert.deepEqual(authenticationMethodOptions().map((option) => option.value), [
    'Secret',
    'ManagedIdentity',
    'Integrated',
  ]);
  assert.deepEqual(environmentOptions().map((option) => option.value), ['DEV', 'QA', 'PROD']);
});

test('stored environments are offered in sort order with their display names', () => {
  const stored = [
    { environmentCode: 'PROD', environmentName: 'Production', sortOrder: 3 },
    { environmentCode: 'DEV', environmentName: 'Development', sortOrder: 1 },
    { environmentCode: 'QA', environmentName: 'Quality', sortOrder: 2 },
  ];
  assert.deepEqual(bySortOrder(stored).map((environment) => environment.environmentCode), ['DEV', 'QA', 'PROD']);
  assert.deepEqual(environmentOptions(stored), [
    { value: 'DEV', label: 'DEV — Development' },
    { value: 'QA', label: 'QA — Quality' },
    { value: 'PROD', label: 'PROD — Production' },
  ]);
  // The stored array is not rearranged.
  assert.equal(stored[0].environmentCode, 'PROD');
});

test('server suggestions list each recorded server name once', () => {
  assert.deepEqual(
    serverSuggestions([
      { clientId: 1, clientCode: 'acme', serverName: 'sql-acme-01' },
      { clientId: 2, clientCode: 'zephyr', serverName: 'sql-acme-01' },
      { clientId: 3, clientCode: 'globex', serverName: 'sql-globex-01' },
    ]),
    [
      { value: 'sql-acme-01', label: 'server of client acme' },
      { value: 'sql-globex-01', label: 'server of client globex' },
    ],
  );
});
