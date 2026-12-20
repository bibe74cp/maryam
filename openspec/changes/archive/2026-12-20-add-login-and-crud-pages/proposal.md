# Proposal

## Why

The web application currently shows only the health of the stack, and every client, server, database, connection and environment is read or changed with SQL. If the first real screens opened straight onto that configuration, there would be no way to know who changed what and no protection for an application meant to be used by a team. Adding sign-in and the configuration screens together gives the first usable version of Maryam: people sign in, then maintain the records through validated screens instead of ad-hoc SQL.

## What Changes

- Add **sign-in**: a user table in the Maryam database that stores passwords only as salted hashes, server-side sessions, login and logout in the backend, a login page in the frontend, and a redirect to the login page (or an unauthorized answer from the API) for anyone who is not signed in. The backend health endpoint stays public.
- Add a **small command-line script** in the backend container to create a user, set a password and enable or disable an account. There is no sign-up: accounts are created deliberately.
- Add **CRUD pages for Client, ClientDatabase, Connection, Server and Environment**: list, view, create, edit and delete, showing the same validation errors the database raises (naming the offending value), and refusing a delete while another record still references the record, explaining what references it.
- The Environment page is deliberately **edit-only**: `environment-topology` fixes the three environments DEV, QA and PROD, so the page lists them and lets a user edit their display name and sort order, with no create or delete. Allowing more or fewer environments would contradict that spec and is left to a separate change if ever wanted.
- Extend the Maryam database with the user and session tables, the update and delete procedures for the configuration records and the update of the three environments; record the new IDs returned by the add procedures so a page can open the record it has just created.
- Update the documentation, the README and the end-to-end verification: since every page except the login page now requires a signed-in user, the existing checks sign in first and new checks cover sign-in and the CRUD pages.

Out of scope for this change (deferred):

- Roles or permissions: every signed-in user can view and change everything.
- User-management pages, self-registration, password reset and multi-factor authentication.
- Account lockout or rate limiting of login attempts (recorded as a risk in the design).
- Cascade deletes or soft deletes: a record that is referenced cannot be deleted until its dependants are removed.
- Production concerns: TLS termination, a dedicated least-privilege SQL login (the backend still connects with the development `sa` login), and production images.
- Auditing changes to the configuration tables (the temporal audit exists only for the metadata tables).

## Capabilities

### New Capabilities

- `web-authentication`: user accounts held in the Maryam database with hashed passwords, the command-line management of accounts, login and logout, server-side sessions with expiry, and how unauthenticated requests are refused.
- `web-configuration-management`: the authenticated pages and the backend API for listing, viewing, creating, changing and deleting Client, ClientDatabase, Connection, Environment and Server records, with validation feedback and deletion rules.

### Modified Capabilities

- `client-registry`: adds changing and removing recorded clients, servers, connections and databases, and the rule that a record can be removed only when nothing references it.
- `environment-topology`: adds that the display name and sort order of the three fixed environments can be changed, while the set of environments remains DEV, QA and PROD.
- `web-application`: adds that the application requires a signed-in user, with the login page as the only public page of the frontend.

## Impact

- **Database:** `core/maryam-db/cfg` gains the `AppUser` and `AppUserSession` tables and the update and delete procedures for the configuration records and the update of environments; the existing add procedures return the new identifier where they did not. tSQLt tests cover the new tables and procedures.
- **Backend:** `web/backend/src/` gains password hashing and verification, sessions, the authentication endpoints, the CRUD API, a command-line script to manage users, and their tests. It still connects to the database with the development `sa` login. No new password or secret is added: session tokens are random and stored only as hashes.
- **Frontend:** `web/frontend/src/` gains the login page, a navigation layout, the CRUD pages for the five configuration records, and route protection that forwards the session cookie to the backend. The home page is reachable only after sign-in.
- **Dependencies:** Node.js's built-in Argon2id support is used for password hashing; the backend adds the official Fastify cookie plugin for reading and writing the session cookie; no other runtime package is expected.
- **Settings, docs and checks:** an optional session lifetime setting is documented in `.env.example`; `docs/web-application.md` (or a new linked document), the README and `tests/Test-WebApplication.ps1` are updated, and an end-to-end check covers login and the CRUD pages.
