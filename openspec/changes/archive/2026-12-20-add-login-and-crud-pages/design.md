# Design

## Context

See `proposal.md` for the motivation and the capability deltas under `specs/` for the required behavior.

The current stack is a `mssql`-backed Fastify backend (`web/backend`, Node 24, TypeScript) that only exposes `GET /health`, and an Astro SSR frontend (`web/frontend`, Tailwind v4) with a single home page that calls the backend over the Compose network using `BACKEND_URL`. The Maryam database (`core/maryam-db`) is an SDK-style SQL project with schemas `cfg` (client registry and environments) and `meta`, plus stored-procedure-based writes in `cfg.Procedures` that raise `THROW 51xxx` with messages naming the offending value. The backend connects with the development `sa` login. Both web containers run from mounted source with packages in named volumes and run their tests inside containers.

Constraints that shape the design:

- The database procedures are the single place where registry rules live; the pages must not duplicate them.
- Existing SQL Server check constraints are written carefully for `sqlpackage` (no `IN` lists, no character ranges in `LIKE`); new objects must follow the same conventions.
- The backend is published on loopback only, the frontend reaches it by service name; no new secret may be committed.
- Everything must keep working from `docker-compose up -d` with only the `.env` file.

## Goals / Non-Goals

**Goals:**

- A signed-in-only application whose session state is server-side, survives frontend hot reloads and backend restarts, and can be validated in one call by the frontend.
- One validation path for configuration changes: SQL procedures enforce the rules; the API only transports values and maps errors.
- CRUD screens that are plain SSR pages with server-side form handling, testable helpers, and no client-side framework.
- Clear separation of the new application data (users, sessions) from the client-registry configuration schema.

**Non-Goals:**

- Role-based authorization, account UI, self-registration, password reset, lockout or rate limiting (see proposal).
- Sliding session renewal, "remember me", or cross-device session listing.
- CSRF tokens beyond what `SameSite=Lax` and JSON-only mutation endpoints provide.
- Production hardening: TLS, `Secure` cookies, least-privilege SQL login, non-development images.
- Database-level auditing of configuration changes.

## Decisions

### Application data lives in a new `app` schema

Add a schema `app` under `core/maryam-db/app/` with `Tables/AppUser.sql`, `Tables/AppUserSession.sql`, and procedures. Users and sessions are the web application's data, not client registry configuration, so they do not belong in `cfg`; `meta` is for warehouse metadata. The SDK-style `.sqlproj` picks the files up automatically.

- `app.AppUser`: `UserId INT IDENTITY` PK, `Username NVARCHAR(100)` unique (database collation is case-insensitive, giving case-insensitive uniqueness), `PasswordHash VARCHAR(256)` holding an encoded PHC-style string, `IsActive BIT`, `CreatedAt DATETIME2` UTC default.
- `app.AppUserSession`: `TokenHash BINARY(32)` PK (SHA-256 of the cookie token), `UserId` FK to `app.AppUser`, `CreatedAt`, `ExpiresAt`. Index on `UserId` and `ExpiresAt`. A FK from sessions to users plus `ON DELETE NO ACTION`; accounts are disabled, not deleted. Disabling a user deletes their sessions in the procedure so no query has to trust `IsActive` alone.

*Alternatives:* putting users in `cfg` (mixes identity with client configuration); storing sessions in backend memory (lost on the nodemon restart that source changes trigger, and impossible to validate from the frontend without extra coupling); JWT cookies (cannot be revoked on sign-out or disable without a denylist, which is a session table anyway).

### Password hashes are produced with Node's built-in Argon2id

The backend hashes passwords with `crypto.argon2` from `node:crypto` (Argon2id, 16-byte random salt, 32-byte tag, 19 MiB memory, 2 passes, 1 lane) and stores the parameters, salt and tag in one encoded string (`$argon2id$v=19$m=19456,t=2,p=1$<salt>$<hash>`). Verification parses the stored parameters and compares with `timingSafeEqual`; re-hashing on parameter changes is unnecessary at this scale. The password-hashing module exposes `hashPassword` and `verifyPassword` and does not touch the database, so it is tested directly.

The container runs `node:24-slim`; the implementation first confirms `typeof crypto.argon2 === 'function'` in that image. If the resolved Node 24 build lacks it, the fallback is the maintained `argon2` npm package behind the same module interface, and the image tag is pinned; the proposal's "no other runtime package expected" is the default, not a constraint to violate the spec.

*Alternatives:* bcrypt/scrypt via a package (extra native dependency; Argon2id is the current recommendation); storing a SHA hash (fast to brute-force); hashing in SQL Server (needs a cryptographic primitive SQL Server does not provide out of the box, and would put plaintext passwords in T-SQL batches).

Passwords are validated in the backend before hashing: minimum 12 characters, never logged, never returned. The CLI checks the same rule; the database stores only the encoded hash.

### Sessions are opaque random tokens stored hashed

On successful sign-in the backend generates 32 random bytes (`crypto.randomBytes`), sends them base64url-encoded in the cookie `maryam_session`, and stores only `SHA-256(token)` in `app.AppUserSession`. Each authenticated request hashes the presented token and looks up the session joined to an active user with `ExpiresAt > SYSUTCDATETIME()`. Sign-out deletes the row; disabling a user deletes all their rows. Expired rows are deleted opportunistically by a procedure called on login and on lookup.

The session lifetime comes from `SESSION_TTL_HOURS` (optional setting, default 8, validated as a positive number at startup) and is fixed at login (no sliding renewal). Cookie attributes: `HttpOnly`, `SameSite=Lax`, `Path=/`, no `Domain`, and `Secure` not set for the loopback HTTP development stack.

*Alternatives:* storing the raw token (a read of the session table would let someone sign in); one long-lived signing secret in `.env` (JWT-style, adds a secret to manage and loses server-side revocation).

### Authentication flow: frontend server relays, backend owns the session

- Backend endpoints: `POST /api/auth/login` (JSON `{username, password}`, returns the signed-in user and sets/refreshes the cookie; generic 401 on bad credentials or inactive account, same message and timing-independent flow — verify against a dummy hash when the username is unknown), `POST /api/auth/logout` (deletes the session, expires the cookie), `GET /api/auth/me` (returns the signed-in user or 401).
- Backend guards every route except `GET /health` and `POST /api/auth/login` with a Fastify hook that resolves the session from the cookie and attaches the user; missing/invalid/expired sessions get `401 {error: "Authentication required."}`. Health stays public for the Compose healthcheck.
- Frontend middleware (`src/middleware.ts`) protects every route except `/login`, `/logout` (POST), `_astro` assets and static files: it calls the backend `GET /api/auth/me` forwarding the incoming `Cookie` and, on 401, redirects to `/login?next=<path+query>`. `next` is accepted only when it is a local path starting with a single `/` (not `//`, no scheme, no backslash) to avoid open redirects. Authenticated visitors opening `/login` are sent to `/`.
- The login page posts a form to a frontend server endpoint that calls the backend login with `BACKEND_URL`, relays the `Set-Cookie` value to the browser, and answers `303` to the safe `next` or `/`; on 401 it re-renders the form with the generic error and the username. Logout is a POST form on the shared layout that calls backend logout, clears the cookie and redirects to `/login`.
- SSR pages fetch data from backend endpoints server-side, forwarding the incoming cookie. A 401 mid-request (session expired between middleware and data call) redirects to login. The browser never calls the backend directly; calls always use the Compose service name. This keeps working on any published ports and avoids CORS.

*Alternatives:* browser-side calls to `http://127.0.0.1:3000` with CORS and credentials (extra configuration, breaks when ports change, session cookie is host-scoped anyway); Astro actions for every mutation (works, but plain form POST endpoints keep the pages framework-agnostic and are easy to exercise in the end-to-end script); duplicating auth state in the frontend session (two sources of truth).

Backend mutations require JSON bodies; combined with `SameSite=Lax` and frontend forms posting same-origin to Astro endpoints, this is the CSRF posture for this change.

### Backend API mirrors the five configuration records and calls the procedures

REST-shaped routes under `/api`:

| Resource | Routes |
| --- | --- |
| Clients | `GET /api/clients`, `POST /api/clients`, `GET /api/clients/:clientId`, `PUT /api/clients/:clientId`, `DELETE /api/clients/:clientId` |
| Servers | `GET /api/servers`, `POST /api/servers`, `GET /api/servers/:clientId`, `PUT /api/servers/:clientId`, `DELETE /api/servers/:clientId` |
| Client databases | `GET /api/client-databases`, `POST /api/client-databases`, `GET /api/client-databases/:databaseId`, `PUT /api/client-databases/:databaseId`, `DELETE /api/client-databases/:databaseId` |
| Connections | `GET /api/connections`, `POST /api/connections`, `GET /api/connections/:connectionId`, `PUT /api/connections/:connectionId`, `DELETE /api/connections/:connectionId` |
| Environments | `GET /api/environments`, `GET /api/environments/:code`, `PUT /api/environments/:code`; `POST`/`DELETE` answer 405 |

A server is identified by its client (`ClientId` is its primary key), hence `/api/servers/:clientId`. Reads use parameterized SELECTs (including `cfg.vTopology` where useful); every write calls a `cfg` stored procedure with typed parameters (`mssql` input/output parameters), so constraints, checks and error messages stay in SQL. Add procedures return the new identifier (`AddClient` and `AddConnection` already output it; `AddDatabase` gains `@DatabaseId OUTPUT`; `AddServer` is identified by its client id). New procedures: `UpdateClient`, `DeleteClient`, `UpdateServer`, `DeleteServer`, `UpdateDatabase`, `DeleteDatabase`, `UpdateConnection`, `DeleteConnection`, `UpdateEnvironment`.

Validation and error contract:

- Procedures keep raising `THROW 51xxx` with messages naming the offending value. The backend maps SQL error numbers `51000–51999` to HTTP 400 with `{error: <message>}` and a stable `code`. Unknown-record cases raised by update/delete procedures use numbers in the `51900–51999` block and map to HTTP 404 with a message the form can show. Any other SQL or runtime error maps to a generic 500, logged server-side without credentials, parameters or password values.
- The API echoes the procedure message verbatim (it already names the offending value and never includes a secret typed into a credential reference, per the existing `AddConnection` rule). Form pages display that message and keep the submitted values.
- Update/delete procedures act on their own target row; update/delete of a missing row raises the not-found block rather than silently succeeding.
- Server rename: `UpdateServer` also updates `cfg.Connection.ServerName` for that client in the same transaction, because connections describe the client's server. `DeleteServer` refuses while that client has recorded databases or connections; `DeleteClient` refuses while it has a server, databases, connections or sources; `DeleteConnection` refuses while a `meta.Source` references it; `DeleteDatabase` always removes the client database record (nothing references it). Delete procedures check references explicitly and throw a message naming what still references the record, keeping the FK constraint as a final guard (catching 547 as the existing procedures do).
- `UpdateEnvironment` accepts only DEV/QA/PROD, validates blank display name and unique sort order, and never inserts/deletes environment rows.

API responses for connections include the stored `CredentialRef` (metadata in `keyvault://...` form) but never a password or secret; password fields do not exist in the schema.

*Alternatives:* building SQL strings in the backend (re-implements rules, invites injection); a generic single CRUD endpoint (loses typed validation and clear routes); catching every SQL error as 400 (hides bugs as user errors).

### Frontend pages are SSR with server-side form handling

Routes under `web/frontend/src/pages`:

- `/login` — public login page; already signed-in visitors go to `/`.
- `/` — existing health page, now inside the protected layout.
- `/clients`, `/clients/new`, `/clients/[clientId]`, `/clients/[clientId]/edit`, plus the same pattern for `/servers`, `/client-databases`, `/connections`; `/environments` and `/environments/[code]/edit` (no create, no delete).
- Delete is a POST form with an explicit confirmation step: the delete action opens a confirmation page (or shows a confirm step on the detail page) and only a confirmed POST calls the backend DELETE; cancellation returns to the record.

A shared layout shows the signed-in username, sign-out form and links to the five lists; Tailwind classes match the existing home page. Create/edit forms use `<select>` for allowed values (client, database role, environment, authentication method) populated from stored records and fixed lists, so users cannot type invalid values for those fields; free-text fields still go through procedure validation and display its message. Each list shows the key columns; detail pages show all fields and links to edit/delete (environments: edit only).

Pure helpers live under `src/lib/` and are unit-tested with `node --test`: safe `next` path validation, cookie header extraction/forwarding, form value normalization (trimming, empty-as-null for nullable fields), API error extraction, and an injectable backend client used by the SSR pages. Astro pages stay thin and are covered by `astro check` and the PowerShell end-to-end script.

*Alternatives:* a client-side SPA (adds a framework and build chain to a stack that is deliberately SSR-only); one generic dynamic page for all resources (harder to read and validate; each record has different fields and selectors); rendering validation errors as toast/redirect flashes (re-rendering the form with the entered values and error is simpler and survives reloads).

### User management CLI

A TypeScript script `web/backend/scripts/manage-user.ts`, run via `npm run user -- <command>` (for example `docker-compose exec backend npm run user -- create alice`). Commands: `create <username>`, `passwd <username>`, `enable <username>`, `disable <username>`. It reuses `config.ts` and `database.ts`, hashes passwords with the same password module, and calls `app` procedures (`AddUser`, `SetUserPassword`, `SetUserActive`). The password is read from stdin without echo when stdin is a TTY (confirmation prompt on `create`/`passwd`), or as the first line when piped, so the end-to-end script can create a test user non-interactively. Disabling deletes the user's sessions in the same procedure; changing a password also deletes existing sessions. Errors print the procedure message and exit non-zero; neither passwords nor hashes are printed.

*Alternatives:* a gated sign-up page (explicit scope exclusion); raw SQL in docs (not repeatable, easy to get wrong); a separate .NET tool (another runtime in the stack).

### Test strategy

- **tSQLt** (`tests/maryam-db`): tables and constraints for `app` objects, user procedures (duplicate username regardless of case, password change clears sessions, disabling clears sessions), update/delete procedures (each rule, each not-found block, each delete restriction naming the blocker, server rename updating connections, environment update rejecting unknown code/duplicate sort order, add database returning its id).
- **Backend** (`npm test`, `tsx --test` with Fastify `inject`): password hashing (round-trip, different salts for the same password, wrong password, minimum length, encoded string contains no plaintext), session token/hash helpers, auth routes (login success sets HttpOnly/SameSite=Lax cookie, generic 401 on wrong user/password/inactive, `/api/auth/me`, logout invalidates, protected route 401 without session, `/health` public), CRUD routes with an injected in-memory store or repository interface covering success, 400 mapping with message, 404 mapping, 401 with no session, 405 on environment create/delete, and no password/hash in any response or log. The app builder follows the current `buildApp({ checkDatabase })` style, adding injected auth/store dependencies so route tests need no live database; a small integration path against the real database is covered by tSQLt and the end-to-end script.
- **Frontend** (`npm test`, `node --test`): the `src/lib` helpers listed above.
- **End-to-end** (`tests/Test-WebApplication.ps1`): existing tests sign in first (script creates a test user through the CLI and signs in, keeping the cookie in its HTTP helper). New cases: anonymous home page redirects to login (302/303 with `Location`), login page has a styled form, wrong password shows generic error, sign-in returns to requested page with `HttpOnly` cookie, home page shows status while signed in, navigation lists the five resources, create/list/view/edit/delete for a record of each kind through the pages, validation error displayed for duplicate client code, delete of a referenced client refused with message, environment page has no create/delete and edits sort order, sign-out makes pages redirect to login again, and health stays public and reports the stack ready. The script's Compose helpers (throwaway project, ports, project copy) stay; user creation uses `docker-compose exec -T` on the backend service so no host Node is needed.

## Risks / Trade-offs

- [Node 24 build may not expose stable `crypto.argon2`] → Verify in the image before coding; keep hashing behind a small module and fall back to the `argon2` package and a pinned Node image if absent.
- [No login rate limiting or lockout] → Explicitly deferred in the proposal; the generic error does not reveal whether the username exists, and the service is loopback-only in development. Recorded as a follow-up before any real deployment.
- [Session cookie is not `Secure` and there is no explicit CSRF token] → Development stack is HTTP on loopback; `SameSite=Lax`, `HttpOnly`, and JSON-only backend mutations limit exposure. Production TLS and a hardened cookie are out of scope.
- [`SESSION_TTL_HOURS` expiry leaves stale rows] → Opportunistic cleanup on login/lookup; table stays small, and the expiry check never relies on cleanup.
- [Backend has no `Secure` cookie or CORS and the `sa` login] → Existing development constraints carried by the proposal; no new secret is introduced.
- [Frontend middleware calling `/api/auth/me` on every request adds a backend round trip] → Local network and small queries by hashed primary key; acceptable for the team-scale application, and avoids caching stale session state in the frontend.
- [Handling SQL error numbers in the backend couples it to procedure numbering] → Document the `51xxx`/`519xx` blocks in `docs/clients-and-environments.md` and test the mapping in backend tests and tSQLt.
- [End-to-end script now needs a user before exercising pages] → The script creates a throwaway user with the CLI and cleans up on stack reset; if the user already exists, creation is treated as idempotent setup.
- [Unique sort order edits can collide when swapping values] → The procedure reports the conflict and the user edits one environment at a time; no bulk reorder UI is planned.

## Migration Plan

1. Deploy the updated `core/maryam-db` project (automatic through the Compose `deploy` service); existing tables and data are untouched and the new `app` schema, tables and procedures are additive.
2. Recreate/update backend and frontend package lockfiles for `@fastify/cookie` and any fallback hashing package, as documented in `docs/web-application.md`, so the container entrypoints reinstall packages.
3. Start the stack, then create the first account with the CLI: `docker-compose exec backend npm run user -- create <username>`.
4. Add `SESSION_TTL_HOURS` to `.env.example` (optional, default 8) and update `docs/web-application.md`, `docs/clients-and-environments.md` and the README with sign-in, the CLI, the new pages and the updated test entry points.
5. Rollback: revert the change and redeploy the previous database project; the `app` objects can be dropped without affecting `cfg`/`meta` data. Stop the stack if it must be returned to the pre-change state.
