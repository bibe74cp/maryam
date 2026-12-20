// Maps the error numbers raised by the cfg procedures to HTTP responses:
//   51000-51899  validation errors         -> 400 with the procedure message
//   51900-51999  not-found errors          -> 404 with the procedure message
//   anything else                          -> undefined (the caller answers a generic 500)
export interface MappedApiError {
  statusCode: 400 | 404;
  error: string;
  code: string;
}

const VALIDATION_START = 51000;
const NOT_FOUND_START = 51900;
const NOT_FOUND_END = 52000;

function candidateNumber(error: unknown): number | undefined {
  const candidate = error as { number?: unknown; originalError?: { number?: unknown; info?: { number?: unknown } } } | undefined;
  for (const value of [candidate?.number, candidate?.originalError?.info?.number, candidate?.originalError?.number]) {
    if (typeof value === 'number' && Number.isInteger(value)) return value;
  }
  return undefined;
}

function candidateMessage(error: unknown): string {
  const candidate = error as { message?: unknown; originalError?: { message?: unknown; info?: { message?: unknown } } } | undefined;
  for (const value of [candidate?.originalError?.info?.message, candidate?.originalError?.message, candidate?.message]) {
    if (typeof value === 'string' && value.length > 0) return value;
  }
  return '';
}

export function mapSqlError(error: unknown): MappedApiError | undefined {
  const number = candidateNumber(error);
  if (number === undefined) return undefined;
  const errorMessage = candidateMessage(error);
  if (number >= VALIDATION_START && number < NOT_FOUND_START) {
    return { statusCode: 400, error: errorMessage, code: String(number) };
  }
  if (number >= NOT_FOUND_START && number < NOT_FOUND_END) {
    return { statusCode: 404, error: errorMessage, code: String(number) };
  }
  return undefined;
}
