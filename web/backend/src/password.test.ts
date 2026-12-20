import assert from 'node:assert/strict';
import { test } from 'node:test';
import { MIN_PASSWORD_LENGTH, PasswordValidationError, hashPassword, verifyPassword } from './password.js';

const password = 'correct horse battery staple';

test('a password verifies against its own hash', async () => {
  const hash = await hashPassword(password);
  assert.equal(await verifyPassword(password, hash), true);
});

test('a wrong password is rejected', async () => {
  const hash = await hashPassword(password);
  assert.equal(await verifyPassword(`${password}!`, hash), false);
  assert.equal(await verifyPassword('', hash), false);
});

test('the same password hashed twice gives different hashes', async () => {
  const first = await hashPassword(password);
  const second = await hashPassword(password);
  assert.notEqual(first, second);
  assert.equal(await verifyPassword(password, first), true);
  assert.equal(await verifyPassword(password, second), true);
});

test('the encoded value has the PHC-style Argon2id format and holds no plaintext', async () => {
  const hash = await hashPassword(password);
  assert.match(hash, /^\$argon2id\$v=19\$m=19456,t=2,p=1\$[A-Za-z0-9+/]{22}\$[A-Za-z0-9+/]{43}$/);
  assert.equal(hash.includes(password), false);
});

test('a password shorter than the minimum is rejected', async () => {
  const short = 'a'.repeat(MIN_PASSWORD_LENGTH - 1);
  await assert.rejects(hashPassword(short), (error: unknown) => {
    assert.ok(error instanceof PasswordValidationError);
    assert.match(error.message, /12 characters/);
    return true;
  });
});

test('a password of exactly the minimum length is accepted', async () => {
  const minimum = 'b'.repeat(MIN_PASSWORD_LENGTH);
  const hash = await hashPassword(minimum);
  assert.equal(await verifyPassword(minimum, hash), true);
});

test('a malformed stored hash is rejected without throwing', async () => {
  for (const stored of ['', 'not-a-hash', '$argon2id$v=19$m=19456,t=2,p=1$onlysalt', '$argon2i$v=19$m=19456,t=2,p=1$AAAA$AAAA']) {
    assert.equal(await verifyPassword(password, stored), false);
  }
});
