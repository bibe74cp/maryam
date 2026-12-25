import assert from 'node:assert/strict';
import { test } from 'node:test';
import { clientDatabasePaths, clientPaths, connectionPaths, environmentPaths, parseId, serverPaths } from './records.ts';

test('only positive whole numbers are record identifiers', () => {
  assert.equal(parseId('1'), 1);
  assert.equal(parseId('42'), 42);
  assert.equal(parseId('0'), undefined);
  assert.equal(parseId('-3'), undefined);
  assert.equal(parseId('1.5'), undefined);
  assert.equal(parseId('1a'), undefined);
  assert.equal(parseId(' 1'), undefined);
  assert.equal(parseId(''), undefined);
  assert.equal(parseId(undefined), undefined);
  assert.equal(parseId('99999999999999999999'), undefined);
});

test('record pages follow the list, detail, edit, delete pattern', () => {
  assert.equal(clientPaths.list, '/clients');
  assert.equal(clientPaths.detail(7), '/clients/7');
  assert.equal(clientPaths.edit(7), '/clients/7/edit');
  assert.equal(clientPaths.remove(7), '/clients/7/delete');

  assert.equal(serverPaths.detail(3), '/servers/3');
  assert.equal(clientDatabasePaths.edit(5), '/client-databases/5/edit');
  assert.equal(connectionPaths.remove(9), '/connections/9/delete');
  assert.equal(connectionPaths.tables(9), '/connections/9/tables');
});

test('environment pages are keyed by code and offer no create or delete address', () => {
  assert.equal(environmentPaths.list, '/environments');
  assert.equal(environmentPaths.detail('DEV'), '/environments/DEV');
  assert.equal(environmentPaths.edit('PROD'), '/environments/PROD/edit');
  assert.equal('remove' in environmentPaths, false);
});
