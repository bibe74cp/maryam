import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loginLocation, safeNextPath } from './next-path.ts';

test('a local path with a query is kept', () => {
  assert.equal(safeNextPath('/clients?page=2'), '/clients?page=2');
  assert.equal(safeNextPath('/clients/1/edit'), '/clients/1/edit');
  assert.equal(safeNextPath('/'), '/');
});

test('addresses outside the site are replaced by the home page', () => {
  assert.equal(safeNextPath('https://evil.example/'), '/');
  assert.equal(safeNextPath('//evil.example/path'), '/');
  assert.equal(safeNextPath('javascript:alert(1)'), '/');
  assert.equal(safeNextPath('/\\evil.example'), '/');
  assert.equal(safeNextPath('/clients\\..\\evil'), '/');
  assert.equal(safeNextPath('clients'), '/');
  assert.equal(safeNextPath(''), '/');
  assert.equal(safeNextPath(null), '/');
  assert.equal(safeNextPath(undefined), '/');
});

test('control characters are refused', () => {
  assert.equal(safeNextPath('/clients\r\nX-Injected: 1'), '/');
  assert.equal(safeNextPath('/clients\u0000'), '/');
});

test('the login and logout routes are not used as destinations', () => {
  assert.equal(safeNextPath('/login'), '/');
  assert.equal(safeNextPath('/login?next=/clients'), '/');
  assert.equal(safeNextPath('/logout'), '/');
});

test('the login address remembers a requested page and omits the home page', () => {
  assert.equal(loginLocation('/'), '/login');
  assert.equal(loginLocation('/clients?page=2'), '/login?next=%2Fclients%3Fpage%3D2');
  assert.equal(loginLocation('https://evil.example/'), '/login');
});
