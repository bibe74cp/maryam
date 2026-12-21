import assert from 'node:assert/strict';
import { test } from 'node:test';
import { formatTestedTs, isTestable, latestTestSummary } from './connection-display.ts';

test('test times are shown in UTC to the minute', () => {
  assert.equal(formatTestedTs('2026-12-21T10:11:13.000Z'), '2026-12-21 10:11 UTC');
  assert.equal(formatTestedTs('not a date'), 'not a date');
});

test('the latest test reads as not tested, succeeded or failed with its category', () => {
  assert.deepEqual(latestTestSummary(null), { state: 'untested', label: 'Not tested' });
  const base = { testedTs: '2026-12-21T10:11:13.000Z', message: 'x' };
  assert.deepEqual(latestTestSummary({ ...base, status: 'Succeeded', failureCategory: null }), { state: 'succeeded', label: 'Succeeded' });
  assert.deepEqual(latestTestSummary({ ...base, status: 'Failed', failureCategory: 'LoginFailed' }), {
    state: 'failed',
    label: 'Failed: Login failed',
  });
});

test('only Secret and Integrated connections can be tested', () => {
  assert.equal(isTestable('Secret'), true);
  assert.equal(isTestable('Integrated'), true);
  assert.equal(isTestable('ManagedIdentity'), false);
});
