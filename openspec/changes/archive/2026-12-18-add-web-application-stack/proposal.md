# Proposal

## Why

Maryam records its clients, servers, environments and warehouse metadata in the Maryam database, but the only way to read or change that data today is SQL. The project needs a web application on top of it, and before any screen is built the team has to agree on the stack and have a working skeleton that every developer starts with one command, like the database. Fixing the stack now (Node.js backend, Astro frontend, Tailwind for the UI) keeps the first features from each choosing their own tooling, and starting everything from the same `docker-compose.yml` as the database means no one installs Node.js, builds anything by hand or wires the pieces together.

## What Changes

- Add a **backend** under `web/backend/`: a Node.js service written in TypeScript, running in its own container, that connects to the Maryam database and exposes a small HTTP API. This change only provides a health endpoint that reports whether the service is up and whether the database answers.
- Add a **frontend** under `web/frontend/`: an Astro application styled with Tailwind CSS, running in its own container, with a home page that calls the backend and shows its state. It is the skeleton the real screens will be added to.
- Extend the existing `docker-compose.yml` with a `backend` and a `frontend` service, so that **`docker-compose up -d` starts the whole stack**: database, deployment of the database, backend and frontend, in that order and each only once what it needs is ready.
- Both services run in **development mode** inside their containers: the source is mounted from the repository and a change to a file is picked up without rebuilding the image.
- Both services are published on the host's **loopback address only**, on ports set in `.env` (defaults 3000 for the backend and 4321 for the frontend). The frontend reaches the backend over the Compose network.
- The backend takes its database settings from the same `.env` as the database service; **no new secret** is added to the repository.
- Add `docs/web-application.md`, update the README layout, and add a script that verifies the stack end to end.

Out of scope for this change (deferred):

- Any real feature: screens, authentication and authorisation, and API endpoints for clients, environments or metadata.
- Production images, production hosting, TLS, a reverse proxy and a CI pipeline. The containers are for local development.
- A dedicated, least-privilege SQL login for the backend. It connects with the development `sa` login for now, which is acceptable only because the database is a local development one.
- A UI component library beyond Tailwind, and a frontend testing framework.

## Capabilities

### New Capabilities

- `web-application`: the Maryam web application as containers started with the rest of the stack from one `docker-compose.yml`: the Node.js backend with its health endpoint and database connection, the Astro and Tailwind frontend that talks to it, the startup order, the host ports and the way configuration is supplied.

### Modified Capabilities

None. The behaviour of the Maryam database and of the warehouse core does not change. The `database-container` capability (from the in-flight change `add-database-container`) is used as it is and is not modified: the new services only depend on it.

## Impact

- **Dependency on another change:** this change adds services to the `docker-compose.yml` and the `.env.example` created by `add-database-container`, which is still in progress (9 of 18 tasks done). It must be applied after that change is complete, or at least after its `sqlserver` and `deploy` services are final, and it reuses their settings (`MSSQL_SA_PASSWORD`, `MSSQL_DATABASE`).
- **Repository:** new `web/backend/` and `web/frontend/` projects (each with a Dockerfile), new services in `docker-compose.yml`, new entries in `.env.example`, `.dockerignore` and `.gitignore` (`node_modules`, build output), documentation, a README update and a verification script under `tests/`.
- **Developer machines:** Docker with Compose is all that is needed to run the web application. Node.js on the host is optional, for editor support only.
- **Dependencies:** the Node.js LTS image and the npm packages of the two projects (among them Astro, Tailwind CSS, a Node.js HTTP framework and a SQL Server driver), which the design pins.
