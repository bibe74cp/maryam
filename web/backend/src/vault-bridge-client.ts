import {
  isValidLocalSecretName,
  localSecretReference,
  VaultInputError,
  VaultSecretNotFoundError,
  VaultUnavailableError,
  type LocalSecretMetadata,
  type LocalSecretVault,
} from './local-secret-vault.js';

type Fetcher = (input: string | URL, init?: RequestInit) => Promise<Response>;

interface VaultBridgeOptions {
  baseUrl: string;
  token: string;
  fetcher?: Fetcher;
}

function isMetadata(value: unknown): value is LocalSecretMetadata {
  if (value === null || typeof value !== 'object' || Array.isArray(value)) return false;
  const record = value as Record<string, unknown>;
  return (
    isValidLocalSecretName(record.name) &&
    record.reference === localSecretReference(record.name)
  );
}

export function createVaultBridgeClient({ baseUrl, token, fetcher = fetch }: VaultBridgeOptions): LocalSecretVault {
  let root: string;
  try {
    const url = new URL(baseUrl);
    if (url.protocol !== 'http:' && url.protocol !== 'https:') throw new Error();
    root = url.toString().replace(/\/+$/, '');
  } catch {
    throw new Error('VAULT_BRIDGE_URL must be a valid HTTP or HTTPS URL.');
  }

  async function request(path: string, method: string, body?: object): Promise<unknown> {
    if (!/^[A-Fa-f0-9]{64}$/.test(token)) throw new VaultUnavailableError('The local vault bridge is not configured.');
    let response: Response;
    try {
      response = await fetcher(`${root}${path}`, {
        method,
        headers: {
          authorization: `Bearer ${token}`,
          ...(body === undefined ? {} : { 'content-type': 'application/json' }),
        },
        ...(body === undefined ? {} : { body: JSON.stringify(body) }),
        cache: 'no-store',
        signal: AbortSignal.timeout(3000),
      });
    } catch {
      throw new VaultUnavailableError('The local vault bridge is unavailable.');
    }

    if (response.status === 404) throw new VaultSecretNotFoundError('The local secret was not found.');
    if (response.status === 400) throw new VaultInputError('The local vault rejected the request.');
    if (response.status === 401) throw new VaultUnavailableError('The local vault bridge rejected its configured authentication.');
    if (!response.ok) throw new VaultUnavailableError('The local vault bridge could not complete the operation.');

    try {
      return await response.json();
    } catch {
      throw new VaultUnavailableError('The local vault bridge returned an invalid response.');
    }
  }

  return {
    async list() {
      const response = await request('/api/vault', 'GET');
      if (response === null || typeof response !== 'object' || Array.isArray(response)) {
        throw new VaultUnavailableError('The local vault bridge returned an invalid response.');
      }
      const secrets = (response as Record<string, unknown>).secrets;
      if (!Array.isArray(secrets) || !secrets.every(isMetadata)) {
        throw new VaultUnavailableError('The local vault bridge returned invalid secret metadata.');
      }
      return secrets;
    },

    async save(name, value) {
      if (!isValidLocalSecretName(name)) throw new VaultInputError('Secret name is not valid.');
      if (typeof value !== 'string' || value.length === 0) throw new VaultInputError('Secret value is required.');
      const response = await request(`/api/vault/${encodeURIComponent(name)}`, 'PUT', { value });
      if (!isMetadata(response)) throw new VaultUnavailableError('The local vault bridge returned invalid secret metadata.');
      return response;
    },

    async resolve(name) {
      if (!isValidLocalSecretName(name)) throw new VaultInputError('Secret name is not valid.');
      const response = await request(`/api/vault/${encodeURIComponent(name)}`, 'GET');
      if (response === null || typeof response !== 'object' || Array.isArray(response)) {
        throw new VaultUnavailableError('The local vault bridge returned an invalid response.');
      }
      const value = (response as Record<string, unknown>).value;
      if (typeof value !== 'string') throw new VaultUnavailableError('The local vault bridge returned an invalid secret.');
      return value;
    },

    async delete(name) {
      if (!isValidLocalSecretName(name)) throw new VaultInputError('Secret name is not valid.');
      await request(`/api/vault/${encodeURIComponent(name)}`, 'DELETE');
      return true;
    },
  };
}
