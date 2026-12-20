import assert from 'node:assert/strict';
import { test } from 'node:test';
import { mapSqlError } from './api-errors.js';

function procedureError(number: number, message: string) {
  return Object.assign(new Error(message), { number });
}

test('a validation error becomes a 400 with the procedure message and its number as code', () => {
  const mapped = mapSqlError(procedureError(51002, "Client code 'bad code!' is not valid."));
  assert.deepEqual(mapped, { statusCode: 400, error: "Client code 'bad code!' is not valid.", code: '51002' });
});

test('a not-found error becomes a 404 with the procedure message', () => {
  const mapped = mapSqlError(procedureError(51901, "Client '9' does not exist."));
  assert.deepEqual(mapped, { statusCode: 404, error: "Client '9' does not exist.", code: '51901' });
});

test('the blocks cover their whole ranges', () => {
  assert.equal(mapSqlError(procedureError(50999, 'below'))?.statusCode, undefined);
  assert.equal(mapSqlError(procedureError(51000, 'first validation'))?.statusCode, 400);
  assert.equal(mapSqlError(procedureError(51899, 'last validation'))?.statusCode, 400);
  assert.equal(mapSqlError(procedureError(51900, 'first not found'))?.statusCode, 404);
  assert.equal(mapSqlError(procedureError(51999, 'last not found'))?.statusCode, 404);
  assert.equal(mapSqlError(procedureError(52000, 'below the app block')), undefined);
});

test('errors outside the two blocks are not mapped', () => {
  assert.equal(mapSqlError(procedureError(50000, 'unmapped')), undefined);
  assert.equal(mapSqlError(procedureError(2627, 'Violation of UNIQUE KEY constraint')), undefined);
  assert.equal(mapSqlError(procedureError(52001, 'app error')), undefined);
  assert.equal(mapSqlError(new Error('connect ECONNREFUSED')), undefined);
  assert.equal(mapSqlError(undefined), undefined);
  assert.equal(mapSqlError('51002'), undefined);
});

test('the number and message are also read from the original error mssql wraps', () => {
  const error = Object.assign(new Error('Request failed'), {
    originalError: { info: { number: 51001, message: "Client code 'acme' is already in use." } },
  });
  assert.deepEqual(mapSqlError(error), { statusCode: 400, error: "Client code 'acme' is already in use.", code: '51001' });
});

test('a mapped error keeps the procedure wording, not a generic wrapper message', () => {
  const error = Object.assign(new Error('RequestError: something generic'), {
    originalError: { number: 51903, message: "Database '4' does not exist." },
  });
  assert.deepEqual(mapSqlError(error), { statusCode: 404, error: "Database '4' does not exist.", code: '51903' });
});

test('a mapped error without a message does not fall back to database details', () => {
  const mapped = mapSqlError(Object.assign(new Error(''), { number: 51002 }));
  assert.deepEqual(mapped, { statusCode: 400, error: '', code: '51002' });
});
