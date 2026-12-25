import type { ApiResult } from './backend-client.ts';
import type { LocalSecretMetadata } from './configuration.ts';
import { fieldText } from './forms.ts';

const SECRET_NAME = /^[A-Za-z0-9._-]{1,128}$/;
const LOCAL_REFERENCE = /^keyvault:\/\/maryam-local\/[A-Za-z0-9._-]{1,128}$/;

export function isLocalSecretName(value: string): boolean {
  return SECRET_NAME.test(value);
}

export function isLocalVaultReference(value: string | null | undefined): boolean {
  return typeof value === 'string' && LOCAL_REFERENCE.test(value);
}

export function credentialReferenceFromForm(form: FormData, fallback: string): string {
  return fieldText(form, 'vaultSecretReference') || fallback;
}

export type VaultSaveFeedback =
  | { ok: true; metadata: LocalSecretMetadata }
  | { ok: false; status: number; message: string };

export async function saveVaultSecretForPage(
  save: (name: string, value: string) => Promise<ApiResult<LocalSecretMetadata>>,
  name: string,
  value: string,
): Promise<VaultSaveFeedback> {
  const result = await save(name, value);
  if (result.ok) return { ok: true, metadata: result.value };
  return {
    ok: false,
    status: result.error.status,
    message: value.length === 0 ? result.error.message : result.error.message.split(value).join('***'),
  };
}
