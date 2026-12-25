import {
  CREDENTIAL_MISSING,
  discoveryCredentialFromBody,
  operationCredentialFromBody,
  testCredentialFromBody,
  type FieldError,
  type JsonObject,
} from './connection-fields.js';
import {
  localSecretNameFromReference,
  VaultSecretNotFoundError,
  VaultUnavailableError,
  type LocalSecretVault,
} from './local-secret-vault.js';
import type { TestCredential } from './connection-test/types.js';

type CredentialResult = { credential: TestCredential | undefined } | { error: FieldError };

export async function connectionOperationCredential(
  vault: LocalSecretVault | undefined,
  connectionName: string,
  authenticationMethod: string,
  credentialRef: string | null,
  body: JsonObject,
  operation: 'test' | 'schema discovery',
): Promise<CredentialResult> {
  const discovery = operation === 'schema discovery';
  const supplied = operationCredentialFromBody(connectionName, authenticationMethod, body, discovery);
  if ('error' in supplied || authenticationMethod !== 'Secret') return supplied;

  const secretName = localSecretNameFromReference(credentialRef);
  if (secretName === undefined) {
    if (supplied.credential) return supplied;
    return discovery
      ? discoveryCredentialFromBody(connectionName, authenticationMethod, body)
      : testCredentialFromBody(connectionName, authenticationMethod, body);
  }

  let unavailableReason = vault ? 'The local secret was not found.' : 'The local vault is not configured.';
  if (vault) {
    try {
      const password = await vault.resolve(secretName);
      if (password !== undefined && password.length > 0) {
        return { credential: { kind: 'password', password } };
      }
    } catch (error) {
      if (!(error instanceof VaultSecretNotFoundError || error instanceof VaultUnavailableError)) throw error;
      unavailableReason = error.message;
    }
  }

  if (supplied.credential) return supplied;
  return {
    error: {
      code: CREDENTIAL_MISSING,
      error: `The local secret '${secretName}' could not be resolved (${unavailableReason}). A transient password is required to ${operation} connection '${connectionName}'.`,
    },
  };
}
