// Reading connection values and test credentials from a JSON body. The rules themselves stay in the cfg procedures:
// here a missing or non-text field becomes null (or its documented default), so the procedure reports its own error.

import type { ConnectionInput, ConnectionValues } from './configuration.js';
import { isDatabaseEngine, type ConnectionTarget, type TestCredential } from './connection-test/types.js';

export type JsonObject = Record<string, unknown>;

export interface FieldError {
  code: string;
  error: string;
}

// The codes of the connection block used by the backend itself, not by a procedure.
export const PORT_NOT_VALID = '51029';
export const CREDENTIAL_MISSING = '51081';
export const CREDENTIAL_NOT_ALLOWED = '51082';

export const DEFAULT_DATABASE_ENGINE = 'SQL Server';

export function textField(body: JsonObject, name: string): string | null {
  const value = body[name];
  return typeof value === 'string' ? value : null;
}

// Left out, the documented default; given but not text, null, so the procedure names the invalid value.
function textFieldOrDefault(body: JsonObject, name: string, fallback: string): string | null {
  return body[name] === undefined ? fallback : textField(body, name);
}

// true, "true", "on" and "1" are yes; false, "false", "off" and "0" are no; anything else is the default.
function booleanField(body: JsonObject, name: string, fallback: boolean): boolean {
  const value = body[name];
  if (value === true || value === 1) return true;
  if (value === false || value === 0) return false;
  if (typeof value === 'string') {
    const text = value.trim().toLowerCase();
    if (text === 'true' || text === 'on' || text === '1') return true;
    if (text === 'false' || text === 'off' || text === '0') return false;
  }
  return fallback;
}

const MAX_INT = 2_147_483_647;

function portMessage(raw: string): string {
  return `Port '${raw}' is not valid: use a number from 1 to 65535, or none for the engine's default port.`;
}

// Missing, null or blank means the engine's default port. A whole number goes to the procedure, which checks the
// range; anything else is refused here with the procedure's code and wording.
function portField(body: JsonObject): { port: number | null } | { error: FieldError } {
  const value = body.port;
  if (value === undefined || value === null) return { port: null };
  if (typeof value === 'number' && Number.isInteger(value) && Math.abs(value) <= MAX_INT) return { port: value };
  if (typeof value === 'string') {
    const text = value.trim();
    if (text === '') return { port: null };
    if (/^-?\d{1,10}$/.test(text) && Math.abs(Number(text)) <= MAX_INT) return { port: Number(text) };
    return { error: { code: PORT_NOT_VALID, error: portMessage(text) } };
  }
  return { error: { code: PORT_NOT_VALID, error: portMessage(String(value)) } };
}

export function connectionValuesFromBody(body: JsonObject): { values: ConnectionValues } | { error: FieldError } {
  const port = portField(body);
  if ('error' in port) return port;
  return {
    values: {
      connectionName: textField(body, 'connectionName'),
      databaseEngine: textFieldOrDefault(body, 'databaseEngine', DEFAULT_DATABASE_ENGINE),
      serverName: textField(body, 'serverName'),
      port: port.port,
      databaseName: textField(body, 'databaseName'),
      authenticationMethod: textField(body, 'authenticationMethod'),
      loginName: textField(body, 'loginName'),
      credentialRef: textField(body, 'credentialRef'),
      requiresEncryption: booleanField(body, 'requiresEncryption', true),
      allowUntrustedCertificate: booleanField(body, 'allowUntrustedCertificate', false),
    },
  };
}

export function connectionInputFromBody(body: JsonObject): { input: ConnectionInput } | { error: FieldError } {
  const parsed = connectionValuesFromBody(body);
  if ('error' in parsed) return parsed;
  return { input: { clientCode: textField(body, 'clientCode'), ...parsed.values } };
}

// The non-secret parameters the tester needs. Called only on values the procedures accepted.
export function connectionTarget(values: ConnectionValues): ConnectionTarget {
  const databaseEngine = values.databaseEngine ?? DEFAULT_DATABASE_ENGINE;
  if (!isDatabaseEngine(databaseEngine)) throw new Error(`Database engine '${databaseEngine}' has no tester.`);
  return {
    databaseEngine,
    serverName: values.serverName ?? '',
    port: values.port,
    databaseName: values.databaseName === '' ? null : values.databaseName,
    authenticationMethod: values.authenticationMethod ?? '',
    loginName: values.loginName,
    requiresEncryption: values.requiresEncryption,
    allowUntrustedCertificate: values.allowUntrustedCertificate,
  };
}

function present(value: string | null): value is string {
  return value !== null && value !== '';
}

// The credential typed for one operation: password for Secret; domain, Windows user name and password for
// Integrated; nothing for ManagedIdentity. The password is taken exactly as sent: spaces may be part of it.
function credentialFromBody(
  connectionName: string,
  authenticationMethod: string,
  body: JsonObject,
  discovery: boolean,
  requireSecretPassword = true,
): { credential: TestCredential | undefined } | { error: FieldError } {
  const password = textField(body, 'password');
  const domain = textField(body, 'domain')?.trim() ?? null;
  const userName = textField(body, 'windowsUserName')?.trim() ?? null;
  const operation = discovery ? 'discover tables of' : 'test';
  const usedFor = discovery ? 'this operation' : 'this test';

  if (authenticationMethod === 'Secret') {
    if (present(domain) || present(userName)) {
      return {
        error: {
          code: CREDENTIAL_NOT_ALLOWED,
          error: discovery
            ? `Connection '${connectionName}' uses Secret authentication: give only a password for schema discovery, not a domain or Windows user name.`
            : `Connection '${connectionName}' uses Secret authentication: give only a password for its test, not a domain or Windows user name.`,
        },
      };
    }
    if (!present(password) && requireSecretPassword) {
      return {
        error: {
          code: CREDENTIAL_MISSING,
          error: `A password is needed to ${operation} connection '${connectionName}'. It is used for ${usedFor} only and never stored.`,
        },
      };
    }
    return { credential: present(password) ? { kind: 'password', password } : undefined };
  }

  if (authenticationMethod === 'Integrated') {
    if (!present(domain) || !present(userName) || !present(password)) {
      return {
        error: {
          code: CREDENTIAL_MISSING,
          error: `A domain, a Windows user name and a password are needed to ${operation} connection '${connectionName}' with integrated authentication. They are used for ${usedFor} only and never stored.`,
        },
      };
    }
    return { credential: { kind: 'windows', domain, userName, password } };
  }

  if (present(password) || present(domain) || present(userName)) {
    return {
      error: {
        code: CREDENTIAL_NOT_ALLOWED,
        error: discovery
          ? `Connection '${connectionName}' uses ${authenticationMethod} authentication, which takes no password or Windows account for schema discovery.`
          : `Connection '${connectionName}' uses ${authenticationMethod} authentication, which takes no password or Windows account for a test.`,
      },
    };
  }
  return { credential: undefined };
}

export function operationCredentialFromBody(
  connectionName: string,
  authenticationMethod: string,
  body: JsonObject,
  discovery: boolean,
): { credential: TestCredential | undefined } | { error: FieldError } {
  return credentialFromBody(connectionName, authenticationMethod, body, discovery, false);
}

export function testCredentialFromBody(
  connectionName: string,
  authenticationMethod: string,
  body: JsonObject,
): { credential: TestCredential | undefined } | { error: FieldError } {
  return credentialFromBody(connectionName, authenticationMethod, body, false);
}

export function discoveryCredentialFromBody(
  connectionName: string,
  authenticationMethod: string,
  body: JsonObject,
): { credential: TestCredential | undefined } | { error: FieldError } {
  return credentialFromBody(connectionName, authenticationMethod, body, true);
}
