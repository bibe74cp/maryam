# Design

## Context

The repository holds the Maryam database and the warehouse core (SQL projects), their tSQLt tests and the documentation. There is no application code yet, and no `web/` directory. The in-flight change `add-database-container` (9 of 18 tasks done when this was written) creates the `docker-compose.yml` with `sqlserver` and `deploy` services, `.env.example`, `.dockerignore` (which already excludes `openspec` and `.env` from the build context), `.gitignore` entries, and `tests/Test-DockerDatabase.ps1`. This change builds on those files and must be applied after the database services are final. See `proposal.md` for motivation and scope; the requirements are in the `web-application` spec.

The host runs Windows with Docker Desktop and the standalone `docker-compose` command. Developers on other systems are expected to use the same files.

## Goals / Non-Goals

**Goals:**

- `docker-compose up -d` gives a running database, backend and frontend, in dependency order, and editing source shows up without rebuilding.
- A first, deliberately small vertical slice (browser → frontend → backend → database) proves the stack end to end, so the first real feature starts from something that works.
- The database stack keeps working on its own: nothing in this change breaks the behaviour specified in `database-container`.

**Non-Goals:**

- Production images, TLS, a reverse proxy, authentication, any real API or screen.
- Browser-side calls from the frontend to the backend (they would need CORS or a proxy; see decision 4).

## Decisions

### 1. Two independent projects under `web/`

`web/backend/` and `web/frontend/` are separate npm projects, each with its own `package.json`, lockfile, `Dockerfile` and `.dockerignore`. There is no npm workspace and no shared package.

*Why:* the two services share nothing yet, and separate projects keep each image's context small and each dependency tree independent. A shared contract (types for the API) can be added when there is one.
*Alternatives:* an npm workspaces monorepo (extra tooling for no shared code yet); putting the frontend and backend in one container (against the request, and it hides the network boundary the real application will have).

### 2. Backend: Node.js LTS, TypeScript, Fastify, `mssql`

The backend uses the current Node.js LTS (major 24, `node:24-slim`), TypeScript, **Fastify** as the HTTP framework and the **`mssql`** package (the `tedious` driver) for SQL Server. In development it runs under `nodemon` with `tsx` as the executor (see decision 7), so a saved change restarts the process. Tests use the built-in `node --test` through `tsx`, with Fastify's `inject` for HTTP calls, so no test framework is added.

The endpoint is `GET /health`. It answers `200 {"status":"ok","database":"up"}` when `SELECT 1` succeeds within a short timeout (3 seconds), and `503 {"status":"degraded","database":"down"}` otherwise, and logs the database error on the server only. The connection pool is created lazily and the process starts even when the database is down, so a database outage shows up as `degraded` rather than as a crash loop. The connection uses encryption with `trustServerCertificate` enabled, because the development SQL Server container has a self-signed certificate; this is acceptable only because the target is a local development database and is stated in the docs.

*Why:* TypeScript for a long-lived code base; Fastify because it is small, fast, typed and has a built-in test helper; `mssql` because it is the usual Node.js client for SQL Server. The Debian-based `slim` image rather than Alpine because Tailwind's and esbuild's native binaries are best supported on glibc.
*Alternatives:* Express (older, no built-in typing or `inject`); NestJS (a framework's worth of structure before there is anything to structure); an ORM such as Prisma (SQL Server support exists, but the Maryam database is a SQL project that is the source of truth, and the ORM would want to own the schema); running TypeScript natively in Node.js without `tsx` (fewer dependencies, but type stripping and watch mode behaviour vary by Node.js version).

### 3. Frontend: Astro (server-rendered) with Tailwind CSS

The frontend is an **Astro** application with the **`@astrojs/node`** adapter in server (SSR) mode, and **Tailwind CSS v4** through its Vite plugin (`@tailwindcss/vite`), with the stylesheet imported by the layout. The home page is rendered on the server: it calls the backend health endpoint during rendering and shows the result. The dev server is started with `astro dev --host 0.0.0.0` so it is reachable through the published port.

*Why SSR:* the page needs the backend's state at the time it is opened, and rendering on the server lets it call the backend by its internal name (decision 4). A static build could not show live state. The Node adapter also means the same app can later be run as a production server without changing the rendering model.
*Alternatives:* a static site with browser-side fetch (needs CORS or a proxy and makes the page depend on the published backend port); Tailwind v3 with the PostCSS integration (the v4 Vite plugin is the current, documented path for Astro).

### 4. The frontend talks to the backend over the Compose network

The frontend gets `BACKEND_URL=http://backend:3000` from Compose and calls it from the server side. Container ports are fixed (3000 and 4321); only the host side of the mapping is configurable. A different published port therefore changes nothing inside the stack.

*Why:* it keeps the services decoupled from the host's port choices and means the backend does not need CORS. When a screen needs browser-side calls, that is a decision for the change that introduces it (a proxy route in Astro or CORS on the backend).

### 5. Source mounted, dependencies in named volumes

Each service mounts its project directory from the repository at `/app`, and mounts a **named volume over `/app/node_modules`** (`maryam-backend-node-modules`, `maryam-frontend-node-modules`), so the Linux dependencies never mix with whatever the host may have. The images contain only Node.js, the working directory and an entrypoint; they hold no source and no packages. The entrypoint compares a hash of `package-lock.json` with a stamp stored inside the volume and runs `npm ci` only when they differ (first start, or after a dependency change), then starts the dev command. Both services run as the unprivileged `node` user; the Dockerfile creates `/app/node_modules` owned by that user so the volume inherits the ownership.

Found while implementing: on Docker Desktop for Windows the files of a bind mount appear owned by root and read-only to the `node` user (new files can be created, existing ones cannot be overwritten). The entrypoint therefore uses `npm ci`, which never writes the lockfile, and empties the `node_modules` volume first because `npm ci` cannot remove a mount point; `npm install` would fail on `package-lock.json`. The lockfile is changed deliberately, with `npm install --package-lock-only` in a throwaway container (installing into a Windows bind mount is also very slow, minutes instead of seconds).

*Why:* nothing is baked in, so editing source or changing dependencies never needs an image rebuild, and a second start skips the install. A lockfile per project is committed (and generated in a container, so the host needs no Node.js).
*Alternatives:* installing at image build and mounting only `src` (a dependency change would need `--build`, and a forgotten flag gives a confusing stale environment, the same trap decision 2 of the database change avoids); an anonymous volume (not reused across `down`).

### 6. Compose: startup order and ports

Two services are added to the existing `docker-compose.yml`:

- `backend`: `depends_on` `sqlserver` with `service_healthy` and `deploy` with `service_completed_successfully`; a health check that requests `/health` using Node.js itself (no extra tool in the image); published as `127.0.0.1:${BACKEND_PORT:-3000}:3000`.
- `frontend`: `depends_on` `backend` with `service_healthy`; published as `127.0.0.1:${FRONTEND_PORT:-4321}:4321`.

The database settings reach the backend as `DB_HOST=sqlserver`, `DB_USER=sa`, `DB_PASSWORD=${MSSQL_SA_PASSWORD}` and `DB_NAME=${MSSQL_DATABASE:-Maryam}`, taken from the same `.env`, so the password exists in one place only. It is passed as a runtime environment variable, never as a build argument or in the image. `.env.example` gains the commented, optional `BACKEND_PORT` and `FRONTEND_PORT`.

*Interaction with `add-database-container`:* because the backend waits for `deploy` to complete, `docker-compose up -d` now returns only after the deployment has finished, and exits non-zero with the reason if it failed, instead of returning right after the containers start. That matches the database spec (the deployment's status and log stay visible) and the web spec (nothing starts when the deployment fails). It does mean the database verification script must start the database on its own by naming the services (`up -d sqlserver deploy`), so that its throwaway stacks do not also build and start the web containers; a task covers this.

*Alternatives:* a Compose profile for the web services (the request asks for everything to start from the same file, and a default `up -d` that leaves the application out would surprise); a restart policy that retries until the database is ready (hides ordering problems that `depends_on` makes explicit).

### 7. Hot reload through the Windows bind mount

Docker Desktop on Windows does not always deliver file-change events from a bind-mounted host directory into the container. Checked on the development machine: Vite (Astro) with polling switched on (`WATCH_POLLING=true` set by Compose, which costs some CPU) picks up an edit within seconds, while `tsx watch` **missed edits to the backend source**. The backend therefore runs `nodemon --legacy-watch` (polling) with `tsx` as the executor, which restarted the backend on every edit.

Astro also records its running dev server in `.astro/dev.json` inside the mounted source, so the file outlives the container and a stopped stack leaves a stale entry that made the next start fail ("Another astro dev server is already running", even matching the new container's own PID). The frontend entrypoint removes that file before starting.

### 8. A script verifies the stack end to end

`tests/Test-WebApplication.ps1` exercises the spec scenarios against a throwaway stack with its own Compose project name, ports and settings file, so it never touches a developer's running stack: first start and reachability, the health endpoint in the up and down states (by stopping the database), the page in both states, the loopback binding, other ports, the startup order and the failed deployment, source changes showing up, no password in the images or the repository, and `down` then `up` keeping the data and skipping the package install. The backend's own unit tests run with `docker-compose run --rm backend npm test`, and the frontend's type check with `docker-compose run --rm frontend npm run check`.

## Risks / Trade-offs

- **File watching through the bind mount may miss edits on Windows** → polling for Vite, and the documented fallback for the backend (decision 7), checked by a task on the real machine.
- **First start is slow** (Node.js image pull, `npm ci` for two projects, plus the database's own downloads) → later starts skip all of it thanks to the volumes.
- **`up -d` now waits for the database deployment** → intended (decision 6); the docs say so, and `docker-compose up -d sqlserver deploy` keeps the database-only flow.
- **The backend uses the `sa` login** → acceptable for a local, disposable development database and written down as deferred; a least-privilege login belongs with the first feature that needs a real data-access layer.
- **Self-signed certificate trusted blindly** (`trustServerCertificate`) → development only; production configuration is out of scope and the docs say so.
- **Pinned majors drift** (Node.js 24, Astro, Tailwind 4, Fastify) → lockfiles pin exact versions; moving a major is a deliberate change.
- **Linux hosts: file ownership of the bind mount** (the container user is `node`, uid 1000) → the only files written into the mount are Astro's generated `.astro/` types and lockfile updates; documented as a known point, not solved here.
- **Port 3000 or 4321 may already be in use** → both are configurable and the docs say so.

## Open Questions

- Whether browser-side calls should go through an Astro proxy route or through CORS on the backend is left to the first change that needs them; nothing here prevents either.
