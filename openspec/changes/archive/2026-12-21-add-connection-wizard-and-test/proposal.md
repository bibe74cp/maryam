# Proposal

## Why

A Connection today is only a description: a server name, an optional database and an authentication method, typed in a form and never checked. Nothing tells the team whether a connection actually reaches a database until something downstream fails, and nothing records which database product sits behind it. Every connection is meant to stand for a real database, so people need a guided way to enter the parameters and prove they work, while keeping the option of describing a connection whose database is not reachable yet.

## What Changes

- Connections record the **database engine** behind them. For now only **SQL Server** and **PostgreSQL** are supported. Existing connections become SQL Server connections.
- Connections gain the parameters needed to actually connect: an optional **port**, the **login name** for user/password authentication, and **encryption options** (use encryption, trust the server certificate).
- The authentication methods allowed depend on the engine:
  - SQL Server: `Integrated`, `Secret` (user/password) and `ManagedIdentity`.
  - PostgreSQL: `Secret` and `ManagedIdentity`.
  - `ManagedIdentity` stays recordable but cannot be tested yet.
- A new **connection test** opens a real connection to the target database from the backend, runs a harmless read-only query and reports success (with the server version) or a categorized failure: unreachable, login failed, database not found, timeout or encryption problem.
  - A test can run on parameters that have not been saved yet, during the wizard.
  - A test can also run on a saved connection.
- **Secrets stay out of storage.** The password, and for `Integrated` the domain account used through NTLM, is typed for each test, used only for that test and then dropped. It is never stored, logged, returned or shown again. The stored credential reference stays metadata, as before. No reference is resolved to a secret in this change.
- The result of the latest test of a saved connection is stored and shown: when the test ran, whether it succeeded, the failure category and a message without secrets. Changing any parameter that affects reaching the database clears that result.
- The **"New connection" page becomes a wizard**:
  1. Client, name and engine.
  2. Server, port, database and encryption.
  3. Authentication.
  4. Optional test, then save.

  Saving never requires a successful test, so a connection can still be recorded before its database exists. The wizard says plainly when the connection is saved untested or with a failed test.
- The connection detail page offers **"Test connection"**, and the edit page covers the new fields.

Out of scope (deferred):

- Resolving credential references (`keyvault://`, environment or file secrets) to test without typing the password.
- Kerberos or real Windows integrated authentication from the backend's own identity. `Integrated` is tested through NTLM with a typed domain account.
- Testing `ManagedIdentity` connections.
- Engines other than SQL Server and PostgreSQL, even though `meta.Source` lists more source types.
- Browsing the schema of the target database, scheduled or background re-tests, and a history of past tests.
- Restricting which hosts the backend may reach (recorded as a risk in the design).

## Capabilities

### New Capabilities

- `connection-testing`: how the backend opens a real connection to a SQL Server or PostgreSQL database described by a connection, for saved or unsaved parameters, with a credential supplied only for that test. Also covers how results are reported and categorized, which result is stored, and how secrets are kept out of storage, logs and responses.

### Modified Capabilities

- `client-registry`: connections record a database engine (SQL Server or PostgreSQL), a port, a login name and encryption options. The allowed authentication methods depend on the engine. A connection keeps the result of its latest test, cleared when its reachability parameters change. Recording still needs no connection to the client's server.
- `web-configuration-management`: creating a connection goes through a multi-step wizard with an optional test before saving. The connection detail page offers a test of the saved connection and shows the latest result. The create and edit forms cover the new fields.

## Impact

- **Database:** in `core/maryam-db/cfg`:
  - `cfg.Connection` gains the engine, port, login name, encryption and latest-test columns, with check constraints written in the existing `sqlpackage`-stable style. Existing rows deploy as SQL Server with encryption on.
  - `cfg.AddConnection` and `cfg.UpdateConnection` take the new parameters.
  - A new procedure records a test result.
  - New validation errors use the free numbers of the connection block.
  - tSQLt tests cover all of it.
- **Backend:** in `web/backend`:
  - A connection-test module with one driver per engine: `mssql`/tedious for SQL Server, with NTLM for `Integrated`, and the `pg` package for PostgreSQL, which is a new dependency.
  - New endpoints: one to test unsaved parameters and one to test a saved connection.
  - The configuration store and routes extended with the new fields.
  - Tests that check no password ever appears in a response or log.
- **Frontend:** in `web/frontend`, the connection wizard pages replace the single create form. The detail page gains the test form and the latest result, and the edit page and form helpers cover the new fields. Still server-rendered, with no client-side framework.
- **Compose and checks:** a PostgreSQL container in the `test` profile gives the end-to-end check a real PostgreSQL target. The development SQL Server is the SQL Server target. `tests/Test-WebApplication.ps1` covers testing and saving through the wizard.
- **Network:** the backend container now opens outbound connections to client database servers, so those servers must be reachable from where the backend runs.
- **Docs:** `docs/clients-and-environments.md` and `docs/web-application.md` describe the new fields, error numbers, endpoints and wizard.
