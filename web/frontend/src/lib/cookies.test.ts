import assert from 'node:assert/strict';
import { test } from 'node:test';
import { applySetCookies, forwardSessionCookie, parseSetCookie, sessionCookieValue } from './cookies.ts';

test('the session cookie is read from a cookie header', () => {
  assert.equal(sessionCookieValue('theme=dark; maryam_session=abc123; other=1'), 'abc123');
  assert.equal(sessionCookieValue('maryam_session=first; maryam_session=second'), 'first');
  assert.equal(sessionCookieValue('maryam_session=abc=='), 'abc==');
});

test('another cookie with a similar name is not the session cookie', () => {
  assert.equal(sessionCookieValue('not_maryam_session=abc'), undefined);
  assert.equal(sessionCookieValue('maryam_session_extra=abc'), undefined);
  assert.equal(sessionCookieValue('maryam_session='), undefined);
  assert.equal(sessionCookieValue(''), undefined);
  assert.equal(sessionCookieValue(undefined), undefined);
  assert.equal(sessionCookieValue(null), undefined);
});

test('only the session cookie is forwarded to the backend', () => {
  assert.equal(forwardSessionCookie('theme=dark; maryam_session=abc123; other=1'), 'maryam_session=abc123');
  assert.equal(forwardSessionCookie('theme=dark'), undefined);
});

test('a login Set-Cookie header is parsed with its attributes', () => {
  const header =
    'maryam_session=token-value; Max-Age=28800; Path=/; Expires=Sun, 20 Dec 2026 12:00:00 GMT; HttpOnly; SameSite=Lax';
  assert.deepEqual(parseSetCookie(header), {
    name: 'maryam_session',
    value: 'token-value',
    options: {
      path: '/',
      maxAge: 28800,
      expires: new Date('Sun, 20 Dec 2026 12:00:00 GMT'),
      httpOnly: true,
      sameSite: 'lax',
    },
  });
});

test('a cleared cookie is parsed with an empty value and a zero age', () => {
  const parsed = parseSetCookie('maryam_session=; Max-Age=0; Path=/; HttpOnly; SameSite=Lax');
  assert.equal(parsed?.name, 'maryam_session');
  assert.equal(parsed?.value, '');
  assert.equal(parsed?.options.maxAge, 0);
  assert.equal(parsed?.options.path, '/');
});

test('a header without a name and value pair is ignored', () => {
  assert.equal(parseSetCookie('garbage'), undefined);
  assert.equal(parseSetCookie('=value; Path=/'), undefined);
});

test('relayed cookies keep the backend attributes; the age wins over the date', () => {
  const set: { name: string; value: string; options: unknown }[] = [];
  applySetCookies(
    {
      set(name, value, options) {
        set.push({ name, value, options });
      },
    },
    [
      'maryam_session=token; Max-Age=28800; Path=/; Expires=Sun, 20 Dec 2026 12:00:00 GMT; HttpOnly; SameSite=Lax',
      'garbage',
      'other=value; Path=/; Secure',
    ],
  );
  assert.deepEqual(set, [
    { name: 'maryam_session', value: 'token', options: { path: '/', maxAge: 28800, httpOnly: true, sameSite: 'lax' } },
    { name: 'other', value: 'value', options: { path: '/', secure: true } },
  ]);
});
