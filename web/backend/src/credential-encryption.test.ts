import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  createCredentialCipher,
  CredentialCiphertextError,
  CredentialEncryptionKeyError,
  parseCredentialEncryptionKey,
} from './credential-encryption.js';

const KEY_HEX = '42'.repeat(32);

test('parses a 32-byte hexadecimal encryption key', () => {
  assert.deepEqual(parseCredentialEncryptionKey(KEY_HEX), Buffer.alloc(32, 0x42));
});

test('rejects missing, malformed or incorrectly sized encryption keys without echoing them', () => {
  const malformed = '42'.repeat(31) + 'xz';
  for (const value of [undefined, '', '42'.repeat(31), malformed]) {
    assert.throws(() => parseCredentialEncryptionKey(value), CredentialEncryptionKeyError);
  }
  assert.throws(
    () => parseCredentialEncryptionKey(malformed),
    (error: unknown) => error instanceof Error && !error.message.includes(malformed),
  );
});

test('encrypts and decrypts passwords while generating a fresh nonce for each value', () => {
  const cipher = createCredentialCipher(parseCredentialEncryptionKey(KEY_HEX));
  const first = cipher.encrypt('  password with spaces  ');
  const second = cipher.encrypt('  password with spaces  ');

  assert.equal(cipher.decrypt(first), '  password with spaces  ');
  assert.equal(cipher.decrypt(second), '  password with spaces  ');
  assert.notDeepEqual(first, second);
});

test('rejects malformed, unsupported and tampered ciphertext with a safe error', () => {
  const cipher = createCredentialCipher(parseCredentialEncryptionKey(KEY_HEX));
  const envelope = cipher.encrypt('private-password');
  const tampered = Buffer.from(envelope);
  tampered[tampered.length - 1] ^= 1;

  for (const value of [Buffer.alloc(0), Buffer.from([2, ...envelope.subarray(1)]), tampered]) {
    assert.throws(() => cipher.decrypt(value), CredentialCiphertextError);
  }
});

test('rejects keys that are not exactly 32 bytes', () => {
  assert.throws(() => createCredentialCipher(Buffer.alloc(31)), CredentialEncryptionKeyError);
});
