import {
  CREDENTIAL_MISSING,
  discoveryCredentialFromBody,
  operationCredentialFromBody,
  testCredentialFromBody,
  type FieldError,
  type JsonObject,
} from './connection-fields.js';
import type { ConfigurationStore, ConnectionRecord } from './configuration.js';
import { CredentialCiphertextError, type CredentialCipher } from './credential-encryption.js';
import type { TestCredential } from './connection-test/types.js';

type CredentialResult =
  | { credential: TestCredential | undefined; credentialCiphertext: Buffer | null }
  | { error: FieldError };

export async function connectionOperationCredential(
  cipher: CredentialCipher,
  store: ConfigurationStore,
  connection: ConnectionRecord,
  body: JsonObject,
  operation: 'test' | 'schema discovery',
): Promise<CredentialResult> {
  const { connectionName, authenticationMethod } = connection;
  const discovery = operation === 'schema discovery';
  const supplied = operationCredentialFromBody(connectionName, authenticationMethod, body, discovery);
  if ('error' in supplied) return supplied;
  if (authenticationMethod !== 'Secret') {
    return { credential: supplied.credential, credentialCiphertext: null };
  }

  if (supplied.credential?.kind === 'password') {
    return {
      credential: supplied.credential,
      credentialCiphertext: cipher.encrypt(supplied.credential.password),
    };
  }

  if (!connection.hasCredential) {
    const required = discovery
      ? discoveryCredentialFromBody(connectionName, authenticationMethod, body)
      : testCredentialFromBody(connectionName, authenticationMethod, body);
    return 'error' in required ? required : { credential: required.credential, credentialCiphertext: null };
  }

  const ciphertext = await store.getConnectionCredentialCiphertext(connection.connectionId);
  if (!ciphertext) {
    return {
      error: {
        code: CREDENTIAL_MISSING,
        error: `The saved password for connection '${connectionName}' is unavailable. Re-enter and save a password before retrying.`,
      },
    };
  }
  try {
    return {
      credential: { kind: 'password', password: cipher.decrypt(ciphertext) },
      credentialCiphertext: null,
    };
  } catch (error) {
    if (!(error instanceof CredentialCiphertextError)) throw error;
    return {
      error: {
        code: '51084',
        error: `The saved password for connection '${connectionName}' could not be decrypted. Re-enter and save a password before retrying.`,
      },
    };
  }
}
