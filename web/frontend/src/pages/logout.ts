import type { APIRoute } from 'astro';
import { backendBaseUrl, createBackendClient } from '../lib/backend-client.ts';
import { applySetCookies, SESSION_COOKIE_NAME } from '../lib/cookies.ts';

// Signs the user out on the backend and clears the browser cookie even when the backend cannot be reached,
// so the shared layout's sign-out form always ends on the login page.
export const POST: APIRoute = async ({ request, cookies, redirect }) => {
  const client = createBackendClient(backendBaseUrl(), request.headers.get('cookie'));
  const result = await client.logout();
  if (result.ok && result.value.setCookies.length > 0) {
    applySetCookies(cookies, result.value.setCookies);
  } else {
    cookies.delete(SESSION_COOKIE_NAME, { path: '/' });
  }
  return redirect('/login', 303);
};

export const GET: APIRoute = ({ redirect }) => redirect('/login', 303);
