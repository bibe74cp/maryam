import { extractApiError, REQUEST_FAILED_MESSAGE, type ApiFailure } from './api-error.ts';
import type {
  Client,
  ClientDatabaseChange,
  ClientDatabaseInput,
  ClientDatabaseRecord,
  ClientInput,
  ConnectionSourceRecord,
  ConnectionChange,
  ConnectionInput,
  ConnectionRecord,
  SchemaDiscoveryResponse,
  SchemaSyncRequest,
  SchemaSyncResult,
  EnvironmentChange,
  EnvironmentRecord,
  LocalSecretMetadata,
  ServerChange,
  ServerInput,
  ServerRecord,
  SavedTestResult,
  TestCredentialFields,
  UnsavedTestResult,
} from './configuration.ts';
import { forwardSessionCookie } from './cookies.ts';
import type { SignedInUser } from './user.ts';

export type ApiResult<T> = { ok: true; value: T } | { ok: false; error: ApiFailure };

export interface LoginSuccess {
  user: SignedInUser;
  // The Set-Cookie headers the backend sent, to be relayed to the browser unchanged.
  setCookies: string[];
}

export interface LogoutSuccess {
  setCookies: string[];
}

export interface BackendClient {
  me(): Promise<ApiResult<SignedInUser>>;
  login(username: string, password: string): Promise<ApiResult<LoginSuccess>>;
  logout(): Promise<ApiResult<LogoutSuccess>>;

  listClients(): Promise<ApiResult<Client[]>>;
  getClient(clientId: number): Promise<ApiResult<Client>>;
  createClient(input: ClientInput): Promise<ApiResult<Client>>;
  updateClient(clientId: number, input: ClientInput): Promise<ApiResult<Client>>;
  deleteClient(clientId: number): Promise<ApiResult<{ ok: true }>>;

  listServers(): Promise<ApiResult<ServerRecord[]>>;
  getServer(clientId: number): Promise<ApiResult<ServerRecord>>;
  createServer(input: ServerInput): Promise<ApiResult<ServerRecord>>;
  updateServer(clientId: number, input: ServerChange): Promise<ApiResult<ServerRecord>>;
  deleteServer(clientId: number): Promise<ApiResult<{ ok: true }>>;

  listClientDatabases(): Promise<ApiResult<ClientDatabaseRecord[]>>;
  getClientDatabase(databaseId: number): Promise<ApiResult<ClientDatabaseRecord>>;
  createClientDatabase(input: ClientDatabaseInput): Promise<ApiResult<ClientDatabaseRecord>>;
  updateClientDatabase(databaseId: number, input: ClientDatabaseChange): Promise<ApiResult<ClientDatabaseRecord>>;
  deleteClientDatabase(databaseId: number): Promise<ApiResult<{ ok: true }>>;

  listConnections(): Promise<ApiResult<ConnectionRecord[]>>;
  getConnection(connectionId: number): Promise<ApiResult<ConnectionRecord>>;
  createConnection(input: ConnectionInput): Promise<ApiResult<ConnectionRecord>>;
  updateConnection(connectionId: number, input: ConnectionChange): Promise<ApiResult<ConnectionRecord>>;
  deleteConnection(connectionId: number): Promise<ApiResult<{ ok: true }>>;
  // Tests values that have not been saved: nothing is stored. The credential is sent once and never kept.
  testUnsavedConnection(input: ConnectionInput, credential: TestCredentialFields): Promise<ApiResult<UnsavedTestResult>>;
  // Tests a saved connection; the backend stores the outcome as its latest test.
  testSavedConnection(connectionId: number, credential: TestCredentialFields): Promise<ApiResult<SavedTestResult>>;
  listConnectionSources(connectionId: number): Promise<ApiResult<ConnectionSourceRecord[]>>;
  discoverConnectionSchema(
    connectionId: number,
    credential: TestCredentialFields,
  ): Promise<ApiResult<SchemaDiscoveryResponse>>;
  syncConnectionSchema(connectionId: number, input: SchemaSyncRequest): Promise<ApiResult<SchemaSyncResult>>;

  listVaultSecrets(): Promise<ApiResult<LocalSecretMetadata[]>>;
  saveVaultSecret(name: string, value: string): Promise<ApiResult<LocalSecretMetadata>>;
  deleteVaultSecret(name: string): Promise<ApiResult<{ ok: true }>>;

  listEnvironments(): Promise<ApiResult<EnvironmentRecord[]>>;
  getEnvironment(environmentCode: string): Promise<ApiResult<EnvironmentRecord>>;
  updateEnvironment(environmentCode: string, input: EnvironmentChange): Promise<ApiResult<EnvironmentRecord>>;
}

// The client the SSR pages use to call the backend. Every request forwards the visitor's session cookie and
// nothing else; the browser never calls the backend directly.
// A connection test may take up to 25 seconds in the backend before it answers Timeout itself.
export const CONNECTION_TEST_TIMEOUT_MS = 35_000;
export const SCHEMA_DISCOVERY_TIMEOUT_MS = 35_000;
export const SCHEMA_SYNC_TIMEOUT_MS = 45_000;

export function createBackendClient(
  baseUrl: string,
  cookieHeader: string | null | undefined,
  fetchImpl: typeof fetch = fetch,
  timeoutMs = 5000,
): BackendClient {
  const sessionCookie = forwardSessionCookie(cookieHeader);

  function url(path: string): string {
    return `${baseUrl.replace(/\/+$/, '')}${path}`;
  }

  // Returns undefined when the backend cannot be reached; the caller turns that into a failure.
  async function send(path: string, init: RequestInit, includeCookie: boolean, limitMs = timeoutMs): Promise<Response | undefined> {
    const headers: Record<string, string> = { ...(init.headers as Record<string, string> | undefined) };
    if (includeCookie && sessionCookie) headers.cookie = sessionCookie;
    try {
      return await fetchImpl(url(path), { ...init, headers, signal: AbortSignal.timeout(limitMs) });
    } catch {
      return undefined;
    }
  }

  async function readJson(response: Response): Promise<unknown> {
    const text = await response.text();
    if (text === '') return undefined;
    try {
      return JSON.parse(text) as unknown;
    } catch {
      return undefined;
    }
  }

  function readSetCookies(response: Response): string[] {
    const headers = response.headers as unknown as { getSetCookie?: () => string[] };
    return typeof headers.getSetCookie === 'function' ? headers.getSetCookie() : [];
  }

  async function request<T>(method: string, path: string, body?: unknown, limitMs = timeoutMs): Promise<ApiResult<T>> {
    const init: RequestInit = { method };
    if (body !== undefined) {
      init.headers = { 'content-type': 'application/json' };
      init.body = JSON.stringify(body);
    }
    const response = await send(path, init, true, limitMs);
    if (!response) return { ok: false, error: { status: 0, message: REQUEST_FAILED_MESSAGE } };
    const parsed = await readJson(response);
    if (response.ok) return { ok: true, value: parsed as T };
    return { ok: false, error: extractApiError(response.status, parsed) };
  }

  return {
    me: () => request<SignedInUser>('GET', '/api/auth/me'),

    async login(username, password) {
      const response = await send(
        '/api/auth/login',
        { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ username, password }) },
        false,
      );
      if (!response) return { ok: false, error: { status: 0, message: REQUEST_FAILED_MESSAGE } };
      const parsed = await readJson(response);
      if (response.ok) return { ok: true, value: { user: parsed as SignedInUser, setCookies: readSetCookies(response) } };
      return { ok: false, error: extractApiError(response.status, parsed) };
    },

    async logout() {
      const response = await send('/api/auth/logout', { method: 'POST' }, true);
      if (!response) return { ok: false, error: { status: 0, message: REQUEST_FAILED_MESSAGE } };
      // A session that has already expired is as good as signed out: the frontend still clears the cookie.
      if (response.status === 401) return { ok: true, value: { setCookies: [] } };
      const parsed = await readJson(response);
      if (response.ok) return { ok: true, value: { setCookies: readSetCookies(response) } };
      return { ok: false, error: extractApiError(response.status, parsed) };
    },

    listClients: () => request<Client[]>('GET', '/api/clients'),
    getClient: (clientId) => request<Client>('GET', `/api/clients/${clientId}`),
    createClient: (input) => request<Client>('POST', '/api/clients', input),
    updateClient: (clientId, input) => request<Client>('PUT', `/api/clients/${clientId}`, input),
    deleteClient: (clientId) => request<{ ok: true }>('DELETE', `/api/clients/${clientId}`),

    listServers: () => request<ServerRecord[]>('GET', '/api/servers'),
    getServer: (clientId) => request<ServerRecord>('GET', `/api/servers/${clientId}`),
    createServer: (input) => request<ServerRecord>('POST', '/api/servers', input),
    updateServer: (clientId, input) => request<ServerRecord>('PUT', `/api/servers/${clientId}`, input),
    deleteServer: (clientId) => request<{ ok: true }>('DELETE', `/api/servers/${clientId}`),

    listClientDatabases: () => request<ClientDatabaseRecord[]>('GET', '/api/client-databases'),
    getClientDatabase: (databaseId) => request<ClientDatabaseRecord>('GET', `/api/client-databases/${databaseId}`),
    createClientDatabase: (input) => request<ClientDatabaseRecord>('POST', '/api/client-databases', input),
    updateClientDatabase: (databaseId, input) =>
      request<ClientDatabaseRecord>('PUT', `/api/client-databases/${databaseId}`, input),
    deleteClientDatabase: (databaseId) => request<{ ok: true }>('DELETE', `/api/client-databases/${databaseId}`),

    listConnections: () => request<ConnectionRecord[]>('GET', '/api/connections'),
    getConnection: (connectionId) => request<ConnectionRecord>('GET', `/api/connections/${connectionId}`),
    createConnection: (input) => request<ConnectionRecord>('POST', '/api/connections', input),
    updateConnection: (connectionId, input) => request<ConnectionRecord>('PUT', `/api/connections/${connectionId}`, input),
    deleteConnection: (connectionId) => request<{ ok: true }>('DELETE', `/api/connections/${connectionId}`),
    testUnsavedConnection: (input, credential) =>
      request<UnsavedTestResult>('POST', '/api/connections/test', { ...input, ...credential }, CONNECTION_TEST_TIMEOUT_MS),
    testSavedConnection: (connectionId, credential) =>
      request<SavedTestResult>('POST', `/api/connections/${connectionId}/test`, { ...credential }, CONNECTION_TEST_TIMEOUT_MS),
    listConnectionSources: (connectionId) =>
      request<ConnectionSourceRecord[]>('GET', `/api/connections/${connectionId}/sources`),
    discoverConnectionSchema: (connectionId, credential) =>
      request<SchemaDiscoveryResponse>(
        'POST',
        `/api/connections/${connectionId}/schema`,
        { ...credential },
        SCHEMA_DISCOVERY_TIMEOUT_MS,
      ),
    syncConnectionSchema: (connectionId, input) =>
      request<SchemaSyncResult>(
        'POST',
        `/api/connections/${connectionId}/schema/sync`,
        input,
        SCHEMA_SYNC_TIMEOUT_MS,
      ),

    listVaultSecrets: () => request<LocalSecretMetadata[]>('GET', '/api/vault/secrets'),
    saveVaultSecret: (name, value) =>
      request<LocalSecretMetadata>('PUT', `/api/vault/secrets/${encodeURIComponent(name)}`, { value }),
    deleteVaultSecret: (name) =>
      request<{ ok: true }>('DELETE', `/api/vault/secrets/${encodeURIComponent(name)}`),

    listEnvironments: () => request<EnvironmentRecord[]>('GET', '/api/environments'),
    getEnvironment: (environmentCode) =>
      request<EnvironmentRecord>('GET', `/api/environments/${encodeURIComponent(environmentCode)}`),
    updateEnvironment: (environmentCode, input) =>
      request<EnvironmentRecord>('PUT', `/api/environments/${encodeURIComponent(environmentCode)}`, input),
  };
}

export function backendBaseUrl(): string {
  return process.env.BACKEND_URL ?? 'http://localhost:3000';
}
