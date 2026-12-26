import assert from 'node:assert/strict';
import sql from 'mssql';
import { test } from 'node:test';
import type { ConfigurationStore, ConnectionInput } from './configuration.js';
import { createSqlConfigurationStore } from './configuration-store.js';
import type { DatabasePool } from './database.js';

class FakeRequest {
  readonly parameters = new Map<string, { type: unknown; value?: unknown; output: boolean }>();
  queryText = '';
  procedureName = '';
  queryResult: Array<Record<string, unknown>> = [];
  procedureOutput: Record<string, unknown> = {};

  input(name: string, type: unknown, value: unknown): this {
    this.parameters.set(name, { type, value, output: false });
    return this;
  }

  output(name: string, type: unknown): this {
    this.parameters.set(name, { type, output: true });
    return this;
  }

  async query(text: string) {
    this.queryText = text;
    return { recordset: this.queryResult };
  }

  async execute(name: string) {
    this.procedureName = name;
    return { output: this.procedureOutput };
  }
}

function fakeStore() {
  const request = new FakeRequest();
  const pool: DatabasePool = async () =>
    ({
      request: () => request,
    }) as unknown as sql.ConnectionPool;
  return { store: createSqlConfigurationStore(pool), request };
}

const connectionInput: ConnectionInput = {
  clientCode: 'ACME',
  connectionName: 'CRM',
  databaseEngine: 'SQL Server',
  serverName: 'crm.example',
  port: null,
  databaseName: 'CRM',
  authenticationMethod: 'Secret',
  loginName: 'reader',
  requiresEncryption: true,
  allowUntrustedCertificate: false,
};

test('connection reads expose credential presence only and encrypted reads stay internal', async () => {
  const { store, request } = fakeStore();
  request.queryResult = [
    {
      ConnectionId: 7,
      ClientId: 3,
      ClientCode: 'ACME',
      ConnectionName: 'CRM',
      DatabaseEngine: 'SQL Server',
      ServerName: 'crm.example',
      Port: null,
      DatabaseName: 'CRM',
      AuthenticationMethod: 'Secret',
      LoginName: 'reader',
      HasCredential: true,
      RequiresEncryption: true,
      AllowUntrustedCertificate: false,
      LastTestedTs: null,
      LastTestStatus: null,
      LastTestFailureCategory: null,
      LastTestMessage: null,
    },
  ];

  const record = await store.getConnection(7);
  assert.equal(record?.hasCredential, true);
  assert.equal(Object.hasOwn(record ?? {}, 'credentialCiphertext'), false);
  assert.equal(Object.hasOwn(record ?? {}, 'credentialRef'), false);
  assert.doesNotMatch(request.queryText, /cn\.CredentialCiphertext,/);

  const ciphertext = Buffer.from([1, 2, 3]);
  request.queryResult = [{ CredentialCiphertext: ciphertext }];
  assert.deepEqual(await store.getConnectionCredentialCiphertext(7), ciphertext);
  assert.match(request.queryText, /SELECT \[CredentialCiphertext\]/);
});

test('connection writes bind only encrypted bytes and use the ciphertext save procedure', async () => {
  const { store, request } = fakeStore();
  const ciphertext = Buffer.from([1, 2, 3]);
  request.procedureOutput = { ConnectionId: 19 };

  assert.equal(await store.addConnection(connectionInput, ciphertext), 19);
  assert.equal(request.procedureName, 'cfg.AddConnection');
  assert.deepEqual(request.parameters.get('CredentialCiphertext')?.value, ciphertext);
  assert.deepEqual(request.parameters.get('CredentialCiphertext')?.type, sql.VarBinary(sql.MAX));
  assert.equal(request.parameters.has('CredentialRef'), false);

  await store.saveConnectionCredentialCiphertext(19, ciphertext);
  assert.equal(request.procedureName, 'cfg.SaveConnectionCredential');
  assert.deepEqual(request.parameters.get('CredentialCiphertext')?.value, ciphertext);
});
