# Design

## Context

See proposal.md for motivation. `cfg.Connection` currently stores `CredentialRef`; backend test and discovery routes resolve local `keyvault://maryam-local/...` references through an optional vault bridge, while API connection records include the reference. The backend already reads settings from the untracked Compose `.env` file, and its error handling sanitizes credentials used in external connection tests.

## Goals / Non-Goals

**Goals:**
- Keep saved `Secret` passwords usable across backend restarts without a Windows host bridge.
- Protect database copies and backups from plaintext disclosure, while keeping password values out of responses, logs, sessions, cookies, and rendered pages.
- Give legacy connections a non-destructive path to re-enter credentials.

**Non-Goals:**
- Protect credentials from compromise of the running backend or its environment.
- Automatically retrieve values from old references or delete old Windows Credential Manager entries.
- Introduce managed identity support for tests or discovery.

## Decisions

1. **Use application-level authenticated encryption.** Use Node's built-in crypto with AES-256-GCM, a fresh 12-byte nonce per encryption, and an authenticated envelope containing a format version, nonce, tag, and ciphertext. This avoids a new dependency and lets both SQL Server and PostgreSQL target passwords use the same mechanism. SQL Server Always Encrypted was considered but would add certificate/key provisioning and client-driver configuration, retaining much of the setup burden this change removes.

2. **Keep the encryption key outside the database and images.** Add `CONNECTION_CREDENTIAL_ENCRYPTION_KEY` to the untracked `.env` flow as exactly 64 hexadecimal characters representing 32 bytes; pass it only to the backend container. Validate it at startup and fail with a safe, actionable error if missing or malformed. The key must remain stable and be backed up separately: losing it makes saved credentials unrecoverable. Rotating it requires decrypting and re-encrypting all saved credentials before replacing the key.

3. **Separate new ciphertext from legacy references.** Add a nullable `CredentialCiphertext VARBINARY(MAX)` column. Preserve the old reference only as a legacy marker during rollout; do not use it to resolve credentials or return it through APIs. New or explicitly updated `Secret` records store ciphertext and clear the marker. Existing rows remain usable as connection descriptions but require password entry before an operation; successful tests, discovery, or synchronization persist the supplied password encrypted. Failed operations do not save it.

4. **Encrypt at the backend boundary and keep ciphertext private.** Encrypt before invoking configuration-store writes; decrypt only inside the authorized test/discovery/synchronization request. API-facing connection models expose only whether a credential exists, not ciphertext. Successful-operation credential updates should be committed alongside the corresponding Maryam database result where possible, so the UI does not claim that a credential was retained when persistence failed.

5. **Collect save credentials without carrying plaintext between wizard requests.** Keep the wizard's existing non-secret values across steps, but request the password on the review action that saves or tests. An unsaved test remains transient, so saving afterward asks for the password again. Editing a connection leaves the existing encrypted value untouched when the password field is blank; a legacy connection requires a replacement password when saved.

6. **Remove the local-vault surface.** Remove the vault routes, pages, bridge client, bridge settings and reference selectors. Preserve the existing session, test-result sanitization, and operation-time credential handling patterns; do not create a replacement secret-management page.

## Risks / Trade-offs

- [Database or backup copied without the application key] → Ciphertext remains protected by AES-GCM; keep the key out of the database and maintain a protected, independent key backup.
- [Key loss or accidental change] → Saved credentials become unusable; document that the key must be preserved and require explicit re-entry if decryption fails rather than treating failure as an empty credential.
- [Application host compromise] → The running backend can decrypt credentials → Limit key access to the backend runtime and state clearly that this design protects database copies, not a compromised application host.
- [Credential persistence fails after an external operation succeeds] → The user could believe a password was retained when it was not → Return an explicit persistence error and do not expose a success-shaped retention result.
- [Legacy references point to unavailable external secrets] → Existing connections need user intervention → Retain their connection metadata, prompt for a password, and clear the legacy marker only when an encrypted replacement is saved.

## Migration Plan

1. Add the encrypted column and deployment-safe constraints while preserving existing `CredentialRef` values as legacy markers; update procedures to accept only ciphertext for new writes.
2. Add and document the required local encryption key, wire it only to the backend, and fail backend startup if it is absent or malformed.
3. Deploy backend and UI behavior that uses ciphertext, prompts for legacy credentials, and never returns references or encrypted values.
4. Remove the Windows vault pages, API routes, bridge code, and related settings. Existing OS-vault entries are not automatically deleted.
5. Rollback can restore the previous app for rows that still have legacy references. Rows created or migrated to ciphertext require the matching encryption key and cannot be used by the previous reference-only app; back up the database and key before deployment.

## Open Questions

None.
