# Tasks

## 1. Encryption foundation

- [x] 1.1 Add the versioned AES-256-GCM credential codec and key parsing/validation in the backend; verify round-trip, distinct nonces, tamper rejection, malformed ciphertext handling and invalid-key cases with focused unit tests.
- [x] 1.2 Require the 64-character hexadecimal key at backend startup, pass it only through the backend Compose environment, and document generation, protection and backup in `.env.example`; verify startup fails safely when the key is missing or invalid and that no key enters an image.

## 2. Database model and persistence

- [x] 2.1 Add `CredentialCiphertext` and legacy-reference handling to `cfg.Connection`, constraints and connection procedures; verify existing rows deploy without credential conversion and add/update/validation rules pass `.\tests\Invoke-DbTests.ps1 -Target maryam-db`.
- [x] 2.2 Update configuration storage and schema synchronization to persist encrypted bytes, clear legacy markers on replacement, and expose only credential-presence metadata; verify backend persistence tests and database sync tests pass without returning ciphertext.

## 3. Authorized credential operations

- [x] 3.1 Use saved encrypted passwords for connection tests, schema discovery and synchronization; retain supplied legacy passwords only after successful operations and preserve failure sanitization; verify route tests cover success, failure, missing credentials, invalid ciphertext and no secret leakage.
- [x] 3.2 Update connection test and schema-discovery UI/API behavior for saved and legacy credentials, including explicit persistence errors; verify `npm test` and `npm run typecheck` pass in `web\backend`.

## 4. Configuration UI and local-vault removal

- [x] 4.1 Update connection creation and edit pages to collect passwords only on save/test requests, clear fields after submission, preserve an existing encrypted credential when unchanged, and show credential presence without values; verify frontend tests cover wizard, edit and response-redaction cases.
- [x] 4.2 Remove local-vault pages, routes, bridge code, selectors and Compose settings, and update `docs\web-application.md` plus `docs\clients-and-environments.md`; verify `npm test` and `npm run check` pass in `web\frontend`, and documentation contains no active setup instructions for the removed bridge.

## 5. Integration verification

- [x] 5.1 Extend and run the web application integration test for a fresh connection, a legacy-reference connection, successful credential retention, failed-operation non-retention, restart reuse, and unavailable/wrong key behavior; verify the existing integration harness passes without exposing plaintext or ciphertext.
