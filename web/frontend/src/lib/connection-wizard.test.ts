import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  allowedMethods,
  checkStep,
  credentialFieldsFor,
  emptyWizardValues,
  hiddenFields,
  normalizeForMethod,
  parseAction,
  parseStep,
  saveNote,
  STEP_FIELDS,
  stepForErrorCode,
  testCredentialFromRequest,
  wizardValuesFromRequest,
  withoutTestCredential,
} from './connection-wizard.ts';

function form(entries: Record<string, string>): FormData {
  const data = new FormData();
  for (const [name, value] of Object.entries(entries)) data.set(name, value);
  return data;
}

const filled = {
  ...emptyWizardValues(),
  clientCode: 'acme',
  connectionName: 'crm',
  databaseEngine: 'PostgreSQL',
  serverName: 'pg-acme-01',
  port: '5432',
  databaseName: 'crm',
  authenticationMethod: 'Secret',
  loginName: 'crm_reader',
  credentialRef: 'keyvault://vault/crm',
  requiresEncryption: false,
  allowUntrustedCertificate: true,
};

test('steps and actions are read from the form, with safe fallbacks', () => {
  assert.equal(parseStep('3'), 3);
  assert.equal(parseStep('9'), 1);
  assert.equal(parseStep(null), 1);
  assert.deepEqual(parseAction('back'), { kind: 'back' });
  assert.deepEqual(parseAction('test'), { kind: 'test' });
  assert.deepEqual(parseAction('save'), { kind: 'save' });
  assert.deepEqual(parseAction('goto-2'), { kind: 'goto', step: 2 });
  assert.deepEqual(parseAction('goto-7'), { kind: 'next' });
  assert.deepEqual(parseAction(''), { kind: 'next' });
});

test('every value travels as a hidden field on the steps that do not edit it', () => {
  for (const step of [1, 2, 3, 4] as const) {
    const names = hiddenFields(filled, step).map((field) => field.name);
    for (const own of STEP_FIELDS[step]) assert.equal(names.includes(own), false, `step ${step} edits ${own}`);
    assert.equal(names.length + STEP_FIELDS[step].length, Object.keys(filled).length, `step ${step}`);
  }
  assert.deepEqual(
    hiddenFields(filled, 3).filter((field) => field.name === 'requiresEncryption' || field.name === 'port'),
    [
      { name: 'port', value: '5432' },
      { name: 'requiresEncryption', value: 'false' },
    ],
  );
});

test('values carried through hidden fields come back unchanged, booleans included', () => {
  for (const step of [1, 2, 3, 4] as const) {
    const posted: Record<string, string> = {};
    for (const field of hiddenFields(filled, step)) posted[field.name] = field.value;
    // The step's own fields as the browser sends them: text as typed, a ticked checkbox as "on", an unticked one not at all.
    for (const name of STEP_FIELDS[step]) {
      const value = filled[name];
      if (typeof value === 'boolean') {
        if (value) posted[name] = 'on';
      } else posted[name] = value;
    }
    assert.deepEqual(wizardValuesFromRequest(form(posted)), filled, `step ${step}`);
  }
});

test('a selected local vault secret becomes the carried credential reference', () => {
  const selected = wizardValuesFromRequest(form({
    ...Object.fromEntries(hiddenFields(filled, 3).map((field) => [field.name, field.value])),
    authenticationMethod: 'Secret',
    loginName: 'crm_reader',
    credentialRef: '',
    vaultSecretReference: 'keyvault://maryam-local/crm-reader',
  }));
  assert.equal(selected.credentialRef, 'keyvault://maryam-local/crm-reader');
  assert.equal(hiddenFields(selected, 4).find((field) => field.name === 'credentialRef')?.value, selected.credentialRef);
  assert.equal(checkStep(3, { ...selected, credentialRef: '' })?.message, 'Select a saved local secret or enter a credential reference.');
});

test('no password or Windows account ever appears in a carried or re-rendered value set', () => {
  const posted = form({
    ...Object.fromEntries(hiddenFields(filled, 4).map((field) => [field.name, field.value])),
    password: 'hunter2-secret',
    domain: 'CORP',
    windowsUserName: 'alice',
  });
  const values = wizardValuesFromRequest(posted);
  for (const step of [1, 2, 3, 4] as const) {
    const hidden = JSON.stringify(hiddenFields(values, step));
    for (const secret of ['hunter2-secret', 'CORP', 'alice', 'password', 'windowsUserName']) {
      assert.equal(hidden.includes(secret), false, `step ${step} carries ${secret}`);
    }
  }
  assert.equal(JSON.stringify(values).includes('hunter2-secret'), false);
  assert.deepEqual(withoutTestCredential({ a: 1, password: 'x', domain: 'y', windowsUserName: 'z' }), { a: 1 });
});

test('the light checks name the first problem of a step', () => {
  assert.equal(checkStep(1, { ...filled, clientCode: '' })?.message, 'Choose a client.');
  assert.equal(checkStep(1, { ...filled, connectionName: '' })?.message, 'Give the connection a name.');
  assert.match(checkStep(1, { ...filled, databaseEngine: 'Oracle' })?.message ?? '', /'Oracle' is not supported/);
  assert.equal(checkStep(2, { ...filled, serverName: '' })?.message, 'Give the server name.');
  assert.match(checkStep(2, { ...filled, port: 'abc' })?.message ?? '', /Port 'abc' is not valid/);
  assert.equal(checkStep(2, { ...filled, port: '' }), undefined);
  assert.match(checkStep(3, { ...filled, authenticationMethod: 'Integrated' })?.message ?? '', /not allowed for PostgreSQL/);
  assert.equal(checkStep(3, { ...filled, databaseEngine: 'SQL Server', authenticationMethod: 'Integrated' }), undefined);
  assert.equal(checkStep(4, filled), undefined);
});

test('PostgreSQL offers only Secret and ManagedIdentity', () => {
  assert.deepEqual(allowedMethods('PostgreSQL'), ['Secret', 'ManagedIdentity']);
  assert.deepEqual(allowedMethods('SQL Server'), ['Secret', 'Integrated', 'ManagedIdentity']);
});

test('backend error codes lead to the step that owns the value', () => {
  for (const code of ['51020', '51021', '51026', '51027']) assert.equal(stepForErrorCode(code), 1, code);
  for (const code of ['51024', '51029']) assert.equal(stepForErrorCode(code), 2, code);
  for (const code of ['51022', '51023', '51025', '51028', '51080']) assert.equal(stepForErrorCode(code), 3, code);
  for (const code of ['51081', '51082', undefined]) assert.equal(stepForErrorCode(code), 4, String(code));
});

test('the review step asks for the credential the method needs, and reads only those fields', () => {
  assert.deepEqual(credentialFieldsFor('Secret'), ['password']);
  assert.deepEqual(credentialFieldsFor('Integrated'), ['domain', 'windowsUserName', 'password']);
  assert.deepEqual(credentialFieldsFor('ManagedIdentity'), []);

  const posted = form({ password: '  spaced  ', domain: ' CORP ', windowsUserName: ' alice ' });
  assert.deepEqual(testCredentialFromRequest(posted, 'Secret'), { password: '  spaced  ' });
  assert.deepEqual(testCredentialFromRequest(posted, 'Integrated'), { domain: 'CORP', windowsUserName: 'alice', password: '  spaced  ' });
  assert.deepEqual(testCredentialFromRequest(posted, 'ManagedIdentity'), {});
});

test('each browse or sync retry reads only the newly submitted credential fields', () => {
  const firstRequest = form({ password: 'one-time-password' });
  const firstCredential = testCredentialFromRequest(firstRequest, 'Secret');
  assert.deepEqual(firstCredential, { password: 'one-time-password' });

  const retryRequest = form({ password: '' });
  const retryCredential = testCredentialFromRequest(retryRequest, 'Secret');
  assert.deepEqual(retryCredential, { password: '' });
  assert.equal(JSON.stringify(retryCredential).includes('one-time-password'), false);
});

test('the note before saving says how the connection will be saved', () => {
  assert.match(saveNote(undefined), /saved as untested/);
  assert.match(saveNote({ succeeded: true, serverVersion: 'PostgreSQL 17' }), /successful test will be saved/);
  assert.match(saveNote({ succeeded: false, category: 'LoginFailed', message: 'x' }), /test failed \(Login failed\).*saved with the failed test result/);
});

test('choosing a method other than Secret drops the login name and credential reference', () => {
  assert.deepEqual(normalizeForMethod(filled), filled);
  const integrated = normalizeForMethod({ ...filled, authenticationMethod: 'ManagedIdentity' });
  assert.equal(integrated.loginName, '');
  assert.equal(integrated.credentialRef, '');
  assert.equal(integrated.serverName, filled.serverName);
});
