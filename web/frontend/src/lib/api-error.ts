export interface ApiFailure {
  status: number;
  message: string;
  code?: string;
}

export const REQUEST_FAILED_MESSAGE = 'The server could not be reached. Try again.';

// Pulls the message (and stable code) out of a backend error body; anything unexpected falls back to a
// generic message for the status, so no technical detail reaches the page.
export function extractApiError(status: number, body: unknown): ApiFailure {
  if (body !== null && typeof body === 'object' && !Array.isArray(body)) {
    const record = body as Record<string, unknown>;
    const message = typeof record.error === 'string' ? record.error.trim() : '';
    if (message.length > 0) {
      const failure: ApiFailure = { status, message };
      if (typeof record.code === 'string' && record.code.length > 0) failure.code = record.code;
      return failure;
    }
  }
  return { status, message: fallbackMessage(status) };
}

function fallbackMessage(status: number): string {
  if (status === 401) return 'Authentication required.';
  if (status === 404) return 'The record was not found.';
  if (status === 405) return 'This action is not allowed.';
  return 'The request could not be completed.';
}

export function isUnauthorized(failure: ApiFailure): boolean {
  return failure.status === 401;
}
