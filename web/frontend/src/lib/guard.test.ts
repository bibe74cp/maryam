import assert from 'node:assert/strict';
import { test } from 'node:test';
import { guardRequest, isPublicAsset } from './guard.ts';

interface BackendAnswers {
  status: number;
  body: unknown;
}

function backend(answers: BackendAnswers) {
  const calls: { url: string; cookie: string | undefined }[] = [];
  const fetchImpl: typeof fetch = async (input, init) => {
    const headers = (init?.headers ?? {}) as Record<string, string>;
    calls.push({ url: String(input), cookie: headers.cookie });
    return new Response(JSON.stringify(answers.body), { status: answers.status });
  };
  return { calls, fetchImpl };
}

const signedIn = { status: 200, body: { userId: 1, username: 'alice' } };
const anonymous = { status: 401, body: { error: 'Authentication required.' } };

test('assets and static files need no session', () => {
  assert.equal(isPublicAsset('/_astro/theme.css'), true);
  assert.equal(isPublicAsset('/favicon.ico'), true);
  assert.equal(isPublicAsset('/robots.txt'), true);
  assert.equal(isPublicAsset('/clients'), false);
  assert.equal(isPublicAsset('/clients/1/edit'), false);
});

test('a visitor without a session is sent to the login page remembering the page', async () => {
  const fake = backend(anonymous);
  const decision = await guardRequest({
    method: 'GET',
    pathname: '/clients',
    search: '?page=2',
    cookieHeader: 'theme=dark',
    backendUrl: 'http://backend:3000',
    fetchImpl: fake.fetchImpl,
  });
  assert.deepEqual(decision, { action: 'redirect', location: '/login?next=%2Fclients%3Fpage%3D2' });
  // No session cookie: the backend is not even asked.
  assert.equal(fake.calls.length, 0);
});

test('the home page redirects to the plain login page', async () => {
  const fake = backend(anonymous);
  const decision = await guardRequest({
    method: 'GET',
    pathname: '/',
    search: '',
    cookieHeader: undefined,
    backendUrl: 'http://backend:3000',
    fetchImpl: fake.fetchImpl,
  });
  assert.deepEqual(decision, { action: 'redirect', location: '/login' });
});

test('a valid session lets the page render with the signed-in user', async () => {
  const fake = backend(signedIn);
  const decision = await guardRequest({
    method: 'GET',
    pathname: '/clients',
    search: '',
    cookieHeader: 'theme=dark; maryam_session=token',
    backendUrl: 'http://backend:3000',
    fetchImpl: fake.fetchImpl,
  });
  assert.deepEqual(decision, { action: 'next', user: { userId: 1, username: 'alice' } });
  assert.equal(fake.calls[0].url, 'http://backend:3000/api/auth/me');
  assert.equal(fake.calls[0].cookie, 'maryam_session=token');
});

test('a session the backend no longer knows is sent to the login page', async () => {
  const fake = backend(anonymous);
  const decision = await guardRequest({
    method: 'GET',
    pathname: '/connections',
    search: '',
    cookieHeader: 'maryam_session=expired',
    backendUrl: 'http://backend:3000',
    fetchImpl: fake.fetchImpl,
  });
  assert.deepEqual(decision, { action: 'redirect', location: '/login?next=%2Fconnections' });
});

test('an answer that is not a user does not let the visitor in', async () => {
  const fake = backend({ status: 200, body: { unexpected: true } });
  const decision = await guardRequest({
    method: 'GET',
    pathname: '/clients',
    search: '',
    cookieHeader: 'maryam_session=token',
    backendUrl: 'http://backend:3000',
    fetchImpl: fake.fetchImpl,
  });
  assert.deepEqual(decision, { action: 'redirect', location: '/login?next=%2Fclients' });
});

test('an unreachable backend keeps protected pages closed', async () => {
  const unreachable: typeof fetch = async () => {
    throw new TypeError('fetch failed');
  };
  const decision = await guardRequest({
    method: 'GET',
    pathname: '/clients',
    search: '',
    cookieHeader: 'maryam_session=token',
    backendUrl: 'http://backend:3000',
    fetchImpl: unreachable,
  });
  assert.deepEqual(decision, { action: 'redirect', location: '/login?next=%2Fclients' });
});

test('the home page still shows the status while the backend or the database is unavailable', async () => {
  const unreachable: typeof fetch = async () => {
    throw new TypeError('fetch failed');
  };
  const whenBackendDown = await guardRequest({
    method: 'GET',
    pathname: '/',
    search: '',
    cookieHeader: 'maryam_session=token',
    backendUrl: 'http://backend:3000',
    fetchImpl: unreachable,
  });
  assert.deepEqual(whenBackendDown, { action: 'next', user: undefined });

  const failing = backend({ status: 500, body: { error: 'Internal Server Error' } });
  const whenDatabaseDown = await guardRequest({
    method: 'GET',
    pathname: '/',
    search: '',
    cookieHeader: 'maryam_session=token',
    backendUrl: 'http://backend:3000',
    fetchImpl: failing.fetchImpl,
  });
  assert.deepEqual(whenDatabaseDown, { action: 'next', user: undefined });
});

test('the status page stays closed during an outage without a cookie or on other pages', async () => {
  const unreachable: typeof fetch = async () => {
    throw new TypeError('fetch failed');
  };
  const anonymous = await guardRequest({
    method: 'GET',
    pathname: '/',
    search: '',
    cookieHeader: undefined,
    backendUrl: 'http://backend:3000',
    fetchImpl: unreachable,
  });
  assert.deepEqual(anonymous, { action: 'redirect', location: '/login' });

  const clients = await guardRequest({
    method: 'GET',
    pathname: '/clients',
    search: '',
    cookieHeader: 'maryam_session=token',
    backendUrl: 'http://backend:3000',
    fetchImpl: unreachable,
  });
  assert.deepEqual(clients, { action: 'redirect', location: '/login?next=%2Fclients' });
});

test('the login page is public and does not call the backend without a cookie', async () => {
  const fake = backend(anonymous);
  const decision = await guardRequest({
    method: 'GET',
    pathname: '/login',
    search: '?next=%2Fclients',
    cookieHeader: undefined,
    backendUrl: 'http://backend:3000',
    fetchImpl: fake.fetchImpl,
  });
  assert.deepEqual(decision, { action: 'next', user: undefined });
  assert.equal(fake.calls.length, 0);
});

test('a signed-in visitor opening the login page is sent home', async () => {
  const fake = backend(signedIn);
  const decision = await guardRequest({
    method: 'GET',
    pathname: '/login',
    search: '',
    cookieHeader: 'maryam_session=token',
    backendUrl: 'http://backend:3000',
    fetchImpl: fake.fetchImpl,
  });
  assert.deepEqual(decision, { action: 'redirect', location: '/' });
});

test('the sign-out endpoint is reachable with or without a session', async () => {
  const fake = backend(anonymous);
  const withCookie = await guardRequest({
    method: 'POST',
    pathname: '/logout',
    search: '',
    cookieHeader: 'maryam_session=token',
    backendUrl: 'http://backend:3000',
    fetchImpl: fake.fetchImpl,
  });
  const withoutCookie = await guardRequest({
    method: 'POST',
    pathname: '/logout',
    search: '',
    cookieHeader: undefined,
    backendUrl: 'http://backend:3000',
    fetchImpl: fake.fetchImpl,
  });
  assert.deepEqual(withCookie, { action: 'next', user: undefined });
  assert.deepEqual(withoutCookie, { action: 'next', user: undefined });
});
