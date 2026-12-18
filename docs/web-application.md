# The web application

The Maryam web application is a **Node.js backend** and an **Astro frontend styled with Tailwind CSS**. Each runs in its own Docker container, and both start together with the database from the same `docker-compose.yml`. What exists today is a skeleton that proves the stack end to end: the home page asks the backend for its state, and the backend asks the Maryam database. Screens and real endpoints are added on top of it.

This is for local development: both containers run development servers with the source mounted from the repository. Production images, TLS and authentication are not part of it yet.

## The stack

| Part | Where | What it is |
| --- | --- | --- |
| Backend | `web/backend/` | Node.js (LTS) with TypeScript and [Fastify](https://fastify.dev), talking to SQL Server through the `mssql` package. Exposes `GET /health`. |
| Frontend | `web/frontend/` | [Astro](https://astro.build) rendering pages on the server, styled with [Tailwind CSS](https://tailwindcss.com) v4. The home page shows whether the backend and the database are up. |
| Database | `core/maryam-db/` | The Maryam database, described in [running-locally.md](running-locally.md). |

The two web projects are independent npm projects, each with its own `package.json`, `package-lock.json` and `Dockerfile`. You do not need Node.js on your machine: everything runs in the containers.

## Requirements and settings

The requirements and the `.env` file are the same as for the database: see [running-locally.md](running-locally.md). The web application adds two optional settings:

| Setting | Required | Meaning |
| --- | --- | --- |
| `BACKEND_PORT` | no | Port of the backend on this machine, default `3000`. |
| `FRONTEND_PORT` | no | Port of the frontend on this machine, default `4321`. |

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
- The frontend calls the backend **from the server side**, by its name on the Compose network (`http://backend:3000`), so it works whatever host port you publish. Calls made from the browser would need CORS or a proxy route, which is left for the first feature that needs them.

## Checking the setup itself

```powershell
./tests/Test-WebApplication.ps1
```

This runs the behaviour described here (first start, start order, health up and down, the page in both states, loopback-only ports, other ports, data and packages kept across `down` and `up`, a failed deployment, source edits without a rebuild, no password in the files or images) on a throwaway stack with its own project name, ports and password, so it does not disturb a running development stack. It takes a long time, because the first start installs the packages. It reads the licence answer from `ACCEPT_EULA` in your environment or `.env` and stops if it is not `Y`. Use `-Only` to run some checks, for example `-Only 'ports', 'down and up'`.

## Troubleshooting

- **`port is already allocated`**: another program uses 3000 or 4321. Set `BACKEND_PORT` or `FRONTEND_PORT` in `.env`.
- **`up -d` fails with `dependency failed to start`**: a service the next one needs did not become healthy in time. On a slow or busy machine SQL Server and the first package install can take several minutes: run `docker-compose up -d` again, and check `docker-compose ps -a` and `docker-compose logs <service>`.
- **The frontend does not start after a stop** (`Another astro dev server is already running`): Astro records its dev server in `web/frontend/.astro/dev.json`. The container removes it on start, so this means an older container definition is in use: `docker-compose up -d --build`.
- **Edits are not picked up**: check `docker-compose logs backend` for `nodemon` restarts; the polling watchers need a few seconds.
- **Start from scratch**: `docker-compose down -v` then `docker-compose up -d`.
