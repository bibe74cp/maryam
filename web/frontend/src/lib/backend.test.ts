import assert from 'node:assert/strict';
import { test } from 'node:test';
import { getBackendStatus } from './backend.ts';

const reply = (status: number, body: unknown): typeof fetch => async () =>
  new Response(JSON.stringify(body), { status });

test('backend and database up', async () => {
  const status = await getBackendStatus('http://backend:3000', reply(200, { status: 'ok', database: 'up' }));
  assert.deepEqual(status, { backend: 'up', database: 'up' });
});

test('backend up, database down', async () => {
  const status = await getBackendStatus('http://backend:3000', reply(503, { status: 'degraded', database: 'down' }));
  assert.deepEqual(status, { backend: 'up', database: 'down' });
});

test('backend unreachable', async () => {
  const unreachable: typeof fetch = async () => {
    throw new TypeError('fetch failed');
  };
  const status = await getBackendStatus('http://backend:3000', unreachable);
  assert.deepEqual(status, { backend: 'down', database: 'unknown' });
});

test('backend too slow', async () => {
  const hangs: typeof fetch = (_input, init) =>
    new Promise((_, reject) => init?.signal?.addEventListener('abort', () => reject(init.signal?.reason)));
  const status = await getBackendStatus('http://backend:3000', hangs, 50);
  assert.deepEqual(status, { backend: 'down', database: 'unknown' });
});

test('an unexpected answer counts as backend down', async () => {
  const status = await getBackendStatus('http://backend:3000', reply(500, 'oops'));
  assert.deepEqual(status, { backend: 'down', database: 'unknown' });
});
