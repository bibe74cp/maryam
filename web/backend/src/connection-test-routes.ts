// The two connection test endpoints. Both are behind the session guard of auth.ts.
//
//   POST /api/connections/test                 tests values that have not been saved; stores nothing in the database
//   POST /api/connections/:connectionId/test   tests a saved connection and stores the outcome as its latest result
//
// The password (or Windows account) in the body exists only for the length of the request: it is handed to the
// tester, removed from every message that leaves, and never stored, logged or returned.

import type { FastifyInstance, FastifyReply, FastifyRequest } from 'fastify';
import type { ConfigurationStore, ConnectionRecord } from './configuration.js';
import { connectionInputFromBody, connectionTarget, testCredentialFromBody } from './connection-fields.js';
import { connectionOperationCredential } from './connection-operation-credential.js';
import { driverMessage, sanitizeMessage } from './connection-test/categorize.js';
import { credentialSecrets, type ConnectionTester } from './connection-test/tester.js';
import type { ConnectionTarget, TestCredential, TestOutcome } from './connection-test/types.js';
import type { CredentialCipher } from './credential-encryption.js';
import {
  CONNECTION_NOT_FOUND,
  connectionNotFound,
  jsonBody,
  notFound,
  parseId,
  replyWithFieldError,
  replyWithMappedError,
} from './configuration-routes.js';
import { connectionFingerprint, type PendingTestResults } from './pending-test-results.js';

export interface ConnectionTestRouteOptions {
  store: ConfigurationStore;
  tester: ConnectionTester;
  pendingTestResults: PendingTestResults;
  credentialCipher: CredentialCipher;
}

// Runs the tester and makes sure nothing secret leaves: every message is sanitized again here, and a tester that
// throws (a bug) becomes an Other outcome instead of an error whose text could reach the log.
async function runTest(
  request: FastifyRequest,
  tester: ConnectionTester,
  target: ConnectionTarget,
  credential: TestCredential | undefined,
  connection: number | 'unsaved',
): Promise<TestOutcome> {
  const secrets = credentialSecrets(credential);
  const started = Date.now();
  let outcome: TestOutcome;
  try {
    const raw = await tester(target, credential);
    outcome = raw.succeeded
      ? { succeeded: true, serverVersion: sanitizeMessage(raw.serverVersion, secrets) }
      : { succeeded: false, category: raw.category, message: sanitizeMessage(raw.message, secrets) };
  } catch (error) {
    outcome = { succeeded: false, category: 'Other', message: sanitizeMessage(driverMessage(error), secrets) };
  }
  // Only these facts are logged: never the target error, the request body or the message.
  request.log.info(
    {
      connection,
      engine: target.databaseEngine,
      result: outcome.succeeded ? 'Succeeded' : outcome.category,
      durationMs: Date.now() - started,
    },
    'connection test',
  );
  return outcome;
}

function targetOf(record: ConnectionRecord): ConnectionTarget {
  return connectionTarget(record);
}

export function registerConnectionTestRoutes(
  app: FastifyInstance,
  { store, tester, pendingTestResults, credentialCipher }: ConnectionTestRouteOptions,
): void {
  app.post('/api/connections/test', async (request, reply) => {
    const body = jsonBody(request);
    const parsed = connectionInputFromBody(body);
    if ('error' in parsed) return replyWithFieldError(reply, parsed.error);
    const { input } = parsed;

    const password = typeof body.password === 'string' && body.password !== '' ? body.password : '';
    const credentialCiphertext =
      input.authenticationMethod === 'Secret'
        ? credentialCipher.encrypt(password)
        : null;

    // The same rules as saving, from the same procedure: a test and a save can never disagree.
    try {
      await store.validateConnection(input, credentialCiphertext);
    } catch (error) {
      return replyWithMappedError(reply, error);
    }

    const parsedCredential = testCredentialFromBody(input.connectionName ?? '', input.authenticationMethod ?? '', body);
    if ('error' in parsedCredential) return replyWithFieldError(reply, parsedCredential.error);

    const testedTs = pendingTestResults.now();
    const outcome = await runTest(request, tester, connectionTarget(input), parsedCredential.credential, 'unsaved');
    if (request.sessionTokenHash) {
      pendingTestResults.remember(request.sessionTokenHash, { fingerprint: connectionFingerprint(input), outcome, testedTs });
    }
    return { outcome, testedTs: testedTs.toISOString() };
  });

  app.post('/api/connections/:connectionId/test', async (request, reply: FastifyReply) => {
    const { connectionId } = request.params as { connectionId: string };
    const id = parseId(connectionId);
    const record = id === undefined ? undefined : await store.getConnection(id);
    if (id === undefined || !record) return notFound(reply, CONNECTION_NOT_FOUND, connectionNotFound(connectionId));

    const credential = await connectionOperationCredential(
      credentialCipher,
      store,
      record,
      jsonBody(request),
      'test',
    );
    if ('error' in credential) return replyWithFieldError(reply, credential.error);

    const testedTs = new Date();
    const outcome = await runTest(request, tester, targetOf(record), credential.credential, id);
    try {
      await store.recordConnectionTest(id, outcome, testedTs, credential.credentialCiphertext);
      const updated = await store.getConnection(id);
      if (!updated) return notFound(reply, CONNECTION_NOT_FOUND, connectionNotFound(connectionId));
      return { outcome, testedTs: updated.lastTest?.testedTs ?? testedTs.toISOString(), connection: updated };
    } catch (error) {
      return replyWithMappedError(reply, error);
    }
  });
}
