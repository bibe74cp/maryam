import { defineMiddleware } from 'astro:middleware';
import { backendBaseUrl } from './lib/backend-client.ts';
import { guardRequest } from './lib/guard.ts';

// Every page goes through the guard first: only the login page and static assets are public, and the
// signed-in user it resolves is handed to the pages through Astro.locals.
export const onRequest = defineMiddleware(async (context, next) => {
  const url = new URL(context.request.url);
  const decision = await guardRequest({
    method: context.request.method,
    pathname: url.pathname,
    search: url.search,
    cookieHeader: context.request.headers.get('cookie'),
    backendUrl: backendBaseUrl(),
  });
  if (decision.action === 'redirect') return context.redirect(decision.location, 302);
  context.locals.user = decision.user;
  return next();
});
