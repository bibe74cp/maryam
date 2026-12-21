import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  clientDatabaseChange,
  clientDatabaseFormFromRecord,
  clientDatabaseFormFromRequest,
  clientDatabaseInput,
  clientFormFromRecord,
  clientFormFromRequest,
  clientInput,
  connectionChange,
  connectionFormFromRecord,
  connectionFormFromRequest,
  connectionInput,
  emptyClientDatabaseForm,
  emptyClientForm,
  emptyConnectionForm,
  emptyServerForm,
  environmentChange,
  environmentFormFromRecord,
  environmentFormFromRequest,
  serverChange,
  serverFormFromRecord,
  serverFormFromRequest,
  serverInput,
  withoutCredentialRef,
} from './crud-forms.ts';

function form(entries: Record<string, string>): FormData {
  const data = new FormData();
  for (const [name, value] of Object.entries(entries)) data.set(name, value);
  return data;
}

test('client forms start empty, echo a record and read trimmed input', () => {
  assert.deepEqual(emptyClientForm(), { clientCode: '', displayName: '' });
  assert.deepEqual(clientFormFromRecord({ clientId: 1, clientCode: 'acme', displayName: 'Acme Ltd' }), {
    clientCode: 'acme',
    displayName: 'Acme Ltd',
  });
  const values = clientFormFromRequest(form({ clientCode: '  acme ', displayName: ' Acme Ltd ' }));
  assert.deepEqual(values, { clientCode: 'acme', displayName: 'Acme Ltd' });
  assert.deepEqual(clientInput(values), { clientCode: 'acme', displayName: 'Acme Ltd' });
});

test('server forms carry the client only when creating, and the server name on change', () => {
  assert.deepEqual(emptyServerForm(), { clientCode: '', serverName: '' });
  const record = { clientId: 4, clientCode: 'acme', serverName: 'sql-acme-01' };
  assert.deepEqual(serverFormFromRecord(record), { clientCode: 'acme', serverName: 'sql-acme-01' });
  const values = serverFormFromRequest(form({ clientCode: 'acme', serverName: ' sql-acme-01 ' }));
  assert.deepEqual(serverInput(values), { clientCode: 'acme', serverName: 'sql-acme-01' });
  assert.deepEqual(serverChange(values), { serverName: 'sql-acme-01' });
});

test('a client database without an environment sends null, so the procedure reports the rule', () => {
  assert.deepEqual(emptyClientDatabaseForm(), {
    clientCode: '',
    databaseName: '',
    databaseRole: 'WAREHOUSE',
    environmentCode: '',
  });
  const warehouse = clientDatabaseFormFromRecord({
    databaseId: 2,
    clientId: 1,
    clientCode: 'acme',
    databaseName: 'dw_acme',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'DEV',
  });
  assert.deepEqual(warehouse, {
    clientCode: 'acme',
    databaseName: 'dw_acme',
    databaseRole: 'WAREHOUSE',
    environmentCode: 'DEV',
  });

  const landing = clientDatabaseFormFromRecord({
    databaseId: 3,
    clientId: 1,
    clientCode: 'acme',
    databaseName: 'landing_acme',
    databaseRole: 'COMMON_LANDING',
    environmentCode: null,
  });
  assert.equal(landing.environmentCode, '');

  const values = clientDatabaseFormFromRequest(
    form({ clientCode: 'acme', databaseName: ' dw_acme ', databaseRole: 'WAREHOUSE', environmentCode: '' }),
  );
  assert.deepEqual(clientDatabaseInput(values), {
    clientCode: 'acme',
    databaseName: 'dw_acme',
    databaseRole: 'WAREHOUSE',
    environmentCode: null,
  });
  assert.deepEqual(clientDatabaseChange(values), {
    databaseName: 'dw_acme',
    databaseRole: 'WAREHOUSE',
    environmentCode: null,
  });
});

test('connection forms keep the credential reference but never hold a secret value', () => {
  assert.deepEqual(emptyConnectionForm(), {
    clientCode: '',
    connectionName: '',
    databaseEngine: 'SQL Server',
    serverName: '',
    port: '',
    databaseName: '',
    authenticationMethod: 'Secret',
    loginName: '',
    credentialRef: '',
    requiresEncryption: true,
    allowUntrustedCertificate: false,
  });

  const record = {
    connectionId: 5,
    clientId: 1,
    clientCode: 'acme',
    connectionName: 'crm',
    databaseEngine: 'PostgreSQL',
    serverName: 'pg-acme-01',
    port: 6432,
    databaseName: 'crm_prod',
    authenticationMethod: 'Secret',
    loginName: 'crm_reader',
    credentialRef: 'keyvault://vault/crm',
    requiresEncryption: true,
    allowUntrustedCertificate: true,
    lastTest: null,
  };
  assert.deepEqual(connectionFormFromRecord(record), {
    clientCode: 'acme',
    connectionName: 'crm',
    databaseEngine: 'PostgreSQL',
    serverName: 'pg-acme-01',
    port: '6432',
    databaseName: 'crm_prod',
    authenticationMethod: 'Secret',
    loginName: 'crm_reader',
    credentialRef: 'keyvault://vault/crm',
    requiresEncryption: true,
    allowUntrustedCertificate: true,
  });
  const integrated = connectionFormFromRecord({
    ...record,
    databaseEngine: 'SQL Server',
    port: null,
    databaseName: null,
    authenticationMethod: 'Integrated',
    loginName: null,
    credentialRef: null,
  });
  assert.deepEqual([integrated.port, integrated.databaseName, integrated.loginName, integrated.credentialRef], ['', '', '', '']);

  // A ticked checkbox is sent as "on"; an unticked one is not sent at all.
  const values = connectionFormFromRequest(
    form({
      clientCode: 'acme',
      connectionName: ' crm ',
      databaseEngine: 'SQL Server',
      serverName: ' sql-acme-01 ',
      port: ' ',
      databaseName: '',
      authenticationMethod: 'Integrated',
      loginName: '',
      credentialRef: '',
      allowUntrustedCertificate: 'on',
    }),
  );
  assert.equal(values.requiresEncryption, false);
  assert.equal(values.allowUntrustedCertificate, true);
  assert.deepEqual(connectionInput(values), {
    clientCode: 'acme',
    connectionName: 'crm',
    databaseEngine: 'SQL Server',
    serverName: 'sql-acme-01',
    port: null,
    databaseName: null,
    authenticationMethod: 'Integrated',
    loginName: null,
    credentialRef: null,
    requiresEncryption: false,
    allowUntrustedCertificate: true,
  });
  assert.deepEqual(connectionChange({ ...values, port: '1433', loginName: 'crm_reader' }), {
    connectionName: 'crm',
    databaseEngine: 'SQL Server',
    serverName: 'sql-acme-01',
    port: '1433',
    databaseName: null,
    authenticationMethod: 'Integrated',
    loginName: 'crm_reader',
    credentialRef: null,
    requiresEncryption: false,
    allowUntrustedCertificate: true,
  });

  const rejected = withoutCredentialRef({ ...values, authenticationMethod: 'Secret', credentialRef: 'hunter2' });
  assert.equal(rejected.credentialRef, '');
  assert.equal(JSON.stringify(rejected).includes('hunter2'), false);
});

test('a password field in a submitted connection form is never read', () => {
  const values = connectionFormFromRequest(form({ connectionName: 'crm', password: 'hunter2', domain: 'CORP', windowsUserName: 'alice' }));
  assert.equal(JSON.stringify(values).includes('hunter2'), false);
  assert.equal('password' in values, false);
});

test('environment forms read the sort order as typed and turn only whole numbers into a number', () => {
  const record = { environmentCode: 'DEV', environmentName: 'Development', sortOrder: 1 };
  assert.deepEqual(environmentFormFromRecord(record), { environmentName: 'Development', sortOrder: '1' });
  const values = environmentFormFromRequest(form({ environmentName: ' Development ', sortOrder: ' 2 ' }));
  assert.deepEqual(values, { environmentName: 'Development', sortOrder: '2' });
  assert.deepEqual(environmentChange(values), { environmentName: 'Development', sortOrder: 2 });

  const bad = environmentFormFromRequest(form({ environmentName: 'Development', sortOrder: 'QA' }));
  assert.equal(bad.sortOrder, 'QA');
  assert.deepEqual(environmentChange(bad), { environmentName: 'Development', sortOrder: null });
});
