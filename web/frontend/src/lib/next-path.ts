// Only local paths are accepted as a post-sign-in destination: a single leading slash, no scheme, no
// protocol-relative address ("//host") and no backslash (browsers treat "/\" like "//").
export function safeNextPath(raw: unknown): string {
  if (typeof raw !== 'string' || raw.length === 0) return '/';
  if (raw[0] !== '/') return '/';
  if (raw.startsWith('//') || raw.includes('\\')) return '/';
  if (/[\u0000-\u001f\u007f]/.test(raw)) return '/';
  // Sending the visitor back to the login or sign-out routes would loop or sign them out again.
  const path = raw.split('?')[0];
  if (path === '/login' || path === '/logout') return '/';
  return raw;
}

// The login page address that remembers where to go after signing in.
export function loginLocation(next: string): string {
  const safe = safeNextPath(next);
  return safe === '/' ? '/login' : `/login?next=${encodeURIComponent(safe)}`;
}
