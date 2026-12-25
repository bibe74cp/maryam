# Tasks

## 1. Host credential bridge

- [x] 1.1 Implement a Windows Node.js host helper using Windows Credential Manager; verify list, create, replace, resolve and delete behavior with Windows tests, including unavailable-store failures.
- [x] 1.2 Configure a restricted, authenticated backend-to-host helper connection without publishing it externally or baking credentials into images; verify helper absence does not fail backend health, and document the Node.js prerequisite, local setup and recovery in `docs/web-application.md`.

## 2. Backend vault and connection operations

- [x] 2.1 Add the backend vault service and authenticated list/create/replace/delete API routes; verify unauthorized access, metadata-only responses, secret-value redaction, and refusal to delete referenced secrets with route tests.
- [x] 2.2 Resolve local references for connection tests, schema discovery and synchronization while retaining transient credential fallback; verify missing-reference handling, fresh per-operation resolution and no credential leakage with focused backend tests, and document the API behavior in `docs/web-application.md`.

## 3. Vault and connection UI

- [x] 3.1 Add authenticated vault navigation and management screens for list, create, replace and confirmed delete; verify secret values are never refilled or rendered and failures are shown using frontend tests.
- [x] 3.2 Add local secret selection to Secret connection configuration and use saved references for tests and schema operations; verify selections persist as references only, transient fallback still works, and update the relevant connection workflow documentation in `docs/web-application.md`.

## 4. Integration verification

- [x] 4.1 Run backend tests and type-check, frontend tests and Astro check, then verify the Docker stack remains healthy with the bridge absent and that a configured bridge supports an end-to-end secret create/select/test/delete flow without exposing the value.
