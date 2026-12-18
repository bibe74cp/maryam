// What the home page knows about the backend. "unknown" means the backend could not say.
export type PartState = 'up' | 'down' | 'unknown';

export interface BackendStatus {
  backend: PartState;
  database: PartState;
}

// Asks the backend's /health endpoint. It never throws: a backend that is unreachable, too slow or answering
// something unexpected is reported as down, so the page can show that instead of failing.
// The default timeout is longer than the 3 seconds the backend gives the database, so that a database that is down
// is reported as such and not as an unreachable backend.
export async function getBackendStatus(
  baseUrl: string,
  fetchImpl: typeof fetch = fetch,
  timeoutMs = 5000,
): Promise<BackendStatus> {
  try {
    const response = await fetchImpl(`${baseUrl}/health`, { signal: AbortSignal.timeout(timeoutMs) });
    if (response.ok) return { backend: 'up', database: 'up' };
    if (response.status === 503) {
      const body = (await response.json()) as { database?: unknown };
      if (body.database === 'down') return { backend: 'up', database: 'down' };
    }
  } catch {
    // Falls through: unreachable, timed out or unreadable.
  }
  return { backend: 'down', database: 'unknown' };
}
