// Turns a driver error into one failure category and a message without secrets.
// Driver errors nest (mssql wraps tedious, which wraps Node socket and TLS errors; AggregateError lists several
// addresses), so every level is inspected: codes, SQL Server error numbers, PostgreSQL SQLSTATEs and messages.

import type { DatabaseEngine, FailureCategory } from './types.js';

export const MAX_MESSAGE_LENGTH = 400;

const TLS_CODES = new Set([
  'DEPTH_ZERO_SELF_SIGNED_CERT',
  'SELF_SIGNED_CERT_IN_CHAIN',
  'UNABLE_TO_VERIFY_LEAF_SIGNATURE',
  'UNABLE_TO_GET_ISSUER_CERT',
  'UNABLE_TO_GET_ISSUER_CERT_LOCALLY',
  'CERT_HAS_EXPIRED',
  'CERT_NOT_YET_VALID',
  'CERT_UNTRUSTED',
  'CERT_SIGNATURE_FAILURE',
  'ERR_TLS_CERT_ALTNAME_INVALID',
  'EPROTO',
  // tedious: the server refused or does not offer encryption.
  'EENCRYPT',
]);

const UNREACHABLE_CODES = new Set(['ENOTFOUND', 'EAI_AGAIN', 'ECONNREFUSED', 'EHOSTUNREACH', 'ENETUNREACH', 'ECONNRESET', 'EADDRNOTAVAIL']);

const TIMEOUT_CODES = new Set(['ETIMEOUT', 'ETIMEDOUT']);

function isTlsCode(code: string): boolean {
  return TLS_CODES.has(code) || code.startsWith('ERR_TLS_') || code.startsWith('ERR_SSL_');
}

const TLS_MESSAGE = /certificate|self[- ]signed|\bSSL\b|\bTLS\b|does not support SSL|encryption/i;
const TIMEOUT_MESSAGE = /timeout|timed out/i;

interface ErrorFacts {
  codes: string[];
  numbers: number[];
  messages: string[];
}

// Collects codes, numbers and messages from the error and everything it wraps, without following cycles.
function collectFacts(error: unknown): ErrorFacts {
  const facts: ErrorFacts = { codes: [], numbers: [], messages: [] };
  const seen = new Set<unknown>();
  const pending: unknown[] = [error];
  while (pending.length > 0) {
    const current = pending.pop();
    if (current === null || typeof current !== 'object' || seen.has(current)) continue;
    seen.add(current);
    const record = current as Record<string, unknown>;
    if (typeof record.code === 'string') facts.codes.push(record.code);
    if (typeof record.number === 'number') facts.numbers.push(record.number);
    if (typeof record.message === 'string') facts.messages.push(record.message);
    for (const key of ['originalError', 'cause', 'info']) pending.push(record[key]);
    if (Array.isArray(record.errors)) pending.push(...record.errors);
    if (Array.isArray(record.precedingErrors)) pending.push(...record.precedingErrors);
  }
  return facts;
}

export function categorize(engine: DatabaseEngine, error: unknown): FailureCategory {
  const { codes, numbers, messages } = collectFacts(error);
  const anyMessage = (pattern: RegExp) => messages.some((message) => pattern.test(message));

  if (engine === 'SQL Server') {
    // 4060 says "Cannot open database ... The login failed.": checked before the login failure.
    if (numbers.includes(4060) || anyMessage(/Cannot open database/i)) return 'DatabaseNotFound';
    if (numbers.includes(18456) || anyMessage(/Login failed/i)) return 'LoginFailed';
  } else {
    if (codes.includes('3D000')) return 'DatabaseNotFound';
    if (codes.includes('28P01') || codes.includes('28000')) return 'LoginFailed';
  }

  // TLS problems surface wrapped in socket errors, so they are recognized before the network categories.
  if (codes.some(isTlsCode) || anyMessage(TLS_MESSAGE)) return 'Encryption';
  if (codes.some((code) => TIMEOUT_CODES.has(code)) || anyMessage(TIMEOUT_MESSAGE)) return 'Timeout';
  if (codes.some((code) => UNREACHABLE_CODES.has(code))) return 'Unreachable';
  // tedious reports any other failure to open the socket as ESOCKET.
  if (engine === 'SQL Server' && codes.includes('ESOCKET')) return 'Unreachable';
  return 'Other';
}

// The driver's own message, from the outermost level that has one.
export function driverMessage(error: unknown): string {
  const { messages } = collectFacts(error);
  return messages.find((message) => message.trim().length > 0) ?? 'The connection test failed.';
}

// Every way a secret could appear in a driver message: as typed, and URL-encoded as in a connection string.
function secretForms(secrets: readonly string[]): string[] {
  const forms = new Set<string>();
  for (const secret of secrets) {
    if (secret.length === 0) continue;
    forms.add(secret);
    forms.add(encodeURIComponent(secret));
  }
  // Longest first, so a secret that contains another is replaced whole.
  return [...forms].sort((a, b) => b.length - a.length);
}

function replaceIgnoringCase(text: string, search: string, replacement: string): string {
  const escaped = search.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  return text.replace(new RegExp(escaped, 'gi'), () => replacement);
}

// Replaces every supplied secret with ***, flattens whitespace and cuts to MAX_MESSAGE_LENGTH characters.
// Secrets are replaced before the cut, so no part of one can survive at the end.
export function sanitizeMessage(message: string, secrets: readonly string[]): string {
  let text = message;
  for (const form of secretForms(secrets)) text = replaceIgnoringCase(text, form, '***');
  text = text.replace(/\s+/g, ' ').trim();
  if (text.length > MAX_MESSAGE_LENGTH) text = `${text.slice(0, MAX_MESSAGE_LENGTH - 1)}…`;
  return text;
}

export interface FailureContext {
  // The login name of a Secret connection: not a secret, and shown to help the user.
  loginName: string | null;
  databaseName: string | null;
}

// A fixed text for each known category, so a driver message never reaches the user for them; Other keeps the
// sanitized driver message, which is what helps a user diagnose an unexpected failure.
export function failureMessage(category: FailureCategory, context: FailureContext, error: unknown, secrets: readonly string[]): string {
  switch (category) {
    case 'Unreachable':
      return 'The server could not be reached: check the server name and port, and that the server accepts connections from the Maryam backend.';
    case 'LoginFailed':
      return sanitizeMessage(
        context.loginName ? `The server refused the login for user '${context.loginName}'.` : 'The server refused the login.',
        secrets,
      );
    case 'DatabaseNotFound':
      return sanitizeMessage(
        context.databaseName
          ? `The database '${context.databaseName}' does not exist on the server, or the login cannot open it.`
          : 'The database does not exist on the server, or the login cannot open it.',
        secrets,
      );
    case 'Timeout':
      return 'The server did not answer within the time limit.';
    case 'Encryption':
      return 'The encrypted connection could not be set up: the server certificate is not trusted, or the server does not support encryption. Check the encryption options.';
    case 'UnsupportedAuthentication':
      return 'This authentication method cannot be tested yet.';
    case 'Other':
      return sanitizeMessage(driverMessage(error), secrets);
  }
}
