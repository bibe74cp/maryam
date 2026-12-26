import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';

const ALGORITHM = 'aes-256-gcm';
const KEY_BYTES = 32;
const NONCE_BYTES = 12;
const TAG_BYTES = 16;
const VERSION = 1;
const ENVELOPE_HEADER_BYTES = 1 + NONCE_BYTES + TAG_BYTES;

export class CredentialEncryptionKeyError extends Error {
  constructor() {
    super('CONNECTION_CREDENTIAL_ENCRYPTION_KEY must be 64 hexadecimal characters (32 bytes).');
    this.name = 'CredentialEncryptionKeyError';
  }
}

export class CredentialCiphertextError extends Error {
  constructor() {
    super('The stored connection credential is invalid or could not be decrypted.');
    this.name = 'CredentialCiphertextError';
  }
}

export interface CredentialCipher {
  encrypt(password: string): Buffer;
  decrypt(envelope: Buffer): string;
}

export function parseCredentialEncryptionKey(raw: string | undefined): Buffer {
  if (raw === undefined || !/^[\da-fA-F]{64}$/.test(raw)) {
    throw new CredentialEncryptionKeyError();
  }
  return Buffer.from(raw, 'hex');
}

export function createCredentialCipher(key: Buffer): CredentialCipher {
  if (!Buffer.isBuffer(key) || key.length !== KEY_BYTES) {
    throw new CredentialEncryptionKeyError();
  }
  const stableKey = Buffer.from(key);

  return {
    encrypt(password: string): Buffer {
      const nonce = randomBytes(NONCE_BYTES);
      const version = Buffer.from([VERSION]);
      const cipher = createCipheriv(ALGORITHM, stableKey, nonce);
      cipher.setAAD(version);
      const ciphertext = Buffer.concat([cipher.update(password, 'utf8'), cipher.final()]);
      return Buffer.concat([version, nonce, cipher.getAuthTag(), ciphertext]);
    },

    decrypt(envelope: Buffer): string {
      if (!Buffer.isBuffer(envelope) || envelope.length < ENVELOPE_HEADER_BYTES || envelope[0] !== VERSION) {
        throw new CredentialCiphertextError();
      }

      const version = envelope.subarray(0, 1);
      const nonce = envelope.subarray(1, 1 + NONCE_BYTES);
      const tag = envelope.subarray(1 + NONCE_BYTES, ENVELOPE_HEADER_BYTES);
      const ciphertext = envelope.subarray(ENVELOPE_HEADER_BYTES);

      try {
        const decipher = createDecipheriv(ALGORITHM, stableKey, nonce);
        decipher.setAAD(version);
        decipher.setAuthTag(tag);
        return Buffer.concat([decipher.update(ciphertext), decipher.final()]).toString('utf8');
      } catch {
        throw new CredentialCiphertextError();
      }
    },
  };
}
