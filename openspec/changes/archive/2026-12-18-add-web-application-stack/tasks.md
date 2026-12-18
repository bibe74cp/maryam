# Tasks

Prerequisite: the `sqlserver` and `deploy` services of `add-database-container` are final and working (its groups 1 and 2), and the Docker daemon is running.

## 1. Backend

- [x] 1.1 Create `web/backend/` (`package.json`, `tsconfig.json`, `Dockerfile` for `node:24-slim` running as `node` with an owned `/app/node_modules`, `docker-entrypoint.sh` that runs `npm ci` only when the `package-lock.json` hash differs from the stamp in the volume, `.dockerignore`) with Fastify, `mssql`, TypeScript and `tsx`; add `node_modules/` and the Astro and TypeScript build output to `.gitignore`, and check `.gitattributes` already keeps `*.sh` on LF; generate `package-lock.json` in a container and verify the image builds and `npm ci` succeeds in it
- [x] 1.2 Implement `GET /health` (database check with `SELECT 1` and a 3-second timeout, 200 `ok/up` or 503 `degraded/down`, error logged on the server only, lazy pool, start-up independent of the database) in `web/backend/src/`, with `node --test` tests using Fastify `inject` and a stubbed database for the up case, the down case, a slow database and the absence of credentials in the body; verify `npm test` passes in the container
- [x] 1.3 Add the `backend` service to `docker-compose.yml` (source mount, named `node_modules` volume, `DB_*` variables derived from `MSSQL_SA_PASSWORD` and `MSSQL_DATABASE`, `depends_on` `sqlserver` healthy and `deploy` completed successfully, health check using Node.js, port `127.0.0.1:${BACKEND_PORT:-3000}:3000`) and the optional `BACKEND_PORT` entry in `.env.example`; verify `docker-compose up -d` ends with the backend `healthy` and `curl http://127.0.0.1:3000/health` returns 200 with `database: up`
- [x] 1.4 Verify the backend against the real database in both states: stop `sqlserver` and check `/health` returns 503 with `database: down` and no password or connection detail in the body, start it again and check it returns to 200 without restarting the backend; verify that with a failing `deploy` the backend is not started

## 2. Frontend

- [x] 2.1 Create `web/frontend/` (`package.json`, `astro.config.mjs` with the Node adapter in server mode, the Tailwind v4 Vite plugin and polling file watching switched by an environment variable, `tsconfig.json`, `Dockerfile`, `docker-entrypoint.sh`, `.dockerignore`, `src/styles/global.css` importing Tailwind) and generate `package-lock.json` in a container; verify the image builds, `npm ci` succeeds and `npm run check` (`astro check`) passes in the container
- [x] 2.2 Implement the home page and its layout: rendered on the server, it calls `${BACKEND_URL}/health` with a short timeout and shows the backend and database state (up, or which part is down, never an error page), styled with Tailwind classes; verify with the stubbed or stopped backend that the page renders in the up, database-down and backend-unreachable cases (a test or a documented command per case)
- [x] 2.3 Add the `frontend` service to `docker-compose.yml` (source mount, named `node_modules` volume, `BACKEND_URL=http://backend:3000`, dev server on `0.0.0.0`, `depends_on` `backend` healthy, port `127.0.0.1:${FRONTEND_PORT:-4321}:4321`) and the optional `FRONTEND_PORT` entry in `.env.example`; verify `docker-compose up -d` starts the whole stack from a clean state and `http://127.0.0.1:4321` shows both states up, with a Tailwind class used by the page present in the delivered stylesheet
- [x] 2.4 Verify a changed `BACKEND_PORT` leaves the page working (frontend still reaches `backend:3000`), and that the frontend is not started while the backend is unhealthy

## 3. Development experience

- [x] 3.1 Verify on this machine that editing the frontend home page text shows up on reload, and that editing a backend source file restarts the backend and changes its response, both without rebuilding; if the backend misses the change through the Windows mount, switch it to `nodemon --legacy-watch` as decided in the design and record the finding in `design.md` decision 7
- [x] 3.2 Verify that `docker-compose down` followed by `docker-compose up -d` keeps the database rows and starts the web services again without `npm ci` running (check the entrypoint log), and that changing a dependency in a `package.json` and its lockfile triggers the install once on the next start

## 4. End-to-end verification script

- [x] 4.1 Add `tests/Test-WebApplication.ps1`, running each check on a throwaway stack with its own project name, ports and settings file; implement first start and reachability, health up and down, the page in both states, loopback-only binding and other ports, and verify the script passes and leaves no containers or volumes of its own behind
- [x] 4.2 Extend the script with startup order and a failed deployment (nothing downstream starts), source edits showing up, `down` then `up` keeping data and skipping the install, and no password in the repository files or the image layers (`docker history` and a scan of the files); verify the whole script passes
- [x] 4.3 If `tests/Test-DockerDatabase.ps1` exists, change it to start only `sqlserver` and `deploy` by name so its throwaway stacks do not build or start the web services, and verify it still passes and that its stacks hold no web containers

## 5. Documentation and integration

- [x] 5.1 Write `docs/web-application.md` (the stack and why, the project layout, `docker-compose up -d` and what it now waits for, URLs and ports, the settings, running the backend tests and the frontend check in a container, `down` versus `down -v`, the development-only choices: `sa` login, trusted certificate, dev servers; port conflicts and the Windows file-watching note) and verify every command in it runs as written
- [x] 5.2 Update the README repository layout and getting started with the web application and a link to the new doc, and cross-reference it from `docs/running-locally.md` if that file exists; verify the links resolve
- [x] 5.3 Run `openspec validate add-web-application-stack`, the backend tests, the frontend check, `tests/Test-WebApplication.ps1`, and (if present) `tests/Test-DockerDatabase.ps1` and `docker-compose run --rm tests`, from a clean checkout with `docker-compose down -v` beforehand, and verify all pass

## Workflow follow-up

- Archive `add-database-container` first, then this change, once each has been reviewed.
