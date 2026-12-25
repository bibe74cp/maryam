import assert from 'node:assert/strict';
import { test } from 'node:test';
import { credentialReferenceFromForm, isLocalSecretName, isLocalVaultReference, saveVaultSecretForPage } from './vault.ts';

test('local secret names follow the vault reference rules', () => {
  assert.equal(isLocalSecretName('crm.reader_1-prod'), true);
  assert.equal(isLocalSecretName(''), false);
  assert.equal(isLocalSecretName('../secret'), false);
  assert.equal(isLocalSecretName('secret name'), false);
});

test('local reference selection accepts only the local vault namespace and overrides the text fallback', () => {
  assert.equal(isLocalVaultReference('keyvault://maryam-local/crm-reader'), true);
  assert.equal(isLocalVaultReference('keyvault://other-vault/crm-reader'), false);
  const form = new FormData();
  form.set('vaultSecretReference', 'keyvault://maryam-local/crm-reader');
  assert.equal(credentialReferenceFromForm(form, 'keyvault://legacy/crm'), 'keyvault://maryam-local/crm-reader');
  form.set('vaultSecretReference', '');
  assert.equal(credentialReferenceFromForm(form, 'keyvault://legacy/crm'), 'keyvault://legacy/crm');
});

test('vault save feedback contains only metadata and redacts a value in an error', async () => {
  const value = 'secret-value-must-not-be-rendered';
  const saved = await saveVaultSecretForPage(async () => ({
    ok: true,
    value: { name: 'crm-reader', reference: 'keyvault://maryam-local/crm-reader' },
  }), 'crm-reader', value);
  assert.deepEqual(saved, {
    ok: true,
    metadata: { name: 'crm-reader', reference: 'keyvault://maryam-local/crm-reader' },
  });
  assert.equal(JSON.stringify(saved).includes(value), false);

  const failed = await saveVaultSecretForPage(async () => ({
    ok: false,
    error: { status: 503, message: `Bridge rejected ${value}` },
  }), 'crm-reader', value);
  assert.deepEqual(failed, { ok: false, status: 503, message: 'Bridge rejected ***' });
  assert.equal(JSON.stringify(failed).includes(value), false);
});
