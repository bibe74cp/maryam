import { createHash, randomBytes } from 'node:crypto';

export const SESSION_COOKIE_NAME = 'maryam_session';

const TOKEN_BYTES = 32;

// The cookie carries this token; the database holds only its SHA-256 hash.
export function generateSessionToken(): string {
  return randomBytes(TOKEN_BYTES).toString('base64url');
}

export function hashSessionToken(token: string): Buffer {
  return createHash('sha256').update(token, 'utf8').digest();
}
