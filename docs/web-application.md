# The web application

The Maryam web application is a **Node.js backend** and an **Astro frontend styled with Tailwind CSS**. Each runs in its own Docker container, and both start together with the database from the same `docker-compose.yml`. Today it has a login page, a protected home page that shows whether the backend and the database are up, and the backend API for the configuration records (clients, servers, client databases, connections, environments); the pages for those records are added on top of it.

This is for local development: both containers run development servers with the source mounted from the repository. Production images and TLS are not part of it yet; signing in works against the accounts stored in the Maryam database (see [Accounts, sign-in and the auth API](#accounts-sign-in-and-the-auth-api)).

## The stack

| Part | Where | What it is |
| --- | --- | --- |
| Backend | `web/backend/` | Node.js (LTS) with TypeScript and [Fastify](https://fastify.dev), talking to SQL Server through the `mssql` package. Exposes `GET /health`, the auth API (`/api/auth/*`) and the configuration API (`/api/clients`, `/api/servers`, `/api/client-databases`, `/api/connections`, `/api/environments`), including the connection tests, which reach client databases with `mssql` (SQL Server) and `pg` (PostgreSQL). |
| Frontend | `web/frontend/` | [Astro](https://astro.build) rendering pages on the server, styled with [Tailwind CSS](https://tailwindcss.com) v4. It serves the login page and the pages of the application, which require a session; the home page shows whether the backend and the database are up. |
| Database | `core/maryam-db/` | The Maryam database, described in [running-locally.md](running-locally.md). |

The two web projects are independent npm projects, each with its own `package.json`, `package-lock.json` and `Dockerfile`. Node.js is not needed on the host to run the Docker-based web application.

## Requirements and settings

The requirements and the `.env` file are the same as for the database: see [running-locally.md](running-locally.md). The web application adds a required encryption key and optional port/session settings:

| Setting | Required | Meaning |
| --- | --- | --- |
| `BACKEND_PORT` | no | Port of the backend on this machine, default `3000`. |
| `FRONTEND_PORT` | no | Port of the frontend on this machine, default `4321`. |
| `SESSION_TTL_HOURS` | no | How many hours a session lasts after sign-in, default `8`. Must be a positive number: the backend refuses to start when it is not. |
| `CONNECTION_CREDENTIAL_ENCRYPTION_KEY` | yes | Exactly 64 hexadecimal characters representing 32 random bytes. Generates and protects the application key used to encrypt saved `Secret` connection passwords. |

Both ports are published on `127.0.0.1` only, so they are not reachable from the network. The backend connects with the application login (`MARYAM_APP_USER` and `MARYAM_APP_PASSWORD`, see [running locally](running-locally.md#settings)) and the same `MSSQL_DATABASE` as the database, so each password lives in one place and is passed to the container at run time, never built into an image.

Copy `.env.example` to `.env`, then generate the required encryption key:

```powershell
node -e "process.stdout.write(require('node:crypto').randomBytes(32).toString('hex'))"
```

Set `CONNECTION_CREDENTIAL_ENCRYPTION_KEY` in the untracked `.env` file. Keep it stable and back it up separately from the database; losing it makes saved passwords unusable, and changing it requires re-encrypting the credentials before replacing the key. The key is passed only to the backend at runtime and is never included in an image.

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

Every list, detail, create, edit and delete-confirmation page sits under the protected layout, so it needs a session and shows the navigation, the signed-in username and the sign-out button. Pages handle submissions themselves in the frontend: a form posts to its own address, the page calls the backend API forwarding only the session cookie, and on success answers `303` to the saved record (or to the list after a deletion). When the backend refuses a submission, the page is rendered again with the backend's message in a `role="alert"` box and the entered values still in the fields. The table browser also uses a small browser-side script to reset local selections when the Source changes; it does not call the backend directly. When a session is rejected the visitor is sent to the login page; a not-found backend answer is shown as a "not found" page (`404`) with a link back to the list.

| Record | List | Create | Detail | Edit | Delete confirmation |
| --- | --- | --- | --- | --- | --- |
| Client | `/clients` | `/clients/new` | `/clients/:clientId` | `/clients/:clientId/edit` | `/clients/:clientId/delete` |
| Server | `/servers` | `/servers/new` | `/servers/:clientId` | `/servers/:clientId/edit` | `/servers/:clientId/delete` |
| Client database | `/client-databases` | `/client-databases/new` | `/client-databases/:databaseId` | `/client-databases/:databaseId/edit` | `/client-databases/:databaseId/delete` |
| Connection | `/connections` | `/connections/new` (a four-step wizard) | `/connections/:connectionId` (with "Test connection") | `/connections/:connectionId/edit` | `/connections/:connectionId/delete` |
| Environment | `/environments` | — | `/environments/:code` | `/environments/:code/edit` | — |

SQL Server and PostgreSQL connection details also link to `/connections/:connectionId/tables`. That page has separate Browse and Save / Sync submissions: it groups visible tables by schema, shows columns on expansion, and lets a user select a compatible Source or name a new one. Existing matches are checked for the selected Source; changing Sources resets the checks to that Source's matches. New tables default to `COMMON` and can use `ENVIRONMENT`; a registered table's scope is shown and retained. Each operation uses the saved encrypted password when available, or requests a password for a legacy connection; a supplied password is retained only after that operation succeeds.

A server is identified by the client it belongs to, so its detail, edit and delete addresses carry the `clientId`; a connection or client database carries its own identifier; an environment carries its fixed code (`DEV`, `QA` or `PROD`). Every list shows the stored records with their identifying fields and a link to each detail page; the lists that allow creation offer a **New** link. Records of a kind that has none yet show a short "no records yet" message and still offer the create link.

The fields each form edits are the stored attributes from the API section below:

- **Client:** `clientCode` and `displayName`. Both are required text fields; the client code hint names the allowed characters.
- **Server:** on create, `clientCode` is chosen from a selector of the stored clients and `serverName` is typed. On edit the client is shown but fixed and only `serverName` changes; the backend carries a rename to the client's connections.
- **Client database:** on create, `clientCode` is chosen from the stored clients; on edit the client is fixed. `databaseName` is text, `databaseRole` is a selector offering only `WAREHOUSE` and `COMMON_LANDING`, and `environmentCode` is a selector of the stored environments in sort order with a **None (common Landing database)** choice; the procedure states the rules linking role and environment.
- **Connection:** created through the [connection wizard](#the-connection-wizard) below. On edit the client is fixed and one form holds every other field: `connectionName`, `databaseEngine` (a selector of `SQL Server` and `PostgreSQL`), `serverName` (with the recorded servers as suggestions), `port` (empty for the engine's default), `databaseName`, the two encryption checkboxes, `authenticationMethod` and `loginName` (only for `Secret`). The form shows whether an encrypted password is saved without returning its value. A replacement password is optional when one is already saved; legacy connections require a password. Leaving the field blank preserves an existing encrypted credential. Changing anything but the name clears the latest test result.
- **Connection list:** besides client, name, server, database and authentication, it shows the **Engine** and the **Latest test**: *Succeeded*, *Failed: <category>* or *Not tested*.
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

### The connection wizard

`/connections/new` is one page that shows one step at a time. Each step has **Next** and, after the first, **Back**; every value typed so far travels with each submission as hidden fields, so going back and forward keeps them (except a password, which is never carried).

1. **Client, name and engine:** the client (from the stored clients), the connection name and the database engine.
2. **Server and database:** the server name, the port (the hint shows the engine's default: 1433 or 5432), the database name (empty for the engine's default) and the two encryption options, **Use encryption** (on by default) and **Trust the server certificate without validating it** (off by default; for self-signed certificates).
3. **Authentication:** the methods allowed for the engine (PostgreSQL offers only `Secret` and managed identity), and for `Secret` the login name. The password is requested only on the review step.
4. **Review, test and save:** a summary of every value, each group with a **Change** button back to its step; the optional test; and **Save connection**.

**Next** checks only what the step can check by itself (a client chosen, a name, a server name, a numeric port, a method allowed for the engine). The full rules run in the backend on **Test connection** and on **Save connection**; when the backend refuses a value, the wizard opens the step that owns it with the backend's message, and keeps the other values.

**Test before saving.** On the review step the wizard asks for a **password** for `Secret`. For `Integrated`, it asks for a **domain**, a **Windows user name** and a **password**, used through NTLM (there is no Kerberos and the backend's own Windows identity is not used). For `ManagedIdentity` it says the method cannot be tested yet and offers no test. **Test connection** runs the test from the backend container and shows either *Connection succeeded* with the server version, or *Test failed* with the category and a message; an unsaved test stores neither a connection nor a credential, and the wizard stays on the review step. The password is cleared after every request. **Save connection** sends the Secret password again and the backend stores it encrypted. Above the save button a sentence says how the connection will be saved: *untested* (no test, or values changed since), with the *successful* test, or with the *failed* test result.

**Saving never needs a successful test**, so a connection can be recorded before its database exists. When the values saved are the ones just tested, the test outcome and time become the connection's latest test (see [Testing connections](#testing-connections)).

**Test from the detail page.** The connection page shows a **Latest test** section (*Not tested*, *Succeeded* with the time and version, or *Failed* with the time, category and message) and a **Test connection** form with the credential fields that fit the method. For `Secret`, the saved encrypted password is used automatically when available; a replacement password may be entered, and is retained only if the test succeeds. A legacy connection without encrypted credentials requires a password, which is saved encrypted only after success. The page runs the test on the stored values, shows the outcome and stores it as the latest test. A `ManagedIdentity` connection page says it cannot be tested yet.

**Passwords are never shown again.** Every password field is a `type="password"` field with `autocomplete="off"` and no value. A password is never filled back after a test, save, refused submission or step change, never carried to another step, and never kept in a session, cookie or log. A `Secret` password is stored only as authenticated ciphertext in Maryam's database after a save or successful operation. The domain and Windows user name of an `Integrated` test are used only for that test.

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
| `GET /api/connections` | Lists every connection, ordered by client code then connection name (`connectionId`, `clientId`, `clientCode`, `connectionName`, `databaseEngine`, `serverName`, `port`, `databaseName`, `authenticationMethod`, `loginName`, `hasCredential`, `requiresEncryption`, `allowUntrustedCertificate`, `lastTest`). |
| `POST /api/connections` | Records a connection. Body: see [Connection fields](#connection-fields), plus `password` for `Secret` authentication. The backend encrypts the password before saving. Answers `201` with the connection and credential-presence metadata only. When the same values were tested with `POST /api/connections/test` in the same session within the last 15 minutes, that outcome is stored as the new connection's `lastTest`; otherwise it is untested. |
| `GET /api/connections/:connectionId` | Returns one connection. |
| `PUT /api/connections/:connectionId` | Changes a connection. Body: the [connection fields](#connection-fields) without `clientCode`, and an optional replacement `password` for `Secret`. Omitting or leaving the password blank preserves an existing encrypted credential; legacy connections require a replacement. Changing any value used to reach the database clears `lastTest`; a rename alone keeps it. |
| `DELETE /api/connections/:connectionId` | Removes a connection that no source uses; answers `200` with `{"ok":true}`. |
| `POST /api/connections/test` | Tests connection values that have not been saved. See [Testing connections](#testing-connections). |
| `POST /api/connections/:connectionId/test` | Tests a saved connection and stores the outcome as its `lastTest`. See [Testing connections](#testing-connections). |
| `GET /api/connections/:connectionId/sources` | Lists compatible Sources and their registered tables/scopes for schema browsing. See [Discovering and synchronizing tables](#discovering-and-synchronizing-tables). |
| `POST /api/connections/:connectionId/schema` | Discovers visible tables and columns using credentials supplied for this request. See [Discovering and synchronizing tables](#discovering-and-synchronizing-tables). |
| `POST /api/connections/:connectionId/schema/sync` | Re-discovers selected tables and atomically adds or updates warehouse metadata. See [Discovering and synchronizing tables](#discovering-and-synchronizing-tables). |
| `GET /api/environments` | Lists the environments in sort order: `environmentCode`, `environmentName`, `sortOrder`. |
| `GET /api/environments/:code` | Returns one environment by code (`DEV`, `QA` or `PROD`). |
| `PUT /api/environments/:code` | Changes an environment's display name and sort order. Body: `environmentName`, `sortOrder`. |
| `POST` / `DELETE` `/api/environments` or `/api/environments/:code` | Not allowed: environments are fixed. Answers `405` with `{"error":"Environments are fixed: they cannot be created or deleted."}`. |

Request bodies are JSON objects with the field names given above. A missing or non-text configuration field is passed to the procedure as `NULL`, so the rule and its message stay in SQL; `sortOrder` may be a number or a string of digits. Responses use the same non-secret field names as the records above: `GET` list routes answer an array, `POST` answers `201` with the stored record, `PUT` answers `200` with the stored record, and `DELETE` answers `{"ok":true}`. Connection responses expose only `hasCredential`; they never include a password, legacy reference or ciphertext. Passwords supplied in request bodies are encrypted by the backend before database writes and are never logged or returned.

### Connection fields

| Field | Values | Left out |
| --- | --- | --- |
| `clientCode` | The client's code (create and unsaved test only). | |
| `connectionName` | Not blank, unique per client. | |
| `databaseEngine` | `SQL Server` or `PostgreSQL`. | `SQL Server` |
| `serverName` | Host name or address. Not blank. | |
| `port` | 1 to 65535, as a number or a string of digits; `null` or `""` for the engine's default (1433 or 5432). | default port |
| `databaseName` | The database to open; `null` for the engine's default (the login's default database on SQL Server, `postgres` on PostgreSQL). | `null` |
| `authenticationMethod` | `Secret`, `ManagedIdentity` or, for SQL Server only, `Integrated`. | |
| `loginName` | Required for `Secret`, `null` for the other methods. Not a secret. | `null` |
| `requiresEncryption` | `true` or `false` (also `"true"`, `"false"`, `"on"`, `"off"`, `"1"`, `"0"`). | `true` |
| `allowUntrustedCertificate` | `true` to accept a server certificate without validating it, such as a self-signed one. | `false` |

`lastTest` is `null` for an untested connection, otherwise `{"testedTs":"2026-12-21T10:11:13.000Z","status":"Failed","failureCategory":"LoginFailed","message":"The server refused the login for user 'crm_reader'."}`: the UTC time of the test, `Succeeded` or `Failed`, the failure category (`null` on success) and the server version on success or a message without secrets on failure.

For a `Secret` connection, `password` is a transient request field rather than a connection-record field. It is required when creating the connection or replacing a legacy credential, optional when replacing an already-saved credential, and never returned. `hasCredential` indicates only whether encrypted bytes are present.

### Testing connections

A test opens one real connection **from the backend container** to the described server, with the described engine, port, database, authentication and encryption options, runs a read-only version query (`SELECT SERVERPROPERTY('ProductVersion'), @@VERSION` on SQL Server, `SHOW server_version` on PostgreSQL), and closes the connection. Nothing is created or changed on the target. Because the connection starts in the backend container, the target must be reachable from the Docker network, not just from your browser: a server reached only through a VPN or a hosts-file entry on your machine may answer `Unreachable`.

| Endpoint | Body | Answer |
| --- | --- | --- |
| `POST /api/connections/test` | The [connection fields](#connection-fields) with `clientCode`, plus the credential fields below. | `200` with `{"outcome":...,"testedTs":"..."}`. The values are first checked with `cfg.ValidateConnection`, under exactly the rules of saving; a rule error answers `400` and nothing is attempted. No connection and no test result is stored. |
| `POST /api/connections/:connectionId/test` | Only the credential fields below. | `200` with `{"outcome":...,"testedTs":"...","connection":{...}}`: the connection with its new `lastTest`. `404` (`51904`) for a missing connection, and nothing is attempted. |

For a saved `Secret` connection, the backend decrypts its stored credential for the operation. A legacy connection without encrypted credentials must be given a password. A password supplied to a saved-connection test replaces the saved value only after the test succeeds; on failure it is used only for that test. Unsaved tests never retain credentials. Passwords are never logged, returned or shown again.

If the target operation succeeds but the encrypted credential or test result cannot be persisted, the endpoint returns an explicit error rather than reporting successful retention.

| Method | Credential fields |
| --- | --- |
| `Secret` | Uses the saved encrypted password when available. Otherwise, or to replace it, send `password` with the connection's `loginName`. A password supplied to a saved connection is retained only after a successful test. |
| `Integrated` (SQL Server) | `domain`, `windowsUserName` and `password`: a Windows account used through NTLM. Kerberos and the backend's own Windows identity are not supported. NTLM has been checked only against the driver configuration, not against a real domain. |
| `ManagedIdentity` | None. Managed identity cannot be tested yet: the outcome is `UnsupportedAuthentication` without any connection attempt, and it is stored for a saved connection. |

The outcome is `{"succeeded":true,"serverVersion":"Microsoft SQL Server 2025 (RTM-CU11-GDR) (KB5133577) - 17.0.5075.4 (X64)"}` or `{"succeeded":false,"category":"LoginFailed","message":"The server refused the login for user 'crm_reader'."}`. A failed test still answers `200`: the failure is the result of the test, not an error of the request. The categories are:

| Category | Meaning |
| --- | --- |
| `Unreachable` | The server name does not resolve, or nothing accepts connections on the port. |
| `LoginFailed` | The server refused the login or password. |
| `DatabaseNotFound` | The database does not exist, or the login cannot open it. For SQL Server, a login failure on a named database is checked once more without the database: if that login works, the database is what failed. |
| `Timeout` | The server did not answer in time. |
| `Encryption` | The encrypted connection could not be set up: an untrusted (for example self-signed) certificate, or a server without encryption. Check `requiresEncryption` and `allowUntrustedCertificate`. |
| `UnsupportedAuthentication` | Managed identity, which cannot be tested yet. |
| `Other` | Anything else; the message is the driver's own, with every supplied secret replaced by `***`. |

Known categories use fixed messages, so a driver message reaches the page only for `Other`, and only after the password, its URL-encoded form and the Windows account have been removed from it. Every message is cut to 400 characters.

**Time limit:** the driver gets 15 seconds to connect and 10 seconds for the query, and the backend stops waiting after 25 seconds in any case and answers `Timeout`. Each test uses its own connection, so a slow target does not hold up other requests.

**Saving right after a test:** the backend keeps, in memory and per session, the outcome of the latest unsaved test with a fingerprint of the non-secret values (never the password). When `POST /api/connections` stores the same values within 15 minutes, that outcome and its time become the new connection's `lastTest`. Changed values, another session, an older test or a backend restart mean the connection is saved untested.

The backend log records each test with the connection id (or `unsaved`), the engine, the result category and the duration only.

```powershell
curl.exe -s -b cookies.txt -H "Content-Type: application/json" -d '{"clientCode":"acme","connectionName":"acme-crm","databaseEngine":"SQL Server","serverName":"sqlserver","port":1433,"databaseName":"CRM","authenticationMethod":"Secret","loginName":"crm_reader","requiresEncryption":true,"allowUntrustedCertificate":true,"password":"the password"}' http://127.0.0.1:3000/api/connections/test
# {"outcome":{"succeeded":false,"category":"LoginFailed","message":"The server refused the login for user 'crm_reader'."},"testedTs":"2026-12-21T10:11:12.678Z"}
curl.exe -s -b cookies.txt -H "Content-Type: application/json" -d '{"password":"the password"}' http://127.0.0.1:3000/api/connections/3/test
```

### Discovering and synchronizing tables

All three endpoints require a signed-in session and a saved connection. A missing connection answers `404` with code `51904`; an unauthenticated request answers `401`. Discovery and synchronization connect from the backend to the connection's effective database and read only visible user base tables and columns. Views and system tables are excluded. An empty `tables` array is a successful empty catalog; visibility depends on the supplied account and does not imply that inaccessible tables do not exist.

The connection detail page offers **Browse tables** for supported engines. Browse uses credentials for one read-only discovery request and displays the resolved database and schema groups. Checkboxes identify tables by the `(schemaName, tableName)` pair, so same-named tables in different schemas remain independent. Choosing a Source initially checks its discovered matches; changing the Source rebuilds the selection without saving anything. Each new selected table starts at `COMMON`; existing matches retain their stored scope.

| Endpoint | Request body | Successful response |
| --- | --- | --- |
| `GET /api/connections/:connectionId/sources` | None. | An array of compatible Sources: `sourceId`, `sourceName`, `sourceType`, `connectionId`, and `tables` (`schemaName`, `tableName`, `landingScope`). Only Sources belonging to the connection and client with a matching engine type are listed. |
| `POST /api/connections/:connectionId/schema` | Optional `password` override for `Secret`, or the credential fields below for `Integrated`. A saved encrypted password is used automatically; a legacy connection requires `password`. | `200` with `connectionFingerprint`, resolved `databaseName`, and `tables`: each has `schemaName`, `tableName`, and `columns` (`columnName`, native `dataType`, `isNullable`, `ordinalPosition`, `isPrimaryKey`). |
| `POST /api/connections/:connectionId/schema/sync` | `connectionFingerprint`, the browsed `databaseName`, exactly one of `sourceId` or `newSourceName`, a non-empty `tables` array of `{ "schemaName", "tableName", "landingScope" }`, and an optional `password` override for `Secret` or credentials for `Integrated`. A saved encrypted password is used automatically; a legacy connection requires `password`. `landingScope` is `COMMON` or `ENVIRONMENT`. Do not send column definitions; the backend ignores them and uses its fresh discovery result. | `200` with `sourceId`, `tablesAdded`, `tablesUpdated`, `columnsAdded` and `columnsUpdated`. Counts report actual inserts or changed definitions; an identical repeat returns zero changes. |

For `Secret` authentication, each discovery and synchronization request uses the saved encrypted password when available. A supplied replacement password is retained only after that operation succeeds; a failed operation does not replace the saved value. A legacy reference is only a migration marker and is never resolved; re-enter its password. For SQL Server `Integrated` authentication, send `domain`, `windowsUserName` and `password` for each operation; these credentials are never saved. If operation or credential persistence fails, the endpoint returns an explicit error. `ManagedIdentity` is not supported for schema discovery and is rejected without attempting a connection.

Synchronization is explicit and additive-only. Before writing, it checks the connection fingerprint and effective database, re-reads the selected tables and their columns with the fresh credentials, and rejects any selected table no longer visible. A stale connection or database requires browsing again. Existing table/column metadata absent from discovery is retained, and existing landing scopes and manually selected key flags are preserved; nothing is deleted or disabled. Conflicts with retained metadata or invalid selections reject the whole atomic synchronization.

The browser submits a separate credential for synchronization, and the backend decrypts a saved password again for that operation. Password fields and Windows account fields are never filled back after either request. Save / Sync is disabled until a Source target and at least one table are selected; an empty catalog has an explicit empty state. A successful zero-count result says no metadata changes were needed. A non-stale failure keeps the non-secret browse and selection state available for retry, while credential fields remain blank; stale connection/database/table errors require another Browse.

Validation errors answer `400` as `{"error":"...","code":"..."}`. The route-specific codes include `51043` for a client-wide Source-name collision, `51090` for an empty selection, `51091` for a stale connection fingerprint, `51092` for an invalid Source choice, `51093` for a malformed/duplicate table or invalid scope, `51097` for a changed effective database, `51098` for a selected table no longer visible, and `51099` for unsupported Managed Identity. SQL procedure validation/conflict errors also answer `400` with their procedure code/message. External connection, permission, query and timeout failures answer `502` with `{"error":"<sanitized message>","category":"<category>"}`. No partial result is presented as success, and synchronization does not change the connection's latest test result.

### Error contract

Every error answer is a JSON object with an `error` message (and, for procedure errors, a `code` equal to the SQL Server error number):

| Status | When | Body |
| --- | --- | --- |
| `400` | A `cfg` procedure raised a validation or delete-refusal error (`51000`–`51899`). | `{"error":"<procedure message>","code":"51001"}`. The message names the offending value and comes straight from the procedure. |
| `400` | A connection test is missing the credential its method needs (`51081`), or was given credential fields its method does not take (`51082`); or a `port` is not a whole number (`51029`). Raised by the backend, not a procedure. | `{"error":"A password is needed to test connection 'acme-crm'. It is used for this test only and never stored.","code":"51081"}` |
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

### Opt-in real-engine schema discovery tests

The schema discovery integration test is skipped during the normal backend test run. To opt in, start only the disposable SQL Server and PostgreSQL services from the `test` profile, then run the integration file from the backend container:

```powershell
docker-compose --profile test up -d sqlserver-test postgres-test
docker-compose run --rm --no-deps `
  -e SCHEMA_DISCOVERY_TARGETS=1 `
  -e MSSQL_SA_PASSWORD=<sa password of .env> `
  -e POSTGRES_TEST_PASSWORD=Maryam-Dev-Postgres-1 `
  backend npx tsx --test src/schema-discovery/integration.test.ts
docker-compose --profile test stop sqlserver-test postgres-test
```

The SQL Server test password is the `sa` password of the test container, which is `MSSQL_SA_PASSWORD` in `.env`: pass it with `-e` because the backend itself runs as the application user and does not receive it; the PostgreSQL test password must match `POSTGRES_TEST_PASSWORD` in `.env` (replace the example value in the command if customized). The test targets are fixed to `sqlserver-test` and `postgres-test` on the isolated Compose network; do not redirect these tests to a shared development or production server. Both services have no published ports or persistent data volumes.

With their administrative test accounts, the tests create a uniquely named disposable database on each engine, add a restricted login/role and visible and hidden fixtures, then drop the database and login/role. They verify qualified table identity, primary-key membership, native type details, ordinal gaps after a dropped column, and that inaccessible tables and views are not returned. SQL Server needs `CREATE DATABASE`, `CREATE LOGIN` and database user/object-grant permissions; PostgreSQL needs `CREATEDB`, `CREATEROLE` and grant permissions. The fixture databases are isolated from Maryam's metadata database and contain no application data.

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

- The backend connects as the application login (`MARYAM_APP_USER`, default `maryam_app`), never as `sa`. The `deploy` job creates it and resets its password from `.env` on every run, so to rotate the password change `MARYAM_APP_PASSWORD` and run `docker-compose up -d` (or `docker-compose run --rm deploy`). The login can run the procedures of the `app`, `cfg` and `meta` schemas and read the `cfg` and `meta` tables; it cannot write tables directly, read the `app` user and session tables, or change the schema. `sa` is used only by the server health check, the deployment and the tests.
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
