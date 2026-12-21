import assert from 'node:assert/strict';
import { test } from 'node:test';
import { themePreference } from './theme.ts';

test('an explicit theme is read from a cookie header', () => {
  assert.equal(themePreference('theme=dark'), 'dark');
  assert.equal(themePreference('theme=light'), 'light');
  assert.equal(themePreference('maryam_session=abc; theme=dark; other=1'), 'dark');
});

test('no theme preference when the cookie is absent or another cookie has a similar name', () => {
  assert.equal(themePreference(undefined), undefined);
  assert.equal(themePreference(null), undefined);
  assert.equal(themePreference(''), undefined);
  assert.equal(themePreference('maryam_session=abc123'), undefined);
  assert.equal(themePreference('not_theme=dark'), undefined);
  assert.equal(themePreference('theme_extra=dark'), undefined);
});

test('a malformed theme value is ignored', () => {
  assert.equal(themePreference('theme='), undefined);
  assert.equal(themePreference('theme=system'), undefined);
  assert.equal(themePreference('theme=DARK'), undefined);
  assert.equal(themePreference('theme=dark; theme=light'), 'dark');
});
