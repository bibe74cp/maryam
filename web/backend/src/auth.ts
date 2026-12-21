import cookie from '@fastify/cookie';
import type { FastifyInstance, FastifyRequest } from 'fastify';
import { verifyPassword } from './password.js';
import { SESSION_COOKIE_NAME, generateSessionToken, hashSessionToken } from './session.js';

export interface AuthenticatedUser {
  userId: number;
  username: string;
}

export interface SignInUser extends AuthenticatedUser {
  passwordHash: string;
}

export interface AuthStore {
  // Returns the active user with that username, or undefined when unknown or inactive.
  findUserForSignIn(username: string): Promise<SignInUser | undefined>;
  createSession(tokenHash: Buffer, userId: number, expiresAt: Date): Promise<void>;
  // Returns the user of a session that exists, has not expired and is still active.
  findSession(tokenHash: Buffer): Promise<AuthenticatedUser | undefined>;
  deleteSession(tokenHash: Buffer): Promise<void>;
  deleteExpiredSessions(): Promise<void>;
}

declare module 'fastify' {
  interface FastifyRequest {
    user?: AuthenticatedUser;
    // The SHA-256 hash of the session token of a signed-in request: identifies the session without the token.
    sessionTokenHash?: Buffer;
  }
}

export const AUTHENTICATION_REQUIRED_MESSAGE = 'Authentication required.';
export const INVALID_CREDENTIALS_MESSAGE = 'Invalid username or password.';

// A valid hash of a value nobody knows, verified when the username is unknown so both failure paths cost the same.
const DUMMY_PASSWORD_HASH =
  '$argon2id$v=19$m=19456,t=2,p=1$ENkgomkoh+VkYhxNewvwAw$UB3o0RmiY6pyb5B2n6Cy3wqd38AS3ZTOHHFYo/VpJBQ';

export interface AuthOptions {
  store: AuthStore;
  sessionTtlHours: number;
}

function isPublicRequest(request: FastifyRequest): boolean {
  const path = request.url.split('?')[0];
  return (request.method === 'GET' && path === '/health') || (request.method === 'POST' && path === '/api/auth/login');
}

// Reads one cookie without depending on plugin hook order.
function readCookie(header: string | undefined, name: string): string | undefined {
  if (!header) return undefined;
  for (const part of header.split(';')) {
    const separator = part.indexOf('=');
    if (separator === -1) continue;
    if (part.slice(0, separator).trim() !== name) continue;
    const raw = part.slice(separator + 1).trim();
    try {
      return decodeURIComponent(raw);
    } catch {
      return raw;
    }
  }
  return undefined;
}

export function registerAuth(app: FastifyInstance, { store, sessionTtlHours }: AuthOptions): void {
  app.register(cookie);

  app.addHook('onRequest', async (request, reply) => {
    if (isPublicRequest(request)) return;
    const token = readCookie(request.headers.cookie, SESSION_COOKIE_NAME);
    if (!token) {
      return reply.code(401).send({ error: AUTHENTICATION_REQUIRED_MESSAGE });
    }
    await store.deleteExpiredSessions();
    const tokenHash = hashSessionToken(token);
    const user = await store.findSession(tokenHash);
    if (!user) {
      return reply.code(401).send({ error: AUTHENTICATION_REQUIRED_MESSAGE });
    }
    request.user = user;
    request.sessionTokenHash = tokenHash;
  });

  app.post('/api/auth/login', async (request, reply) => {
    const body = (request.body ?? {}) as Record<string, unknown>;
    const username = typeof body.username === 'string' ? body.username : '';
    const password = typeof body.password === 'string' ? body.password : '';
    const user = username ? await store.findUserForSignIn(username) : undefined;
    const passwordMatches = await verifyPassword(password, user?.passwordHash ?? DUMMY_PASSWORD_HASH);
    if (!user || !passwordMatches) {
      return reply.code(401).send({ error: INVALID_CREDENTIALS_MESSAGE });
    }

    await store.deleteExpiredSessions();
    const token = generateSessionToken();
    const expiresAt = new Date(Date.now() + sessionTtlHours * 60 * 60 * 1000);
    await store.createSession(hashSessionToken(token), user.userId, expiresAt);
    reply.setCookie(SESSION_COOKIE_NAME, token, {
      httpOnly: true,
      sameSite: 'lax',
      path: '/',
      expires: expiresAt,
    });
    return { userId: user.userId, username: user.username };
  });

  app.post('/api/auth/logout', async (request, reply) => {
    const token = readCookie(request.headers.cookie, SESSION_COOKIE_NAME);
    if (token) await store.deleteSession(hashSessionToken(token));
    reply.clearCookie(SESSION_COOKIE_NAME, { httpOnly: true, sameSite: 'lax', path: '/' });
    return { ok: true };
  });

  app.get('/api/auth/me', async (request, reply) => {
    const user = request.user;
    if (!user) {
      return reply.code(401).send({ error: AUTHENTICATION_REQUIRED_MESSAGE });
    }
    return { userId: user.userId, username: user.username };
  });
}
