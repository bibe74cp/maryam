export const THEME_COOKIE_NAME = 'theme';

export type Theme = 'light' | 'dark';

// Returns the explicitly chosen theme from the Cookie header, or undefined when the visitor has not chosen
// one (or the value is not a known theme), so the stylesheet can fall back to the system preference.
export function themePreference(cookieHeader: string | null | undefined): Theme | undefined {
  if (!cookieHeader) return undefined;
  for (const part of cookieHeader.split(';')) {
    const separator = part.indexOf('=');
    if (separator === -1) continue;
    if (part.slice(0, separator).trim() !== THEME_COOKIE_NAME) continue;
    const value = part.slice(separator + 1).trim();
    return value === 'light' || value === 'dark' ? value : undefined;
  }
  return undefined;
}
