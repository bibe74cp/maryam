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
  databaseEngine: string;
  serverName: string;
  // As typed; empty means the engine's default port.
  port: string;
  databaseName: string;
  authenticationMethod: string;
  // The user name for Secret authentication. Not a secret.
  loginName: string;
  // A reference such as keyvault://vault/secret, never a password or secret value.
  credentialRef: string;
  requiresEncryption: boolean;
  allowUntrustedCertificate: boolean;
}

export function emptyConnectionForm(): ConnectionFormValues {
  return {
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
  };
}

export function connectionFormFromRecord(record: ConnectionRecord): ConnectionFormValues {
  return {
    clientCode: record.clientCode,
    connectionName: record.connectionName,
    databaseEngine: record.databaseEngine,
    serverName: record.serverName,
    port: record.port === null ? '' : String(record.port),
    databaseName: record.databaseName ?? '',
    authenticationMethod: record.authenticationMethod,
    loginName: record.loginName ?? '',
    credentialRef: record.credentialRef ?? '',
    requiresEncryption: record.requiresEncryption,
    allowUntrustedCertificate: record.allowUntrustedCertificate,
  };
}

// A checkbox is sent only when ticked; a hidden field carries "true" or "false".
export function fieldChecked(form: FormData, name: string): boolean {
  const value = fieldText(form, name).toLowerCase();
  return value === 'true' || value === 'on';
}

export function connectionFormFromRequest(form: FormData): ConnectionFormValues {
  return {
    clientCode: fieldText(form, 'clientCode'),
    connectionName: fieldText(form, 'connectionName'),
    databaseEngine: fieldText(form, 'databaseEngine'),
    serverName: fieldText(form, 'serverName'),
    port: fieldText(form, 'port'),
    databaseName: fieldText(form, 'databaseName'),
    authenticationMethod: fieldText(form, 'authenticationMethod'),
    loginName: fieldText(form, 'loginName'),
    credentialRef: fieldText(form, 'credentialRef'),
    requiresEncryption: fieldChecked(form, 'requiresEncryption'),
    allowUntrustedCertificate: fieldChecked(form, 'allowUntrustedCertificate'),
  };
}

function emptyToNull(value: string): string | null {
  return value === '' ? null : value;
}

export function connectionChange(values: ConnectionFormValues): ConnectionChange {
  return {
    connectionName: values.connectionName,
    databaseEngine: values.databaseEngine,
    serverName: values.serverName,
    port: emptyToNull(values.port),
    databaseName: emptyToNull(values.databaseName),
    authenticationMethod: values.authenticationMethod,
    loginName: emptyToNull(values.loginName),
    credentialRef: emptyToNull(values.credentialRef),
    requiresEncryption: values.requiresEncryption,
    allowUntrustedCertificate: values.allowUntrustedCertificate,
  };
}

export function connectionInput(values: ConnectionFormValues): ConnectionInput {
  return { clientCode: values.clientCode, ...connectionChange(values) };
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
