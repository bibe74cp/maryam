import { Entry, findCredentials } from '@napi-rs/keyring';

export const CREDENTIAL_SERVICE = 'Maryam Local Vault';
export const MAX_SECRET_BYTES = 5120;
const SECRET_NAME = /^[A-Za-z0-9._-]{1,128}$/;

export class InvalidSecretError extends Error {}

function validateName(name) {
  if (typeof name !== 'string' || !SECRET_NAME.test(name)) {
    throw new InvalidSecretError('Secret name must contain 1 to 128 letters, numbers, dots, underscores or hyphens.');
  }
}

function validateValue(value) {
  if (typeof value !== 'string' || value.length === 0 || Buffer.byteLength(value, 'utf8') > MAX_SECRET_BYTES) {
    throw new InvalidSecretError(`Secret value must be text of 1 to ${MAX_SECRET_BYTES} UTF-8 bytes.`);
  }
}

export function localSecretReference(name) {
  validateName(name);
  return `keyvault://maryam-local/${name}`;
}

export function createCredentialStore({
  entryFor = (name) => new Entry(CREDENTIAL_SERVICE, name),
  enumerate = () => findCredentials(CREDENTIAL_SERVICE),
} = {}) {
  return {
    list() {
      return enumerate()
        .map(({ account }) => {
          validateName(account);
          return { name: account, reference: localSecretReference(account) };
        })
        .sort((left, right) => left.name.localeCompare(right.name));
    },

    save(name, value) {
      validateName(name);
      validateValue(value);
      entryFor(name).setPassword(value);
      return { name, reference: localSecretReference(name) };
    },

    resolve(name) {
      validateName(name);
      const value = entryFor(name).getPassword();
      return value === null ? undefined : value;
    },

    delete(name) {
      validateName(name);
      return entryFor(name).deletePassword();
    },
  };
}

export function isValidSecretName(name) {
  return typeof name === 'string' && SECRET_NAME.test(name);
}
