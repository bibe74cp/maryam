// Selector options for the configuration forms: fixed allowed values come from the database rules, stored
// records are offered by their code or name, so users pick from what exists instead of typing it.

import {
  AUTHENTICATION_METHODS,
  DATABASE_ROLES,
  ENVIRONMENT_CODES,
  type Client,
  type EnvironmentRecord,
  type ServerRecord,
} from './configuration.ts';

export interface Option {
  value: string;
  label: string;
}

export function clientOptions(clients: Client[]): Option[] {
  return clients.map((client) => ({
    value: client.clientCode,
    label: `${client.clientCode} — ${client.displayName}`,
  }));
}

const DATABASE_ROLE_LABELS: Record<string, string> = {
  WAREHOUSE: 'Warehouse (WAREHOUSE)',
  COMMON_LANDING: 'Common landing (COMMON_LANDING)',
};

export function databaseRoleLabel(role: string): string {
  return DATABASE_ROLE_LABELS[role] ?? role;
}

export function databaseRoleOptions(): Option[] {
  return DATABASE_ROLES.map((role) => ({ value: role, label: databaseRoleLabel(role) }));
}

export function bySortOrder(environments: EnvironmentRecord[]): EnvironmentRecord[] {
  return [...environments].sort((a, b) => a.sortOrder - b.sortOrder);
}

// Falls back to the fixed codes when the stored environments could not be loaded, so the selector never
// silently drops one of the allowed values.
export function environmentOptions(environments: EnvironmentRecord[] = []): Option[] {
  if (environments.length === 0) return ENVIRONMENT_CODES.map((code) => ({ value: code, label: code }));
  return bySortOrder(environments).map((environment) => ({
    value: environment.environmentCode,
    label: `${environment.environmentCode} — ${environment.environmentName}`,
  }));
}

export function authenticationMethodOptions(): Option[] {
  return AUTHENTICATION_METHODS.map((method) => ({ value: method, label: method }));
}

// Names of the recorded servers offered as suggestions when a connection names its server; each client
// has one server, and a connection may still point at a server that has no client record yet.
export function serverSuggestions(servers: ServerRecord[]): Option[] {
  const seen = new Set<string>();
  const options: Option[] = [];
  for (const server of servers) {
    if (seen.has(server.serverName)) continue;
    seen.add(server.serverName);
    options.push({ value: server.serverName, label: `server of client ${server.clientCode}` });
  }
  return options;
}
