import assert from 'node:assert/strict';
import { test } from 'node:test';
import { extractApiError, isUnauthorized } from './api-error.ts';

test('the backend error message and code are used as they are', () => {
  assert.deepEqual(extractApiError(400, { error: "Client code 'acme' is already in use.", code: '51001' }), {
    status: 400,
    message: "Client code 'acme' is already in use.",
    code: '51001',
  });
  assert.deepEqual(extractApiError(404, { error: "Client '9' does not exist.", code: '51901' }), {
    status: 404,
    message: "Client '9' does not exist.",
    code: '51901',
  });
});

test('an error body without a code still carries the message', () => {
  assert.deepEqual(extractApiError(405, { error: 'Environments are fixed: they cannot be created or deleted.' }), {
    status: 405,
    message: 'Environments are fixed: they cannot be created or deleted.',
  });
});

test('referenced connections from a refused vault delete remain available to the page', () => {
  assert.deepEqual(
    extractApiError(409, {
      error: 'The secret is referenced by saved connections.',
      connections: [
        { connectionId: 7, connectionName: 'crm-reader' },
        { connectionId: 'invalid', connectionName: 'ignored' },
      ],
    }),
    {
      status: 409,
      message: 'The secret is referenced by saved connections.',
      connections: [{ connectionId: 7, connectionName: 'crm-reader' }],
    },
  );
});

test('an unexpected body falls back to a generic message for the status', () => {
  assert.deepEqual(extractApiError(401, undefined), { status: 401, message: 'Authentication required.' });
  assert.deepEqual(extractApiError(404, '<html>not found</html>'), { status: 404, message: 'The record was not found.' });
  assert.deepEqual(extractApiError(500, { detail: 'secret connection string' }), {
    status: 500,
    message: 'The request could not be completed.',
  });
  assert.deepEqual(extractApiError(502, null), { status: 502, message: 'The request could not be completed.' });
});

test('an empty message is not passed on as an explanation', () => {
  assert.deepEqual(extractApiError(400, { error: '   ' }), {
    status: 400,
    message: 'The request could not be completed.',
  });
});

test('only status 401 counts as an expired or missing session', () => {
  assert.equal(isUnauthorized(extractApiError(401, undefined)), true);
  assert.equal(isUnauthorized(extractApiError(400, { error: 'x' })), false);
});
