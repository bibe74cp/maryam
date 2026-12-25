import { timingSafeEqual } from 'node:crypto';
import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import { createCredentialStore, InvalidSecretError, isValidSecretName, MAX_SECRET_BYTES } from './credential-store.js';

const MAX_BODY_BYTES = 16 * 1024;
const GENERIC_STORE_ERROR = 'Windows Credential Manager could not complete the operation.';

class RequestError extends Error {
  constructor(statusCode, message) {
    super(message);
    this.statusCode = statusCode;
  }
}

function authorized(request, token) {
  const header = request.headers.authorization ?? '';
  const match = /^Bearer ([A-Fa-f0-9]{64})$/.exec(header);
  if (!match) return false;
  const supplied = Buffer.from(match[1], 'hex');
  const expected = Buffer.from(token, 'hex');
  return supplied.length === expected.length && timingSafeEqual(supplied, expected);
}

async function jsonBody(request) {
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.length;
    if (size > MAX_BODY_BYTES) throw new RequestError(413, 'Request body is too large.');
    chunks.push(chunk);
  }
  let body;
  try {
    body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
  } catch {
    throw new RequestError(400, 'Request body must be valid JSON.');
  }
  if (body === null || typeof body !== 'object' || Array.isArray(body)) {
    throw new RequestError(400, 'Request body must be a JSON object.');
  }
  return body;
}

function send(reply, statusCode, body) {
  reply.writeHead(statusCode, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
  reply.end(JSON.stringify(body));
}

function secretName(pathname) {
  const match = /^\/api\/vault\/([^/]+)$/.exec(pathname);
  if (!match) return undefined;
  let name;
  try {
    name = decodeURIComponent(match[1]);
  } catch {
    throw new RequestError(400, 'Secret name is not valid.');
  }
  if (!isValidSecretName(name)) throw new RequestError(400, 'Secret name is not valid.');
  return name;
}

export function createVaultBridgeServer({ store = createCredentialStore(), token }) {
  if (!/^[A-Fa-f0-9]{64}$/.test(token ?? '')) {
    throw new Error('VAULT_BRIDGE_TOKEN must be 32 random bytes encoded as 64 hexadecimal characters.');
  }

  return createServer(async (request, reply) => {
    try {
      const url = new URL(request.url ?? '/', 'http://vault-bridge.local');
      if (!authorized(request, token)) {
        send(reply, 401, { error: 'Authentication required.' });
        return;
      }

      if (url.pathname === '/health' && request.method === 'GET') {
        send(reply, 200, { status: 'ok' });
        return;
      }

      if (url.pathname === '/api/vault' && request.method === 'GET') {
        send(reply, 200, { secrets: store.list() });
        return;
      }

      const name = secretName(url.pathname);
      if (name === undefined) {
        send(reply, 404, { error: 'Vault operation not found.' });
        return;
      }

      if (request.method === 'GET') {
        const value = store.resolve(name);
        if (value === undefined) {
          send(reply, 404, { error: 'Secret was not found in Windows Credential Manager.' });
          return;
        }
        send(reply, 200, { value });
        return;
      }

      if (request.method === 'PUT') {
        const body = await jsonBody(request);
        if (typeof body.value !== 'string' || body.value.length === 0 || Buffer.byteLength(body.value, 'utf8') > MAX_SECRET_BYTES) {
          throw new InvalidSecretError(`Secret value must be text of 1 to ${MAX_SECRET_BYTES} UTF-8 bytes.`);
        }
        send(reply, 200, store.save(name, body.value));
        return;
      }

      if (request.method === 'DELETE') {
        if (!store.delete(name)) {
          send(reply, 404, { error: 'Secret was not found in Windows Credential Manager.' });
          return;
        }
        send(reply, 200, { ok: true });
        return;
      }

      send(reply, 405, { error: 'Method not allowed.' });
    } catch (error) {
      if (error instanceof RequestError) {
        send(reply, error.statusCode, { error: error.message });
      } else if (error instanceof InvalidSecretError) {
        send(reply, 400, { error: error.message });
      } else {
        send(reply, 503, { error: GENERIC_STORE_ERROR });
      }
    }
  });
}

async function run() {
  if (process.platform !== 'win32') {
    throw new Error('The Maryam vault bridge currently supports Windows hosts only.');
  }
  const token = process.env.VAULT_BRIDGE_TOKEN;
  const host = process.env.VAULT_BRIDGE_BIND_HOST ?? '127.0.0.1';
  const port = Number(process.env.VAULT_BRIDGE_PORT ?? '3101');
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('VAULT_BRIDGE_PORT must be between 1 and 65535.');

  const server = createVaultBridgeServer({ token });
  await new Promise((resolve, reject) => {
    server.once('error', reject);
    server.listen(port, host, resolve);
  });
  process.stdout.write(`Maryam vault bridge listening on ${host}:${port}\n`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  run().catch((error) => {
    process.stderr.write(`${error.message}\n`);
    process.exitCode = 1;
  });
}
