import assert from 'node:assert/strict';
import { test } from 'node:test';
import { categorize, failureMessage, MAX_MESSAGE_LENGTH, sanitizeMessage } from './categorize.js';
import { postgresErrors, sqlServerErrors } from './recorded-errors.js';

test('recorded SQL Server errors fall into their categories', () => {
  assert.equal(categorize('SQL Server', sqlServerErrors.loginFailed), 'LoginFailed');
  assert.equal(categorize('SQL Server', sqlServerErrors.databaseNotFound), 'DatabaseNotFound');
  assert.equal(categorize('SQL Server', sqlServerErrors.unknownHost), 'Unreachable');
  assert.equal(categorize('SQL Server', sqlServerErrors.connectionRefused), 'Unreachable');
  assert.equal(categorize('SQL Server', sqlServerErrors.timeout), 'Timeout');
  assert.equal(categorize('SQL Server', sqlServerErrors.untrustedCertificate), 'Encryption');
  assert.equal(categorize('SQL Server', sqlServerErrors.other), 'Other');
});

test('recorded PostgreSQL errors fall into their categories', () => {
  assert.equal(categorize('PostgreSQL', postgresErrors.loginFailed), 'LoginFailed');
  assert.equal(categorize('PostgreSQL', postgresErrors.databaseNotFound), 'DatabaseNotFound');
  assert.equal(categorize('PostgreSQL', postgresErrors.unknownHost), 'Unreachable');
  assert.equal(categorize('PostgreSQL', postgresErrors.connectionRefused), 'Unreachable');
  assert.equal(categorize('PostgreSQL', postgresErrors.timeout), 'Timeout');
  assert.equal(categorize('PostgreSQL', postgresErrors.noSsl), 'Encryption');
  assert.equal(categorize('PostgreSQL', postgresErrors.untrustedCertificate), 'Encryption');
  assert.equal(categorize('PostgreSQL', postgresErrors.other), 'Other');
});

test('a TLS error code anywhere in the chain wins over the socket error that wraps it', () => {
  const wrapped = Object.assign(new Error('Failed to connect'), {
    code: 'ESOCKET',
    originalError: Object.assign(new Error('x'), { cause: Object.assign(new Error('y'), { code: 'ERR_TLS_CERT_ALTNAME_INVALID' }) }),
  });
  assert.equal(categorize('SQL Server', wrapped), 'Encryption');
});

test('values that are not errors are Other', () => {
  for (const value of [undefined, null, 'boom', 42, {}]) assert.equal(categorize('SQL Server', value), 'Other');
});

test('a password is removed wherever it appears in a message', () => {
  const password = 'S3cr3t-Pa$$word';
  const messages = [
    `${password} at the start`,
    `in the middle ${password} of the text`,
    `at the end ${password}`,
    `twice ${password} and ${password}`,
    `in another case ${password.toUpperCase()}`,
    `url-encoded postgres://user:${encodeURIComponent(password)}@host/db`,
    `glued${password}glued`,
  ];
  for (const message of messages) {
    const sanitized = sanitizeMessage(message, [password]);
    assert.equal(sanitized.toLowerCase().includes(password.toLowerCase()), false, sanitized);
    assert.equal(sanitized.includes(encodeURIComponent(password)), false, sanitized);
    assert.match(sanitized, /\*\*\*/);
  }
});

test('a password with regular expression characters is replaced literally', () => {
  assert.equal(sanitizeMessage('a.b*c and axbxc', ['a.b*c']), '*** and axbxc');
});

test('every supplied secret is removed, and empty secrets are ignored', () => {
  assert.equal(sanitizeMessage("Login failed for user 'CORP\\alice' with hunter2", ['hunter2', 'alice', 'CORP\\alice', '']), "Login failed for user '***' with ***");
});

test('a message is cut to the limit after secrets are removed, so no part of one survives the cut', () => {
  const password = 'abcdefghij-SECRET';
  const message = `${'x'.repeat(MAX_MESSAGE_LENGTH - 5)}${password} tail`;
  const sanitized = sanitizeMessage(message, [password]);
  assert.ok(sanitized.length <= MAX_MESSAGE_LENGTH);
  assert.equal(sanitized.includes('abcde'), false);
});

test('whitespace is flattened', () => {
  assert.equal(sanitizeMessage('  line one\r\n\tline two  ', []), 'line one line two');
});

test('known categories use fixed texts; Other keeps the sanitized driver message', () => {
  const password = 'Wrong-Pa55word-XYZ';
  const driver = Object.assign(new Error(`password ${password} rejected`), { code: '28P01' });
  const context = { loginName: 'shop_reader', databaseName: 'shop' };

  assert.equal(failureMessage('LoginFailed', context, driver, [password]), "The server refused the login for user 'shop_reader'.");
  assert.equal(failureMessage('LoginFailed', { loginName: null, databaseName: null }, driver, [password]), 'The server refused the login.');
  assert.match(failureMessage('DatabaseNotFound', context, driver, [password]), /The database 'shop' does not exist/);
  for (const category of ['Unreachable', 'Timeout', 'Encryption', 'UnsupportedAuthentication'] as const) {
    const message = failureMessage(category, context, driver, [password]);
    assert.equal(message.includes('rejected'), false, category);
    assert.equal(message.includes(password), false, category);
  }
  assert.equal(failureMessage('Other', context, driver, [password]), 'password *** rejected');
});
