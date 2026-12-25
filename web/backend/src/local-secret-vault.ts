export const LOCAL_VAULT_NAME = 'maryam-local';
export const MAX_SECRET_BYTES = 5120;
const SECRET_NAME = /^[A-Za-z0-9._-]{1,128}$/;

export interface LocalSecretMetadata {
  name: string;
  reference: string;
}

export interface LocalSecretVault {
  list(): Promise<LocalSecretMetadata[]>;
  save(name: string, value: string): Promise<LocalSecretMetadata>;
  resolve(name: string): Promise<string | undefined>;
  delete(name: string): Promise<boolean>;
}

export class VaultUnavailableError extends Error {}
export class VaultSecretNotFoundError extends Error {}
export class VaultInputError extends Error {}

export function isValidLocalSecretName(name: unknown): name is string {
  return typeof name === 'string' && SECRET_NAME.test(name);
}

export function localSecretReference(name: string): string {
  if (!isValidLocalSecretName(name)) throw new VaultInputError('Secret name is not valid.');
  return `keyvault://${LOCAL_VAULT_NAME}/${name}`;
}

export function localSecretNameFromReference(reference: string | null): string | undefined {
  if (reference === null) return undefined;
  const prefix = `keyvault://${LOCAL_VAULT_NAME}/`;
  if (!reference.startsWith(prefix)) return undefined;
  const name = reference.slice(prefix.length);
  return isValidLocalSecretName(name) ? name : undefined;
}
