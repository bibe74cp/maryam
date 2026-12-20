import assert from 'node:assert/strict';
import { test } from 'node:test';
import { DEFAULT_SESSION_TTL_HOURS, readDatabaseConfig, readSessionTtlHours } from './config.js';

test('the session lifetime defaults to 8 hours when unset or blank', () => {
  assert.equal(DEFAULT_SESSION_TTL_HOURS, 8);
  assert.equal(readSessionTtlHours({}), 8);
  assert.equal(readSessionTtlHours({ SESSION_TTL_HOURS: '' }), 8);
  assert.equal(readSessionTtlHours({ SESSION_TTL_HOURS: '  ' }), 8);
});

test('a positive session lifetime is read from the environment', () => {
  assert.equal(readSessionTtlHours({ SESSION_TTL_HOURS: '12' }), 12);
  assert.equal(readSessionTtlHours({ SESSION_TTL_HOURS: '0.5' }), 0.5);
});

test('a session lifetime that is not a positive number is rejected', () => {
  for (const value of ['abc', '0', '-2', 'Infinity', 'NaN', '8h']) {
    assert.throws(() => readSessionTtlHours({ SESSION_TTL_HOURS: value }), /SESSION_TTL_HOURS must be a positive number/);
  }
});

test('the database configuration falls back to the development defaults', () => {
  assert.deepEqual(readDatabaseConfig({}), {
    host: 'localhost',
    port: 1433,
    user: 'sa',
    password: '',
    database: 'Maryam',
  });
});
