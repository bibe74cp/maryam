import { argon2, randomBytes, timingSafeEqual } from 'node:crypto';

export const MIN_PASSWORD_LENGTH = 12;

// Argon2id parameters encoded in every hash: 19 MiB memory, 2 passes, 1 lane, 16-byte salt, 32-byte tag.
const ALGORITHM = 'argon2id';
const VERSION = 'v=19';
const MEMORY_KIB = 19456;
const PASSES = 2;
const PARALLELISM = 1;
const SALT_BYTES = 16;
const TAG_BYTES = 32;

export class PasswordValidationError extends Error {
  constructor() {
    super(`The password must be at least ${MIN_PASSWORD_LENGTH} characters long.`);
    this.name = 'PasswordValidationError';
  }
}

function derive(
  password: string,
  salt: Buffer,
  memory: number,
  passes: number,
  parallelism: number,
  tagLength: number,
): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    argon2(
      ALGORITHM,
      {
        message: Buffer.from(password, 'utf8'),
        nonce: salt,
        parallelism,
        tagLength,
        memory,
        passes,
      },
      (error, derivedKey) => {
        if (error) reject(error);
        else resolve(derivedKey);
      },
    );
  });
}

function encodeBase64(buffer: Buffer): string {
  return buffer.toString('base64').replace(/=+$/, '');
}

function decodeBase64(text: string): Buffer | undefined {
  if (!/^[A-Za-z0-9+/]+$/.test(text)) return undefined;
  return Buffer.from(text, 'base64');
}

export function assertPasswordLength(password: string): void {
  if (typeof password !== 'string' || password.length < MIN_PASSWORD_LENGTH) {
    throw new PasswordValidationError();
  }
}

// Produces a PHC-style encoded hash: $argon2id$v=19$m=19456,t=2,p=1$<salt>$<hash>
export async function hashPassword(password: string): Promise<string> {
  assertPasswordLength(password);
  const salt = randomBytes(SALT_BYTES);
  const tag = await derive(password, salt, MEMORY_KIB, PASSES, PARALLELISM, TAG_BYTES);
  return `$${ALGORITHM}$${VERSION}$m=${MEMORY_KIB},t=${PASSES},p=${PARALLELISM}$${encodeBase64(salt)}$${encodeBase64(tag)}`;
}

interface ParsedHash {
  memory: number;
  passes: number;
  parallelism: number;
  salt: Buffer;
  tag: Buffer;
}

function parseHash(encoded: string): ParsedHash | undefined {
  if (typeof encoded !== 'string') return undefined;
  const parts = encoded.split('$');
  if (parts.length !== 6 || parts[0] !== '' || parts[1] !== ALGORITHM || parts[2] !== VERSION) return undefined;
  const parameters = /^m=(\d+),t=(\d+),p=(\d+)$/.exec(parts[3]);
  if (!parameters) return undefined;
  const salt = decodeBase64(parts[4]);
  const tag = decodeBase64(parts[5]);
  if (!salt || !tag || salt.length === 0 || tag.length === 0) return undefined;
  return {
    memory: Number(parameters[1]),
    passes: Number(parameters[2]),
    parallelism: Number(parameters[3]),
    salt,
    tag,
  };
}

// Returns false for a wrong password or a stored value that is not a valid encoded hash.
export async function verifyPassword(password: string, encoded: string): Promise<boolean> {
  if (typeof password !== 'string') return false;
  const parsed = parseHash(encoded);
  if (!parsed) return false;
  let tag: Buffer;
  try {
    tag = await derive(password, parsed.salt, parsed.memory, parsed.passes, parsed.parallelism, parsed.tag.length);
  } catch {
    return false;
  }
  return tag.length === parsed.tag.length && timingSafeEqual(tag, parsed.tag);
}
