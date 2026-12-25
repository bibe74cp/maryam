# Design

## Context

See proposal.md for the motivation. The backend is a Node.js service in a Linux Docker container; the frontend calls it server-side and relays authenticated sessions. Connection records already persist a non-secret `credentialRef` in `cfg.Connection`, using a reference-shaped URI, while tests and schema operations currently receive passwords per request. The backend has no host credential-store integration.

The host-bridge approach is required because the Docker backend cannot access the Windows host credential store directly. Windows is the initial supported host platform; the separately run helper uses the host's installed Node.js runtime.

## Goals / Non-Goals

**Goals:**
- Keep secret values exclusively in the host OS credential store and pass them to the backend only for a single authorized operation.
- Reuse the existing connection reference field and preserve the current per-request credential path when no local vault reference is selected.
- Keep vault failure independent of backend startup and health checks.

**Non-Goals:**
- Adding secrets to the Maryam SQL database, session store, or connection records.
- Implementing per-user vault isolation; the host vault is shared by signed-in users of this local Maryam instance.
- Adding remote or cloud vault providers, rotating secrets, or revealing a previously saved value.

## Decisions

1. **Use a Windows host-side helper for Docker.** The backend container cannot directly access Windows Credential Manager. A small Node.js host process will expose only the vault operations required by Maryam to the backend over a locally restricted, authenticated channel. Its bind address, endpoint and authentication material are local configuration, never baked into an image or committed. The Compose stack remains startable without the helper; vault requests fail explicitly until it is available. Running the backend natively was considered, but would remove vault support from the documented Docker workflow. Storing secrets in SQL or an application file was rejected because it would not meet the selected storage requirement.

2. **Use the existing `credentialRef` as the stable identifier.** Local entries receive a reference in the existing URI shape, such as `keyvault://maryam-local/<secret-name>`. The UI selects this reference and never stores the secret value in the connection. This avoids a database migration and retains the existing connection configuration contract. Existing references that do not resolve in the local vault remain usable with the current transient-password path.

3. **Resolve at the operation boundary, without caching.** For a `Secret` connection, the backend resolves the local reference immediately before testing, browsing or synchronizing. The resolved value is passed directly to the existing connection tester or discoverer, then discarded when the request completes. Integrated credentials continue to be supplied transiently. The bridge returns only names and references for list operations; create/replace responses return metadata only. No route offers a read-secret operation.

4. **Make the vault instance-local and protect references in use.** The vault page and API use the existing signed-in session guard. A secret referenced by a saved connection cannot be deleted; the user must first change that connection's reference. This prevents a successful delete from silently breaking a configured connection. The bridge is restricted to the backend and the local host boundary, not exposed as a public Compose port.

5. **Treat the bridge as optional for service health, mandatory for vault operations.** Backend startup and `/health` continue to depend only on the Maryam database. A bridge outage must surface as an explicit vault or operation error rather than a success-shaped fallback or a generic database-down health result.

## Risks / Trade-offs

- [The bridge becomes a high-value local trust boundary] → Restrict its interface to the backend's local path, authenticate every request, avoid public port publishing, and keep its configuration out of source and images.
- [The Windows credential service may be locked or unavailable, and other host platforms are not supported initially] → Surface service errors, test the Windows adapter, and never fall back to plaintext storage.
- [The host helper requires Node.js and separate setup, and must run for vault operations] → Keep the rest of the Docker stack independent of it and document setup, availability checks and recovery.
- [A secret can change between separate operations] → Resolve it afresh for each operation and do not cache it; each operation uses the value returned at its own start.
- [Legacy or externally managed references will not resolve locally] → Preserve transient credential entry as a compatibility path and do not rewrite existing connection references.

## Migration Plan

1. Add and configure the host bridge, then start it before using the vault; the existing Compose services and health checks remain unchanged.
2. Create secrets in the vault and select their references in `Secret` connection configurations. Existing connections remain unchanged until the user selects a local secret.
3. Rollback requires no database migration: stop or remove bridge configuration and continue using transient credentials. Entries already created in the OS credential store remain there until explicitly removed through the vault or the host OS.
