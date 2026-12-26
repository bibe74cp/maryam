import assert from 'node:assert/strict';
import type { FastifyServerOptions } from 'fastify';
import { Writable } from 'node:stream';
import { test } from 'node:test';
import { buildApp } from './app.js';
import { createCredentialCipher } from './credential-encryption.js';
import {
  AUTHENTICATION_REQUIRED_MESSAGE,
  INVALID_CREDENTIALS_MESSAGE,
  type AuthenticatedUser,
  type AuthStore,
  type SignInUser,
} from './auth.js';
import type { ConfigurationStore } from './configuration.js';
import { hashPassword } from './password.js';
import { SESSION_COOKIE_NAME, hashSessionToken } from './session.js';

const alicePassword = 'alice-password-123';
const bobPassword = 'bob-password-1234';
const aliceHash = await hashPassword(alicePassword);
const bobHash = await hashPassword(bobPassword);

interface StoredUser extends SignInUser {
  isActive: boolean;
}

interface StoredSession {
  userId: number;
  expiresAt: Date;
}

class MemoryAuthStore implements AuthStore {
  readonly users = new Map<string, StoredUser>();
  readonly sessions = new Map<string, StoredSession>();
  expiredCleanups = 0;

  addUser(user: StoredUser): void {
    this.users.set(user.username.toLowerCase(), user);
  }

  async findUserForSignIn(username: string): Promise<SignInUser | undefined> {
    const user = this.users.get(username.toLowerCase());
    if (!user || !user.isActive) return undefined;
    return { userId: user.userId, username: user.username, passwordHash: user.passwordHash };
  }

  async createSession(tokenHash: Buffer, userId: number, expiresAt: Date): Promise<void> {
    this.sessions.set(tokenHash.toString('hex'), { userId, expiresAt });
  }

  async findSession(tokenHash: Buffer): Promise<AuthenticatedUser | undefined> {
    const session = this.sessions.get(tokenHash.toString('hex'));
    if (!session || session.expiresAt.getTime() <= Date.now()) return undefined;
    const user = [...this.users.values()].find((candidate) => candidate.userId === session.userId);
    if (!user || !user.isActive) return undefined;
    return { userId: user.userId, username: user.username };
  }

  async deleteSession(tokenHash: Buffer): Promise<void> {
    this.sessions.delete(tokenHash.toString('hex'));
  }

  async deleteExpiredSessions(): Promise<void> {
    this.expiredCleanups += 1;
    for (const [key, session] of this.sessions) {
      if (session.expiresAt.getTime() <= Date.now()) this.sessions.delete(key);
    }
  }
}

function makeStore(): MemoryAuthStore {
  const store = new MemoryAuthStore();
  store.addUser({ userId: 1, username: 'alice', passwordHash: aliceHash, isActive: true });
  store.addUser({ userId: 2, username: 'bob', passwordHash: bobHash, isActive: false });
  return store;
}

function appWith(store: AuthStore, options: { sessionTtlHours?: number; logger?: FastifyServerOptions['logger'] } = {}) {
  return buildApp({
    checkDatabase: async () => {},
    authStore: store,
    // These tests never call a configuration route, so the store is never used.
    configurationStore: {} as ConfigurationStore,
    credentialCipher: createCredentialCipher(Buffer.alloc(32)),
    sessionTtlHours: options.sessionTtlHours,
    logger: options.logger ?? false,
  });
}

async function login(app: ReturnType<typeof appWith>, username: string, password: string) {
  return app.inject({ method: 'POST', url: '/api/auth/login', payload: { username, password } });
}

function setCookies(response: { headers: Record<string, unknown> }): string[] {
  const header = response.headers['set-cookie'];
  if (typeof header === 'string') return [header];
  return Array.isArray(header) ? (header as string[]) : [];
}

function sessionCookie(response: { headers: Record<string, unknown> }): string | undefined {
  return setCookies(response).find((cookie) => cookie.startsWith(`${SESSION_COOKIE_NAME}=`));
}

function sessionToken(response: { headers: Record<string, unknown> }): string | undefined {
  const cookie = sessionCookie(response);
  if (!cookie) return undefined;
  return cookie.split(';')[0].slice(SESSION_COOKIE_NAME.length + 1);
}

function cookieHeader(token: string): Record<string, string> {
  return { cookie: `${SESSION_COOKIE_NAME}=${token}` };
}

test('successful sign-in sets an HttpOnly SameSite=Lax cookie and stores only the token hash', async () => {
  const store = makeStore();
  const response = await login(appWith(store), 'alice', alicePassword);
  assert.equal(response.statusCode, 200);
  assert.deepEqual(response.json(), { userId: 1, username: 'alice' });

  const cookie = sessionCookie(response);
  assert.ok(cookie, 'a session cookie is set');
  assert.match(cookie, /HttpOnly/);
  assert.match(cookie, /SameSite=Lax/i);
  assert.match(cookie, /Path=\//);
  assert.equal(/\bSecure\b/i.test(cookie), false);
  assert.equal(/Domain=/i.test(cookie), false);

  const token = sessionToken(response)!;
  const storedKey = hashSessionToken(token).toString('hex');
  assert.equal(store.sessions.has(token), false);
  assert.equal(store.sessions.has(storedKey), true);
  const session = store.sessions.get(storedKey)!;
  const hoursLeft = (session.expiresAt.getTime() - Date.now()) / (60 * 60 * 1000);
  assert.ok(hoursLeft > 7.9 && hoursLeft <= 8, `session expires in ${hoursLeft} hours`);

  for (const text of [alicePassword, aliceHash, 'passwordHash']) {
    assert.equal(response.body.includes(text), false, `the body mentions "${text}"`);
  }
});

test('wrong password, unknown username and inactive account get the same generic 401', async () => {
  const store = makeStore();
  const app = appWith(store);
  const cases = [
    await login(app, 'alice', 'wrong-password-123'),
    await login(app, 'nobody', alicePassword),
    await login(app, 'bob', bobPassword),
    await app.inject({ method: 'POST', url: '/api/auth/login', payload: {} }),
  ];
  for (const response of cases) {
    assert.equal(response.statusCode, 401);
    assert.deepEqual(response.json(), { error: INVALID_CREDENTIALS_MESSAGE });
    assert.equal(sessionCookie(response), undefined);
    assert.equal(response.body.includes(alicePassword), false);
    assert.equal(response.body.includes(bobPassword), false);
    assert.equal(response.body.includes(aliceHash), false);
    assert.equal(response.body.includes(bobHash), false);
  }
  assert.equal(store.sessions.size, 0);
});

test('/api/auth/me returns the signed-in user and 401 without a valid session', async () => {
  const store = makeStore();
  const app = appWith(store);
  const loginResponse = await login(app, 'alice', alicePassword);
  const token = sessionToken(loginResponse)!;

  const me = await app.inject({ method: 'GET', url: '/api/auth/me', headers: cookieHeader(token) });
  assert.equal(me.statusCode, 200);
  assert.deepEqual(me.json(), { userId: 1, username: 'alice' });
  assert.equal(me.body.includes(aliceHash), false);

  const anonymous = await app.inject({ method: 'GET', url: '/api/auth/me' });
  assert.equal(anonymous.statusCode, 401);
  assert.deepEqual(anonymous.json(), { error: AUTHENTICATION_REQUIRED_MESSAGE });

  const unknown = await app.inject({ method: 'GET', url: '/api/auth/me', headers: cookieHeader('not-a-real-token') });
  assert.equal(unknown.statusCode, 401);
  assert.deepEqual(unknown.json(), { error: AUTHENTICATION_REQUIRED_MESSAGE });
});

test('logout invalidates the session and clears the cookie', async () => {
  const store = makeStore();
  const app = appWith(store);
  const loginResponse = await login(app, 'alice', alicePassword);
  const token = sessionToken(loginResponse)!;

  const logout = await app.inject({ method: 'POST', url: '/api/auth/logout', headers: cookieHeader(token) });
  assert.equal(logout.statusCode, 200);
  const cleared = sessionCookie(logout);
  assert.ok(cleared, 'the session cookie is cleared');
  assert.match(cleared, /^maryam_session=;/);
  assert.match(cleared, /HttpOnly/);
  assert.match(cleared, /SameSite=Lax/i);
  assert.match(cleared, /Path=\//);
  assert.match(cleared, /Expires=Thu, 01 Jan 1970 00:00:00 GMT/i);
  assert.equal(store.sessions.size, 0);

  const after = await app.inject({ method: 'GET', url: '/api/auth/me', headers: cookieHeader(token) });
  assert.equal(after.statusCode, 401);
  assert.deepEqual(after.json(), { error: AUTHENTICATION_REQUIRED_MESSAGE });
});

test('every route except health and login requires a session', async () => {
  const store = makeStore();
  const app = appWith(store);
  app.get('/api/protected', async (request) => ({ username: request.user?.username ?? null }));

  const anonymous = await app.inject({ method: 'GET', url: '/api/protected' });
  assert.equal(anonymous.statusCode, 401);
  assert.deepEqual(anonymous.json(), { error: AUTHENTICATION_REQUIRED_MESSAGE });

  const logout = await app.inject({ method: 'POST', url: '/api/auth/logout' });
  assert.equal(logout.statusCode, 401);
  assert.deepEqual(logout.json(), { error: AUTHENTICATION_REQUIRED_MESSAGE });

  const health = await app.inject({ method: 'GET', url: '/health' });
  assert.equal(health.statusCode, 200);
  assert.deepEqual(health.json(), { status: 'ok', database: 'up' });

  const loginResponse = await login(app, 'alice', alicePassword);
  const token = sessionToken(loginResponse)!;
  const authenticated = await app.inject({ method: 'GET', url: '/api/protected', headers: cookieHeader(token) });
  assert.equal(authenticated.statusCode, 200);
  assert.deepEqual(authenticated.json(), { username: 'alice' });
});

test('an expired session is refused and removed', async () => {
  const store = makeStore();
  const app = appWith(store);
  const token = 'expired-session-token';
  store.sessions.set(hashSessionToken(token).toString('hex'), { userId: 1, expiresAt: new Date(Date.now() - 1000) });

  const response = await app.inject({ method: 'GET', url: '/api/auth/me', headers: cookieHeader(token) });
  assert.equal(response.statusCode, 401);
  assert.deepEqual(response.json(), { error: AUTHENTICATION_REQUIRED_MESSAGE });
  assert.equal(store.sessions.size, 0);
  assert.ok(store.expiredCleanups > 0);
});

test('the session lifetime is fixed at sign-in from the setting', async () => {
  const store = makeStore();
  const response = await login(appWith(store, { sessionTtlHours: 2 }), 'alice', alicePassword);
  const token = sessionToken(response)!;
  const session = store.sessions.get(hashSessionToken(token).toString('hex'))!;
  const hoursLeft = (session.expiresAt.getTime() - Date.now()) / (60 * 60 * 1000);
  assert.ok(hoursLeft > 1.9 && hoursLeft <= 2, `session expires in ${hoursLeft} hours`);
});

test('unexpected failures answer with a generic 500 and leak nothing', async () => {
  const store = makeStore();
  const failing: AuthStore = {
    async findUserForSignIn() {
      throw new Error(`database failed while checking ${alicePassword}`);
    },
    createSession: (tokenHash, userId, expiresAt) => store.createSession(tokenHash, userId, expiresAt),
    findSession: (tokenHash) => store.findSession(tokenHash),
    deleteSession: (tokenHash) => store.deleteSession(tokenHash),
    deleteExpiredSessions: () => store.deleteExpiredSessions(),
  };
  const app = appWith(failing);
  const response = await login(app, 'alice', alicePassword);
  assert.equal(response.statusCode, 500);
  assert.deepEqual(response.json(), { error: 'Internal server error.' });
  assert.equal(response.body.includes(alicePassword), false);
  assert.equal(response.body.includes('database failed'), false);
});

test('no password, hash or token is written to the log', async () => {
  const logs: string[] = [];
  const stream = new Writable({
    write(chunk, _encoding, callback) {
      logs.push(String(chunk));
      callback();
    },
  });
  const store = makeStore();
  const app = appWith(store, { logger: { level: 'info', stream } });
  await login(app, 'alice', 'wrong-password-123');
  const loginResponse = await login(app, 'alice', alicePassword);
  const token = sessionToken(loginResponse)!;
  await app.inject({ method: 'GET', url: '/api/auth/me', headers: cookieHeader(token) });
  await app.inject({ method: 'POST', url: '/api/auth/logout', headers: cookieHeader(token) });

  const output = logs.join('');
  assert.ok(output.length > 0, 'the logger wrote something');
  for (const secret of ['wrong-password-123', alicePassword, aliceHash, token]) {
    assert.equal(output.includes(secret), false, `the log mentions "${secret}"`);
  }
});

test('logout accepts a JSON content type with an empty body', async () => {
  const store = makeStore();
  const app = appWith(store);
  const loginResponse = await login(app, 'alice', alicePassword);
  const token = sessionToken(loginResponse)!;

  const response = await app.inject({
    method: 'POST',
    url: '/api/auth/logout',
    headers: { ...cookieHeader(token), 'content-type': 'application/json' },
    payload: '',
  });
  assert.equal(response.statusCode, 200);
  assert.equal(store.sessions.size, 0);
});

test('a malformed JSON body is a client error, not a server failure', async () => {
  const app = appWith(makeStore());
  const response = await app.inject({
    method: 'POST',
    url: '/api/auth/login',
    headers: { 'content-type': 'application/json' },
    payload: '{"username":',
  });
  assert.equal(response.statusCode, 400);
  assert.deepEqual(response.json(), { error: 'Invalid request.' });
});
