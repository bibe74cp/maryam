// Form values for the configuration pages: what the fields show, how a submitted form is read, and how
// those values become the request body the backend expects. Optional fields left empty are sent as null so
// the stored procedure applies its own rule and reports its own message.

import type {
  Client,
  ClientDatabaseChange,
  ClientDatabaseInput,
  ClientDatabaseRecord,
  ClientInput,
  ConnectionChange,
  ConnectionInput,
  ConnectionRecord,
  EnvironmentChange,
  EnvironmentRecord,
  ServerChange,
  ServerInput,
  ServerRecord,
} from './configuration.ts';
import { fieldText, parseInteger } from './forms.ts';

export interface ClientFormValues {
  clientCode: string;
  displayName: string;
}

export function emptyClientForm(): ClientFormValues {
  return { clientCode: '', displayName: '' };
}

export function clientFormFromRecord(record: Client): ClientFormValues {
  return { clientCode: record.clientCode, displayName: record.displayName };
}

export function clientFormFromRequest(form: FormData): ClientFormValues {
  return { clientCode: fieldText(form, 'clientCode'), displayName: fieldText(form, 'displayName') };
}

export function clientInput(values: ClientFormValues): ClientInput {
  return { clientCode: values.clientCode, displayName: values.displayName };
}

export interface ServerFormValues {
  clientCode: string;
  serverName: string;
}

export function emptyServerForm(): ServerFormValues {
  return { clientCode: '', serverName: '' };
}

export function serverFormFromRecord(record: ServerRecord): ServerFormValues {
  return { clientCode: record.clientCode, serverName: record.serverName };
}

export function serverFormFromRequest(form: FormData): ServerFormValues {
  return { clientCode: fieldText(form, 'clientCode'), serverName: fieldText(form, 'serverName') };
}

export function serverInput(values: ServerFormValues): ServerInput {
  return { clientCode: values.clientCode, serverName: values.serverName };
}

export function serverChange(values: ServerFormValues): ServerChange {
  return { serverName: values.serverName };
}

export interface ClientDatabaseFormValues {
  clientCode: string;
  databaseName: string;
  databaseRole: string;
  // Empty when the database is not tied to one environment (a common Landing database).
  environmentCode: string;
}

export function emptyClientDatabaseForm(): ClientDatabaseFormValues {
  return { clientCode: '', databaseName: '', databaseRole: 'WAREHOUSE', environmentCode: '' };
}

export function clientDatabaseFormFromRecord(record: ClientDatabaseRecord): ClientDatabaseFormValues {
  return {
    clientCode: record.clientCode,
    databaseName: record.databaseName,
    databaseRole: record.databaseRole,
    environmentCode: record.environmentCode ?? '',
  };
}

export function clientDatabaseFormFromRequest(form: FormData): ClientDatabaseFormValues {
  return {
    clientCode: fieldText(form, 'clientCode'),
    databaseName: fieldText(form, 'databaseName'),
    databaseRole: fieldText(form, 'databaseRole'),
    environmentCode: fieldText(form, 'environmentCode'),
  };
}

export function clientDatabaseInput(values: ClientDatabaseFormValues): ClientDatabaseInput {
  return {
    clientCode: values.clientCode,
    databaseName: values.databaseName,
    databaseRole: values.databaseRole,
    environmentCode: values.environmentCode === '' ? null : values.environmentCode,
  };
}

export function clientDatabaseChange(values: ClientDatabaseFormValues): ClientDatabaseChange {
  const { databaseName, databaseRole, environmentCode } = clientDatabaseInput(values);
  return { databaseName, databaseRole, environmentCode };
}

export interface ConnectionFormValues {
  clientCode: string;
  connectionName: string;
  serverName: string;
  databaseName: string;
  authenticationMethod: string;
  // A reference such as keyvault://vault/secret, never a password or secret value.
  credentialRef: string;
}

export function emptyConnectionForm(): ConnectionFormValues {
  return {
    clientCode: '',
    connectionName: '',
    serverName: '',
    databaseName: '',
    authenticationMethod: 'Integrated',
    credentialRef: '',
  };
}

export function connectionFormFromRecord(record: ConnectionRecord): ConnectionFormValues {
  return {
    clientCode: record.clientCode,
    connectionName: record.connectionName,
    serverName: record.serverName,
    databaseName: record.databaseName ?? '',
    authenticationMethod: record.authenticationMethod,
    credentialRef: record.credentialRef ?? '',
  };
}

export function connectionFormFromRequest(form: FormData): ConnectionFormValues {
  return {
    clientCode: fieldText(form, 'clientCode'),
    connectionName: fieldText(form, 'connectionName'),
    serverName: fieldText(form, 'serverName'),
    databaseName: fieldText(form, 'databaseName'),
    authenticationMethod: fieldText(form, 'authenticationMethod'),
    credentialRef: fieldText(form, 'credentialRef'),
  };
}

export function connectionInput(values: ConnectionFormValues): ConnectionInput {
  return {
    clientCode: values.clientCode,
    connectionName: values.connectionName,
    serverName: values.serverName,
    databaseName: values.databaseName === '' ? null : values.databaseName,
    authenticationMethod: values.authenticationMethod,
    credentialRef: values.credentialRef === '' ? null : values.credentialRef,
  };
}

export function connectionChange(values: ConnectionFormValues): ConnectionChange {
  const { connectionName, serverName, databaseName, authenticationMethod, credentialRef } = connectionInput(values);
  return { connectionName, serverName, databaseName, authenticationMethod, credentialRef };
}

// A rejected submission is shown again without the credential reference: it may have been a secret value.
export function withoutCredentialRef(values: ConnectionFormValues): ConnectionFormValues {
  return { ...values, credentialRef: '' };
}

export interface EnvironmentFormValues {
  environmentName: string;
  // Kept as typed so a rejected value can be shown again next to the procedure's message.
  sortOrder: string;
}

export function environmentFormFromRecord(record: EnvironmentRecord): EnvironmentFormValues {
  return { environmentName: record.environmentName, sortOrder: String(record.sortOrder) };
}

export function environmentFormFromRequest(form: FormData): EnvironmentFormValues {
  return { environmentName: fieldText(form, 'environmentName'), sortOrder: fieldText(form, 'sortOrder') };
}

export function environmentChange(values: EnvironmentFormValues): EnvironmentChange {
  return { environmentName: values.environmentName, sortOrder: parseInteger(values.sortOrder) };
}
