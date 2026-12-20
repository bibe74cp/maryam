import { createBackendClient } from './backend-client.ts';
import { forwardSessionCookie } from './cookies.ts';
import { loginLocation } from './next-path.ts';
import type { SignedInUser } from './user.ts';

export type GuardDecision =
  | { action: 'next'; user: SignedInUser | undefined }
  | { action: 'redirect'; location: string };

export interface GuardRequest {
  method: string;
  pathname: string;
  search: string;
  cookieHeader: string | null | undefined;
  backendUrl: string;
  fetchImpl?: typeof fetch;
}

// Astro assets and any static file (a last path segment with a dot, such as /favicon.ico) need no session.
export function isPublicAsset(pathname: string): boolean {
  if (pathname === '/_astro' || pathname.startsWith('/_astro/')) return true;
  if (pathname === '/_image' || pathname.startsWith('/_image/')) return true;
  const lastSegment = pathname.slice(pathname.lastIndexOf('/') + 1);
  return lastSegment.includes('.');
}

export type SessionCheck =
  | { state: 'signed-in'; user: SignedInUser }
  | { state: 'signed-out' }
  | { state: 'unavailable' };

// Asks the backend who the session cookie belongs to. A clear "no" (401, or an answer that is not a user) is
// "signed-out"; an unreachable or failing backend is "unavailable", so a database or backend outage can be
// told apart from an expired session.
export async function checkSession(
  backendUrl: string,
  cookieHeader: string | null | undefined,
  fetchImpl: typeof fetch = fetch,
): Promise<SessionCheck> {
  if (!forwardSessionCookie(cookieHeader)) return { state: 'signed-out' };
  const result = await createBackendClient(backendUrl, cookieHeader, fetchImpl).me();
  if (result.ok) {
    const { userId, username } = (result.value ?? {}) as Partial<SignedInUser>;
    if (typeof userId === 'number' && typeof username === 'string') {
      return { state: 'signed-in', user: { userId, username } };
    }
    return { state: 'signed-out' };
  }
  if (result.error.status === 0 || result.error.status >= 500) return { state: 'unavailable' };
  return { state: 'signed-out' };
}

// The home page is the status page: a visitor holding a session cookie still sees which part of the stack is
// down while the backend or the database cannot confirm the session. Every other page stays closed.
function showsStatusDuringOutage(pathname: string, cookieHeader: string | null | undefined): boolean {
  return pathname === '/' && forwardSessionCookie(cookieHeader) !== undefined;
}

// Decides whether a request may render: the login page and assets are public, everything else needs a session.
export async function guardRequest(request: GuardRequest): Promise<GuardDecision> {
  const method = request.method.toUpperCase();
  const fetchImpl = request.fetchImpl ?? fetch;

  if (request.pathname === '/login') {
    // A signed-in visitor opening the form is sent home; the form post itself is still handled by the page.
    if (method !== 'GET' && method !== 'HEAD') return { action: 'next', user: undefined };
    const session = await checkSession(request.backendUrl, request.cookieHeader, fetchImpl);
    if (session.state === 'signed-in') return { action: 'redirect', location: '/' };
    return { action: 'next', user: undefined };
  }
  if (request.pathname === '/logout') return { action: 'next', user: undefined };
  if (isPublicAsset(request.pathname)) return { action: 'next', user: undefined };

  const requested = `${request.pathname}${request.search}`;
  const session = await checkSession(request.backendUrl, request.cookieHeader, fetchImpl);
  if (session.state === 'signed-in') return { action: 'next', user: session.user };
  if (session.state === 'unavailable' && showsStatusDuringOutage(request.pathname, request.cookieHeader)) {
    return { action: 'next', user: undefined };
  }
  return { action: 'redirect', location: loginLocation(requested) };
}
