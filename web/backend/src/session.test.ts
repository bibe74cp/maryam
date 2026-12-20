import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { test } from 'node:test';
import { SESSION_COOKIE_NAME, generateSessionToken, hashSessionToken } from './session.js';

test('the session cookie is named maryam_session', () => {
  assert.equal(SESSION_COOKIE_NAME, 'maryam_session');
});

test('a session token is 32 random bytes encoded as base64url', () => {
  const token = generateSessionToken();
  assert.match(token, /^[A-Za-z0-9_-]{43}$/);
  assert.equal(Buffer.from(token, 'base64url').length, 32);
});

test('session tokens are different each time', () => {
  const tokens = new Set(Array.from({ length: 20 }, generateSessionToken));
  assert.equal(tokens.size, 20);
});

test('the session hash is the SHA-256 of the token as 32 bytes', () => {
  const token = generateSessionToken();
  const hash = hashSessionToken(token);
  assert.equal(Buffer.isBuffer(hash), true);
  assert.equal(hash.length, 32);
  assert.equal(hash.toString('hex'), createHash('sha256').update(token, 'utf8').digest('hex'));
});

test('the session hash does not contain the token', () => {
  const token = generateSessionToken();
  const hash = hashSessionToken(token);
  assert.equal(hash.toString('base64url').includes(token), false);
  assert.equal(hash.toString('hex').includes(token), false);
});
