export const SESSION_COOKIE_NAME = 'maryam_session';

// Returns the value of the session cookie in a Cookie header, or undefined when it is absent.
export function sessionCookieValue(cookieHeader: string | null | undefined): string | undefined {
  if (!cookieHeader) return undefined;
  for (const part of cookieHeader.split(';')) {
    const separator = part.indexOf('=');
    if (separator === -1) continue;
    if (part.slice(0, separator).trim() !== SESSION_COOKIE_NAME) continue;
    const value = part.slice(separator + 1).trim();
    if (value) return value;
  }
  return undefined;
}

// The Cookie header to forward to the backend: only the session cookie, never the browser's other cookies.
export function forwardSessionCookie(cookieHeader: string | null | undefined): string | undefined {
  const value = sessionCookieValue(cookieHeader);
  return value ? `${SESSION_COOKIE_NAME}=${value}` : undefined;
}

export interface ParsedCookieOptions {
  path?: string;
  maxAge?: number;
  expires?: Date;
  httpOnly?: boolean;
  secure?: boolean;
  sameSite?: 'lax' | 'strict' | 'none';
}

export interface ParsedSetCookie {
  name: string;
  value: string;
  options: ParsedCookieOptions;
}

// Reads one Set-Cookie header sent by the backend so the frontend can relay the same cookie to the browser.
export function parseSetCookie(header: string): ParsedSetCookie | undefined {
  const [pair, ...attributes] = header.split(';');
  const separator = pair.indexOf('=');
  if (separator <= 0) return undefined;
  const name = pair.slice(0, separator).trim();
  if (!name) return undefined;
  const value = pair.slice(separator + 1).trim();
  const options: ParsedCookieOptions = {};
  for (const attribute of attributes) {
    const equal = attribute.indexOf('=');
    const attributeName = (equal === -1 ? attribute : attribute.slice(0, equal)).trim().toLowerCase();
    const attributeValue = equal === -1 ? '' : attribute.slice(equal + 1).trim();
    if (attributeName === 'path' && attributeValue) options.path = attributeValue;
    else if (attributeName === 'max-age' && /^-?\d+$/.test(attributeValue)) options.maxAge = Number(attributeValue);
    else if (attributeName === 'expires' && attributeValue) {
      const expires = new Date(attributeValue);
      if (!Number.isNaN(expires.getTime())) options.expires = expires;
    } else if (attributeName === 'httponly') options.httpOnly = true;
    else if (attributeName === 'secure') options.secure = true;
    else if (attributeName === 'samesite') {
      const sameSite = attributeValue.toLowerCase();
      if (sameSite === 'lax' || sameSite === 'strict' || sameSite === 'none') options.sameSite = sameSite;
    }
  }
  return { name, value, options };
}

export interface CookieSetter {
  set(name: string, value: string, options?: ParsedCookieOptions): void;
}

// Copies the Set-Cookie headers of a backend response onto the frontend response.
export function applySetCookies(cookies: CookieSetter, headers: string[]): void {
  for (const header of headers) {
    const parsed = parseSetCookie(header);
    if (!parsed) continue;
    const options = { ...parsed.options };
    // A cookie carries either an age or a date; the age wins when both are present.
    if (options.maxAge !== undefined) delete options.expires;
    cookies.set(parsed.name, parsed.value, options);
  }
}
