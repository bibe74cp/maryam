# The web application

The Maryam web application is a **Node.js backend** and an **Astro frontend styled with Tailwind CSS**. Each runs in its own Docker container, and both start together with the database from the same `docker-compose.yml`. Today it has a login page, a protected home page that shows whether the backend and the database are up, and the backend API for the configuration records (clients, servers, client databases, connections, environments); the pages for those records are added on top of it.

This is for local development: both containers run development servers with the source mounted from the repository. Production images and TLS are not part of it yet; signing in works against the accounts stored in the Maryam database (see [Accounts, sign-in and the auth API](#accounts-sign-in-and-the-auth-api)).

## The stack

| Part | Where | What it is |
| --- | --- | --- |
| Backend | `web/backend/` | Node.js (LTS) with TypeScript and [Fastify](https://fastify.dev), talking to SQL Server through the `mssql` package. Exposes `GET /health`, the auth API (`/api/auth/*`) and the configuration API (`/api/clients`, `/api/servers`, `/api/client-databases`, `/api/connections`, `/api/environments`). |
| Frontend | `web/frontend/` | [Astro](https://astro.build) rendering pages on the server, styled with [Tailwind CSS](https://tailwindcss.com) v4. It serves the login page and the pages of the application, which require a session; the home page shows whether the backend and the database are up. |
| Database | `core/maryam-db/` | The Maryam database, described in [running-locally.md](running-locally.md). |

The two web projects are independent npm projects, each with its own `package.json`, `package-lock.json` and `Dockerfile`. You do not need Node.js on your machine: everything runs in the containers.

## Requirements and settings

The requirements and the `.env` file are the same as for the database: see [running-locally.md](running-locally.md). The web application adds two optional settings:

| Setting | Required | Meaning |
| --- | --- | --- |
| `BACKEND_PORT` | no | Port of the backend on this machine, default `3000`. |
| `FRONTEND_PORT` | no | Port of the frontend on this machine, default `4321`. |
| `SESSION_TTL_HOURS` | no | How many hours a session lasts after sign-in, default `8`. Must be a positive number: the backend refuses to start when it is not. |

Both ports are published on `127.0.0.1` only, so they are not reachable from the network. The backend uses the same `MSSQL_SA_PASSWORD` and `MSSQL_DATABASE` as the database, so the password lives in one place and is passed to the container at run time, never built into an image.

## Start everything

```powershell
docker-compose up -d
```

This starts SQL Server, deploys the Maryam database, then starts the backend, then the frontend, each only once what it needs is ready:

1. `sqlserver` is healthy and the `deploy` job has finished successfully, then
2. `backend` starts and is healthy when `/health` answers with success, then
3. `frontend` starts.

Because the backend waits for the deployment, **`up -d` now returns only after the database has been deployed**, and it exits with an error (and nothing downstream starts) if the deployment fails. Read `docker-compose logs deploy` in that case. To start only the database, name the services: `docker-compose up -d sqlserver deploy`.

The first start is slow: images are pulled and the packages of both projects are installed into volumes. Later starts skip the install and take about as long as the database deployment.

Then open the frontend at <http://127.0.0.1:4321>. The backend is at <http://127.0.0.1:3000/health>:

```powershell
curl http://127.0.0.1:3000/health
# {"status":"ok","database":"up"}
```

When the database does not answer, `/health` returns status `503` with `{"status":"degraded","database":"down"}`, and the home page shows the database as down instead of failing. The response never contains credentials or connection details; the reason is in the backend log (`docker-compose logs backend`).

## Accounts, sign-in and the auth API

Every backend route except `GET /health` and `POST /api/auth/login` requires a session. A request without a valid session cookie is answered with `401` and `{"error":"Authentication required."}`.

| Endpoint | What it does |
| --- | --- |
| `POST /api/auth/login` | Signs in with a JSON body `{"username":"...","password":"..."}`. On success it answers `200` with `{"userId":1,"username":"..."}` and sets the session cookie. An unknown username, a wrong password and a disabled account all get the same `401` with `{"error":"Invalid username or password."}`. |
| `POST /api/auth/logout` | Signs out: deletes the session and clears the cookie, answering `200` with `{"ok":true}`. Works with or without a request body; calling it without a session still succeeds. |
| `GET /api/auth/me` | Returns the signed-in user as `{"userId":1,"username":"..."}`, or `401` without a valid session. |

The session is carried in the cookie `maryam_session`, set with `HttpOnly`, `SameSite=Lax` and `Path=/` (not `Secure`, because local development is plain HTTP). The cookie value is a random 32-byte token; the database stores only its SHA-256 hash. The cookie expires `SESSION_TTL_HOURS` hours after sign-in, and that lifetime is fixed at sign-in: changing the setting affects the next sign-in, not sessions already created. Signing out deletes the session row, and so does disabling a user or changing their password. Sessions that have expired or belong to a disabled user are refused, and rows of expired sessions are removed opportunistically when someone signs in or a session is looked up.

Unexpected failures answer `500` with `{"error":"Internal server error."}` and are logged on the server without passwords, session tokens or request values.

With the stack running and the account created below, the API can be tried from PowerShell against the backend on port 3000:

```powershell
curl.exe -i -c cookies.txt -H "Content-Type: application/json" -d '{"username":"alice","password":"a long enough password"}' http://127.0.0.1:3000/api/auth/login
curl.exe -b cookies.txt http://127.0.0.1:3000/api/auth/me
curl.exe -i -b cookies.txt -X POST http://127.0.0.1:3000/api/auth/logout
```

The first call answers `200` with the user and a `Set-Cookie` header for `maryam_session`, the second returns the same user, and the third answers `{"ok":true}` and clears the cookie, after which `/api/auth/me` returns `401` again. `cookies.txt` is just a scratch file for the cookie jar.

### Managing accounts from the command line

Accounts are managed with the backend's `user` script, which talks to the same database and uses the same password rules as the API (minimum 12 characters, hashed with Argon2id before it is stored). Run it in the backend container:

```powershell
docker-compose exec backend npm run user -- create alice
```

| Command | What it does |
| --- | --- |
| `create <username>` | Adds an active account. |
| `passwd <username>` | Sets a new password and ends all the user's sessions. |
| `enable <username>` | Allows the user to sign in again. |
| `disable <username>` | Stops sign-in and ends all the user's sessions. |

`create` and `passwd` ask for the password twice on the terminal and do not echo it. When the input is piped, the first line is taken as the password, so the command also works in scripts (note `-T` on `docker-compose exec`):

```powershell
"a long enough password" | docker-compose exec -T backend npm run user -- create alice
```

Errors — a duplicate username, an unknown user, a password shorter than 12 characters — print the message and exit with a non-zero code. Passwords and hashes are never printed.

## The pages: login, access protection and navigation

Open <http://127.0.0.1:4321>. Every page of the frontend needs a session, so a visitor who is not signed in is redirected (`302`) to the login page, remembering the requested page and query string:

| Request without a session | Answer |
| --- | --- |
| `/` or `/clients` | `302` to `/login` |
| `/clients?page=2` | `302` to `/login?next=%2Fclients%3Fpage%3D2` |

A signed-in visitor who opens `/login` is sent to `/` instead. The backend health endpoint `GET /health` stays public, because the container readiness check calls it without a session.

The **login page** (`/login`) shows a username and password form and posts it to the same path on the frontend. The frontend calls the backend `POST /api/auth/login` itself, using `BACKEND_URL` (set to `http://backend:3000` by Compose, default `http://localhost:3000`), so the browser never calls the backend. On success the frontend relays the backend's `Set-Cookie` header for `maryam_session` unchanged (`HttpOnly`, `SameSite=Lax`, `Path=/`, expiring after `SESSION_TTL_HOURS` hours) and answers `303` to the requested page or `/`. On bad credentials the page is shown again with the generic message `Invalid username or password.` and the username that was typed, so the visitor does not have to retype it. The `next` destination is accepted only as a local path starting with a single `/` (no `//`, no scheme, no backslash): anything else sends the visitor to `/`, so a link to the login page cannot be used to redirect elsewhere.

Access protection lives in `web/frontend/src/middleware.ts`. For every request except `/login`, `/logout`, Astro assets under `/_astro` and static files (any path whose last segment has a dot, such as `/favicon.ico`), it calls the backend `GET /api/auth/me` forwarding the incoming cookie and lets the page render only when the backend answers with a user. Only the `maryam_session` cookie is forwarded, never the other cookies of the browser, and the signed-in user is handed to the pages as `Astro.locals.user`. When the backend rejects the session, the visitor is sent to the login page. When the backend cannot be reached or answers with a server error, every page stays closed too — the visitor is sent to the login page — except the home page (`/`): a request that carries the `maryam_session` cookie is let through as an anonymous visitor so the home page can still show which part (backend or database) is down, and the other pages are still unreachable until the backend answers again.

Once signed in, the shared protected layout (`web/frontend/src/layouts/AppLayout.astro`) wraps every page and shows the Maryam logo, the signed-in username, a **Sign out** button and a navigation bar with links to the home page (`/`) and to the five configuration lists: Clients (`/clients`), Client databases (`/client-databases`), Connections (`/connections`), Environments (`/environments`) and Servers (`/servers`). The current section is highlighted.

**Sign out** posts the layout's form to `/logout` on the frontend. The frontend calls the backend `POST /api/auth/logout`, relays the backend's cookie clearing (`Max-Age=0`) — or clears `maryam_session` itself when the backend cannot be reached — and answers `303` to `/login`. The session is invalidated on the backend too, so a later request with the old cookie is refused and pages redirect to the login page again. Opening `/logout` in the browser address bar (a `GET`) simply redirects to `/login`.

## Branding and theming

The application has one visual identity and two themes, both from the rose brand kit in `assets/maryam-deepseek/`.

**Logo.** The mark is an "M" drawn as two curves with a rose dot at its top-right corner, shipped in a light and a dark variant:

| File | Where it is used |
| --- | --- |
| `web/frontend/src/assets/logo-mark.svg`, `logo-mark-dark.svg` | The mark alone, above the heading of the login page |
| `web/frontend/src/assets/logo-horizontal.svg`, `logo-horizontal-dark.svg` | The mark plus the "Maryam" wordmark in the header of the signed-in layout (`AppLayout.astro`) |
| `web/frontend/public/favicon.svg` | The favicon, linked from `Layout.astro`; it adapts to the browser's light or dark preference on its own |
| `web/frontend/public/site.webmanifest` | The web app manifest, listing the SVG icon only |

Both variants are rendered and the one matching the current theme is shown by CSS (`theme-logo-light` / `theme-logo-dark` in `web/frontend/src/styles/global.css`), so the right logo appears before any script runs. The interface is a server-rendered Astro layout (`web/frontend/src/layouts/Layout.astro`), so nothing in the browser has to decide the theme.

**Themes and tokens.** `web/frontend/src/styles/global.css` imports the kit's tokens: light values under `:root, [data-theme="light"]` and dark values under `[data-theme="dark"]`, with a `prefers-color-scheme: dark` block covering the case where no `data-theme` attribute is present. The tokens are background (`--bg`), surfaces (`--surface`, `--surface-2`), border (`--border`), text (`--text`), muted text (`--text-muted`) and the rose accent (`--accent`), and `@theme inline` exposes them to Tailwind as `canvas`, `surface`, `surface-2`, `body`, `muted`, `edge`, `brand` and `danger`, so pages use `bg-surface`, `text-muted`, `border-edge` and the like instead of hard-coded colours. The status badges of the home page keep their own green and rose colours.

**Choosing a theme.** `Layout.astro` reads the request's `cookie` header through `themePreference()` in `web/frontend/src/lib/theme.ts` and sets `data-theme` on `<html>` only when the `theme` cookie holds `light` or `dark`; with no cookie (or any other value) the attribute is omitted and the system preference applies. The **theme toggle** button in the top-right corner of every page — signed-in or not — has an accessible label naming the theme it switches to. Its inline script flips `document.documentElement.dataset.theme` and writes the cookie:

```text
theme=<light|dark>; Path=/; Max-Age=31536000; SameSite=Lax
```

The theme cookie is read by the frontend only: the middleware still forwards just `maryam_session` to the backend. Because the choice is a cookie, the next server-rendered page arrives already in the chosen theme, with no flash of the wrong one; deleting the cookie returns the application to the system preference.

## The configuration pages

Every list, detail, create, edit and delete-confirmation page sits under the protected layout, so it needs a session and shows the navigation, the signed-in username and the sign-out button. Pages handle submissions themselves in the frontend (there is no browser-side script): a form posts to its own address, the page calls the backend API forwarding only the session cookie, and on success answers `303` to the saved record (or to the list after a deletion). When the backend refuses a submission, the page is rendered again with the backend's message in a `role="alert"` box and the entered values still in the fields. When a session is rejected the visitor is sent to the login page; a not-found backend answer is shown as a "not found" page (`404`) with a link back to the list.

| Record | List | Create | Detail | Edit | Delete confirmation |
| --- | --- | --- | --- | --- | --- |
| Client | `/clients` | `/clients/new` | `/clients/:clientId` | `/clients/:clientId/edit` | `/clients/:clientId/delete` |
| Server | `/servers` | `/servers/new` | `/servers/:clientId` | `/servers/:clientId/edit` | `/servers/:clientId/delete` |
| Client database | `/client-databases` | `/client-databases/new` | `/client-databases/:databaseId` | `/client-databases/:databaseId/edit` | `/client-databases/:databaseId/delete` |
| Connection | `/connections` | `/connections/new` | `/connections/:connectionId` | `/connections/:connectionId/edit` | `/connections/:connectionId/delete` |
| Environment | `/environments` | — | `/environments/:code` | `/environments/:code/edit` | — |

A server is identified by the client it belongs to, so its detail, edit and delete addresses carry the `clientId`; a connection or client database carries its own identifier; an environment carries its fixed code (`DEV`, `QA` or `PROD`). Every list shows the stored records with their identifying fields and a link to each detail page; the lists that allow creation offer a **New** link. Records of a kind that has none yet show a short "no records yet" message and still offer the create link.

The fields each form edits are the stored attributes from the API section below:

- **Client:** `clientCode` and `displayName`. Both are required text fields; the client code hint names the allowed characters.
- **Server:** on create, `clientCode` is chosen from a selector of the stored clients and `serverName` is typed. On edit the client is shown but fixed and only `serverName` changes; the backend carries a rename to the client's connections.
- **Client database:** on create, `clientCode` is chosen from the stored clients; on edit the client is fixed. `databaseName` is text, `databaseRole` is a selector offering only `WAREHOUSE` and `COMMON_LANDING`, and `environmentCode` is a selector of the stored environments in sort order with a **None (common Landing database)** choice; the procedure states the rules linking role and environment.
- **Connection:** on create, `clientCode` is chosen from the stored clients; on edit the client is fixed. `connectionName` and `serverName` are required text fields, the server field offers the names of recorded servers as suggestions, `databaseName` is optional text, `authenticationMethod` is a selector offering only `Secret`, `ManagedIdentity` and `Integrated`, and `credentialRef` is optional text for a credential reference such as `keyvault://vault/secret`. No page field ever holds a password or secret value: only a reference is stored and shown, and a rejected submission is rendered again with the credential reference field cleared, because the submitted value may have been a secret.
- **Environment:** only `environmentName` (text) and `sortOrder` (whole number from `0` to `255`) can be edited; the code is shown but fixed. There is no create page and no delete page, and the list offers only the edit link.

Deleting needs a confirmation step: the delete link opens a page naming the record and explaining the rules, with a **Delete** button that posts back to the same address and a **Cancel** link back to the detail page. Nothing is deleted until the button is used. The deletion rules are the backend's:

| Record | Can be deleted when | Refused when |
| --- | --- | --- |
| Client | The client has no server, databases, connections or sources. | It still has any of them; the message names what references the client. |
| Server | The client has no databases or connections. | The message names the server, the client and the databases and connections still recorded for it. |
| Client database | Always — nothing references a client database record. | Never. |
| Connection | No source uses the connection. | A source still references it; the message names the source. |
| Environment | Never — environments are fixed. | There is no delete action. |

A refused deletion changes nothing and the page shows the backend's message above the record so it is clear which record was kept. The list of environments is always shown in ascending sort order (`DEV`, `QA`, `PROD` by default), and a sort order already used by another environment is refused with a message naming the sort order and its owner.

## The configuration API

Clients, servers, client databases, connections and environments are read and written through the JSON API below. Every route requires a session cookie (like all routes except `GET /health` and `POST /api/auth/login`); a request without a valid session gets `401` with `{"error":"Authentication required."}`.

| Endpoint | What it does |
| --- | --- |
| `GET /api/clients` | Lists every client, ordered by client code. |
| `POST /api/clients` | Adds a client. Body: `clientCode`, `displayName`. Answers `201` with the client. |
| `GET /api/clients/:clientId` | Returns one client (`clientId`, `clientCode`, `displayName`). |
| `PUT /api/clients/:clientId` | Changes a client's code and display name. Body: `clientCode`, `displayName`. |
| `DELETE /api/clients/:clientId` | Removes a client that has no server, databases or connections; answers `200` with `{"ok":true}`. |
| `GET /api/servers` | Lists every server, ordered by server name (`clientId`, `clientCode`, `serverName`). |
| `POST /api/servers` | Records the server of a client. Body: `clientCode`, `serverName`. Answers `201` with the server. |
| `GET /api/servers/:clientId` | Returns the server of that client; a server is identified by its client. |
| `PUT /api/servers/:clientId` | Renames the server. Body: `serverName`. The rename is carried to the client's connections. |
| `DELETE /api/servers/:clientId` | Removes a server that has no databases or connections; answers `200` with `{"ok":true}`. |
| `GET /api/client-databases` | Lists every client database, ordered by client code then database name (`databaseId`, `clientId`, `clientCode`, `databaseName`, `databaseRole`, `environmentCode`). |
| `POST /api/client-databases` | Records a database of a client. Body: `clientCode`, `databaseName`, `databaseRole` (`WAREHOUSE` or `COMMON_LANDING`), `environmentCode` (`DEV`, `QA` or `PROD` for a warehouse, omitted or `null` for a common Landing database). Answers `201` with the database. |
| `GET /api/client-databases/:databaseId` | Returns one client database. |
| `PUT /api/client-databases/:databaseId` | Changes a database's name, role and environment. Body: `databaseName`, `databaseRole`, `environmentCode`. |
| `DELETE /api/client-databases/:databaseId` | Removes a client database; answers `200` with `{"ok":true}`. |
| `GET /api/connections` | Lists every connection, ordered by client code then connection name (`connectionId`, `clientId`, `clientCode`, `connectionName`, `serverName`, `databaseName`, `authenticationMethod`, `credentialRef`). |
| `POST /api/connections` | Records a connection. Body: `clientCode`, `connectionName`, `serverName`, `databaseName` (optional), `authenticationMethod` (`Secret`, `ManagedIdentity` or `Integrated`), `credentialRef` (required for `Secret`, a reference such as `keyvault://vault/secret`, never a password). Answers `201` with the connection. |
| `GET /api/connections/:connectionId` | Returns one connection. |
| `PUT /api/connections/:connectionId` | Changes a connection. Body: `connectionName`, `serverName`, `databaseName`, `authenticationMethod`, `credentialRef`. |
| `DELETE /api/connections/:connectionId` | Removes a connection that no source uses; answers `200` with `{"ok":true}`. |
| `GET /api/environments` | Lists the environments in sort order: `environmentCode`, `environmentName`, `sortOrder`. |
| `GET /api/environments/:code` | Returns one environment by code (`DEV`, `QA` or `PROD`). |
| `PUT /api/environments/:code` | Changes an environment's display name and sort order. Body: `environmentName`, `sortOrder`. |
| `POST` / `DELETE` `/api/environments` or `/api/environments/:code` | Not allowed: environments are fixed. Answers `405` with `{"error":"Environments are fixed: they cannot be created or deleted."}`. |

Request bodies are JSON objects with the field names given above. A missing or non-text text field is passed to the procedure as `NULL`, so the rule and its message stay in SQL; `sortOrder` may be a number or a string of digits. Responses use the same field names as the records above: `GET` list routes answer an array, `POST` answers `201` with the stored record, `PUT` answers `200` with the stored record, and `DELETE` answers `{"ok":true}`. A connection response includes the credential reference, but **no route accepts, stores, returns or logs a secret value**: a `credentialRef` that looks like a password is rejected with `51022` and never echoed.

### Error contract

Every error answer is a JSON object with an `error` message (and, for procedure errors, a `code` equal to the SQL Server error number):

| Status | When | Body |
| --- | --- | --- |
| `400` | A `cfg` procedure raised a validation or delete-refusal error (`51000`–`51899`). | `{"error":"<procedure message>","code":"51001"}`. The message names the offending value and comes straight from the procedure. |
| `400` | The request body is not valid JSON. | `{"error":"Invalid request."}` |
| `401` | No valid session cookie. | `{"error":"Authentication required."}` |
| `404` | A `cfg` procedure raised a not-found error (`51900`–`51999`), or the identifier in the path is not a positive whole number, or the record vanished before it could be re-read. | `{"error":"Client '999' does not exist.","code":"51901"}` (likewise `51902` for a server, `51903` for a database, `51904` for a connection and `51905` for an environment). |
| `405` | Creating or deleting an environment. | `{"error":"Environments are fixed: they cannot be created or deleted."}` (no `code`). |
| `500` | Anything else. | `{"error":"Internal server error."}`. The real error is logged on the server; the response never carries database details or request values. |

The error numbers and their meanings are listed in [clients-and-environments.md](clients-and-environments.md#error-numbers). With the stack running and a session created as shown above, the API can be tried from PowerShell:

```powershell
curl.exe -i -c cookies.txt -H "Content-Type: application/json" -d '{"username":"alice","password":"a long enough password"}' http://127.0.0.1:3000/api/auth/login
curl.exe -s -b cookies.txt -H "Content-Type: application/json" -d '{"clientCode":"acme","displayName":"Acme Ltd"}' http://127.0.0.1:3000/api/clients
# {"clientId":1,"clientCode":"acme","displayName":"Acme Ltd"}
curl.exe -s -b cookies.txt -H "Content-Type: application/json" -d '{"clientCode":"acme","displayName":"Acme Ltd"}' http://127.0.0.1:3000/api/clients
# {"error":"Client code 'acme' is already in use.","code":"51001"}
curl.exe -s -b cookies.txt http://127.0.0.1:3000/api/environments
# [{"environmentCode":"DEV","environmentName":"Development","sortOrder":1}, ...]
curl.exe -s -b cookies.txt -X DELETE http://127.0.0.1:3000/api/environments/DEV
# {"error":"Environments are fixed: they cannot be created or deleted."}
```

## Users and sessions in the database

Who can sign in, and who is signed in, is kept in the `app` schema of the Maryam database (`core/maryam-db/app/`). Accounts are created with the [user command line](#managing-accounts-from-the-command-line). Passwords and session tokens are stored **only as hashes**: the plain-text password and the raw session token are never written to the database.

| Table | What it holds |
| --- | --- |
| `app.AppUser` | One row per person who can sign in: `UserId`, a unique `Username` (compared without regard to letter case), `PasswordHash`, `IsActive` and `CreatedAt`. |
| `app.AppUserSession` | One row per signed-in session: `TokenHash` (the SHA-256 hash of the session token, primary key), `UserId`, `CreatedAt` and `ExpiresAt`. A session belongs to one user, and a user can have several. |

The procedures are in `core/maryam-db/app/Procedures/`:

| Procedure | What it does |
| --- | --- |
| `app.AddUser` | Adds an active user and returns the new `UserId`. |
| `app.SetUserPassword` | Replaces the password hash of a user and removes all their sessions, so a password change signs that user out everywhere. |
| `app.SetUserActive` | Enables or disables a user; disabling removes all their sessions. |
| `app.GetUserForSignIn` | Returns the `UserId`, `Username`, `PasswordHash` and `IsActive` of an active user by username, and no row for an unknown or disabled user. |
| `app.CreateSession` | Records a session for an active user with its token hash and expiry. |
| `app.GetSession` | Returns the user and times of a session by token hash, only when the session has not expired and the user is still active. |
| `app.DeleteSession` | Removes one session by token hash (signing out); does nothing when the session is already gone. |
| `app.DeleteExpiredSessions` | Removes every session whose `ExpiresAt` has passed. |

Errors raised by the `app` procedures use the `52xxx` number block:

| Number | Meaning |
| --- | --- |
| `52001` | The username is already in use (any letter case). |
| `52002` | The username is blank. |
| `52003` | The password hash is blank. |
| `52004` | The user does not exist. |
| `52005` | A session was requested for a user that does not exist or is not active. |
| `52006` | A session with the same token hash is already recorded. |
| `52007` | The active flag is NULL instead of `1` (active) or `0` (inactive). |

The messages name the offending username or user identifier, but never the password hash. The tSQLt tests for the tables and procedures are in `tests/maryam-db/070_AppUser.test.sql` and `tests/maryam-db/080_AppUserProcedures.test.sql` and run with `docker-compose run --rm tests`.

## Working on the code

Edit the files under `web/backend/src` or `web/frontend/src`: the running containers pick the change up without a rebuild. The frontend reloads the page, and the backend restarts itself.

Docker Desktop on Windows does not always pass file-change events from the host into the container, so both containers **poll** for changes (the Astro dev server through `WATCH_POLLING`, the backend through `nodemon --legacy-watch`). This costs a little CPU.

Run the backend tests and the type checks in a container (the packages are in a volume, so nothing is installed on your machine):

```powershell
docker-compose run --rm --no-deps backend npm test           # backend tests
docker-compose run --rm --no-deps backend npm run typecheck  # backend type check
docker-compose run --rm --no-deps frontend npm test          # frontend tests
docker-compose run --rm --no-deps frontend npm run check     # frontend type check
```

### Packages

The packages live in the named volumes `maryam-backend-node-modules` and `maryam-frontend-node-modules`. When a container starts it compares `package-lock.json` with the one it last installed and runs `npm ci` only when they differ, so a second start is fast and a changed lockfile is installed once.

Change dependencies by editing `package.json` and regenerating the lockfile in a throwaway container. The lockfile cannot be rewritten from inside the running containers, because on Windows the files of a mounted directory are read-only to the container user:

```powershell
docker run --rm -v "${PWD}/web/backend:/out" node:24-slim sh -c "mkdir /w && cp /out/package.json /out/package-lock.json /w && cd /w && npm install <package> && cp package.json package-lock.json /out/"
```

Then `docker-compose up -d` installs the new packages on the next start. (Installing straight into the mounted directory also works, but takes minutes instead of seconds on Windows.)

## Stopping and cleaning up

| Command | Effect |
| --- | --- |
| `docker-compose stop` / `docker-compose down` | Containers stop or are removed. The database data and the installed packages are kept. |
| `docker-compose down -v` | **Deletes** the database data, the NuGet cache and the installed packages. The next `up -d` starts from scratch. |

## Choices that are for development only

- The backend connects as the **`sa` login**. A least-privilege login for the application is planned for when it has real data access.
- The backend **trusts the database's self-signed certificate** (`trustServerCertificate`). Do not carry this into a production configuration.
- Both containers run **development servers** (`nodemon` and `astro dev`), not production builds.
- The session cookie is **not `Secure`**, because the development stack is plain HTTP on loopback; it must be marked `Secure` before any deployment over a network.
- The frontend calls the backend **from the server side**, by its name on the Compose network (`http://backend:3000`), so it works whatever host port you publish. Calls made from the browser would need CORS or a proxy route, which is left for the first feature that needs them.

## Checking the setup itself

```powershell
./tests/Test-WebApplication.ps1
```

This runs the behaviour described here (first start, start order, health up and down, the page in both states, the anonymous redirect, the login page and its generic error, sign-in and sign-out with the session cookie, the navigation, the create/list/view/edit/delete pages of every record, the duplicate-code error, the refusal to delete a referenced record, the edit-only environment page, loopback-only ports, other ports, data and packages kept across `down` and `up`, a failed deployment, source edits without a rebuild, no password in the files or images) on a throwaway stack with its own project name, ports and password, so it does not disturb a running development stack. The checks sign in with a throwaway user the script creates through the `user` CLI; the configuration records they create and delete are their own. It takes a long time, because the first start installs the packages. It reads the licence answer from `ACCEPT_EULA` in your environment or `.env` and stops if it is not `Y`. Use `-Only` to run some checks, for example `-Only 'ports', 'down and up'`.

## Troubleshooting

- **`port is already allocated`**: another program uses 3000 or 4321. Set `BACKEND_PORT` or `FRONTEND_PORT` in `.env`.
- **`up -d` fails with `dependency failed to start`**: a service the next one needs did not become healthy in time. On a slow or busy machine SQL Server and the first package install can take several minutes: run `docker-compose up -d` again, and check `docker-compose ps -a` and `docker-compose logs <service>`.
- **The frontend does not start after a stop** (`Another astro dev server is already running`): Astro records its dev server in `web/frontend/.astro/dev.json`. The container removes it on start, so this means an older container definition is in use: `docker-compose up -d --build`.
- **Edits are not picked up**: check `docker-compose logs backend` for `nodemon` restarts; the polling watchers need a few seconds.
- **Start from scratch**: `docker-compose down -v` then `docker-compose up -d`.
