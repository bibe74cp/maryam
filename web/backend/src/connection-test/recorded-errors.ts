// Error shapes recorded from the real drivers (mssql 12 / tedious and pg 8) against the development SQL Server 2025
// and the postgres:17 test container, reduced to the properties categorize() reads. Used by the unit tests only.

type Shape = { name?: string; code?: string; number?: number; message: string; originalError?: Shape; cause?: Shape; errors?: Shape[] };

function build(shape: Shape): Error {
  const error = Object.assign(new Error(shape.message), { name: shape.name ?? 'Error' }) as Error & Record<string, unknown>;
  if (shape.code !== undefined) error.code = shape.code;
  if (shape.number !== undefined) error.number = shape.number;
  if (shape.originalError) error.originalError = build(shape.originalError);
  if (shape.cause) error.cause = build(shape.cause);
  if (shape.errors) error.errors = shape.errors.map(build);
  return error;
}

export const sqlServerErrors = {
  // Wrong password.
  loginFailed: build({
    name: 'ConnectionError',
    code: 'ELOGIN',
    message: "Login failed for user 'sa'.",
    originalError: { code: 'ELOGIN', message: "Login failed for user 'sa'." },
  }),
  // What the adapter throws after its probe without the database succeeds (tedious itself reports only 18456).
  databaseNotFound: build({ code: 'ELOGIN', number: 4060, message: 'Cannot open database "NoSuchDatabase" requested by the login.' }),
  unknownHost: build({
    name: 'ConnectionError',
    code: 'ESOCKET',
    message: 'Failed to connect to no-such-host.invalid:1433 - getaddrinfo ENOTFOUND no-such-host.invalid',
    originalError: {
      code: 'ESOCKET',
      message: 'Failed to connect to no-such-host.invalid:1433 - getaddrinfo ENOTFOUND no-such-host.invalid',
      cause: { code: 'ENOTFOUND', message: 'getaddrinfo ENOTFOUND no-such-host.invalid' },
    },
  }),
  connectionRefused: build({
    name: 'ConnectionError',
    code: 'ESOCKET',
    message: 'Failed to connect to sqlserver:1434 - Could not connect (sequence)',
    originalError: {
      code: 'ESOCKET',
      message: 'Failed to connect to sqlserver:1434 - Could not connect (sequence)',
      cause: {
        name: 'AggregateError',
        message: 'Could not connect (sequence)',
        errors: [{ code: 'ECONNREFUSED', message: 'connect ECONNREFUSED 172.18.0.3:1434' }],
      },
    },
  }),
  timeout: build({
    name: 'ConnectionError',
    code: 'ETIMEOUT',
    message: 'Failed to connect to 10.255.255.1:1433 in 2000ms',
    originalError: { code: 'ETIMEOUT', message: 'Failed to connect to 10.255.255.1:1433 in 2000ms' },
  }),
  untrustedCertificate: build({
    name: 'ConnectionError',
    code: 'ESOCKET',
    message: 'Failed to connect to sqlserver:1433 - self-signed certificate; if the root CA is installed locally, try running Node.js with --use-system-ca',
    originalError: {
      code: 'ESOCKET',
      message: 'Failed to connect to sqlserver:1433 - self-signed certificate; if the root CA is installed locally, try running Node.js with --use-system-ca',
      cause: {
        code: 'DEPTH_ZERO_SELF_SIGNED_CERT',
        message: 'self-signed certificate; if the root CA is installed locally, try running Node.js with --use-system-ca',
      },
    },
  }),
  // A query error after a successful login: not one of the known categories.
  other: build({ name: 'RequestError', code: 'EREQUEST', number: 208, message: "Invalid object name 'dbo.Missing'." }),
};

export const postgresErrors = {
  loginFailed: build({ name: 'error', code: '28P01', message: 'password authentication failed for user "postgres"' }),
  databaseNotFound: build({ name: 'error', code: '3D000', message: 'database "nosuchdb" does not exist' }),
  unknownHost: build({ code: 'ENOTFOUND', message: 'getaddrinfo ENOTFOUND no-such-host.invalid' }),
  connectionRefused: build({ code: 'ECONNREFUSED', message: 'connect ECONNREFUSED 172.18.0.6:5433' }),
  timeout: build({ message: 'timeout expired' }),
  noSsl: build({ message: 'The server does not support SSL connections' }),
  // Node's TLS error for a self-signed server certificate, as pg passes it on.
  untrustedCertificate: build({ code: 'DEPTH_ZERO_SELF_SIGNED_CERT', message: 'self-signed certificate' }),
  other: build({ name: 'error', code: '42501', message: 'permission denied for table secrets' }),
};
