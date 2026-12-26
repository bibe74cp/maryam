# Clients, servers and environments

All of this configuration lives in the `cfg` schema of the Maryam database. Nothing is stored in files. Recording a client, server, database or connection only changes the Maryam database: nothing is created on the client's server.

## Model

| Table | What it holds |
| --- | --- |
| `cfg.Client` | A client: a unique code (letters, digits and underscore, starting with a letter or underscore, up to 30 characters) and a display name. |
| `cfg.Server` | The one server on which the client's databases are deployed. A server cannot be shared between clients. |
| `cfg.Connection` | A way to reach a database of the client (warehouse or source): database engine, server, port, database, authentication method, login name, encryption options and, for `Secret`, an application-encrypted credential. It also keeps the result of its latest test. See [Connections](#connections). |
| `cfg.Environment` | The three environments: `DEV`, `QA` and `PROD`. No others are allowed. |
| `cfg.ClientDatabase` | A database of the client: either the warehouse of one environment (role `WAREHOUSE`) or the single common Landing database (role `COMMON_LANDING`). |
| `cfg.vTopology` (view) | One row per client and environment, with the server, the warehouse database, the common Landing database and the name of the environment Landing schema (`Landing`). |

Rules enforced by the database:

- A client has one server, and records its server before its databases.
- Each environment of a client has its own warehouse database; no database serves two environments.
- A client has exactly one common Landing database, shared by DEV, QA and PROD, and it is not tied to an environment.
- Database names are unique per server (case-insensitively).
- `Secret` passwords are stored only as application-encrypted bytes. Existing `CredentialRef` values remain as legacy markers until a replacement password is saved; they are never resolved or returned, and require password re-entry.
- The authentication methods of a connection depend on its database engine, and a `Secret` connection records its login name. See [Connections](#connections).

## Adding a client

Use the procedures: they return errors that name the offending value. The tables also carry constraints, so direct inserts are checked too.

```sql
EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme Corporation';
EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';

EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Landing',  @DatabaseRole = 'COMMON_LANDING';
EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV',  @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_QA',   @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';
EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_PROD', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'PROD';

EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM',
     @ServerName = N'crm-sql01', @DatabaseName = N'CRM',
     @AuthenticationMethod = 'Integrated';

EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'Shop',
     @DatabaseEngine = 'PostgreSQL', @ServerName = N'shop-pg01', @Port = 5432, @DatabaseName = N'shop',
     @AuthenticationMethod = 'ManagedIdentity';
```

`cfg.AddClient`, `cfg.AddConnection` and `cfg.AddDatabase` return the identifier of the row they created (`@ClientId`, `@ConnectionId` and `@DatabaseId`, all `OUTPUT`). The other procedures take that identifier when they change or remove the record.

The web application encrypts `Secret` passwords before storing them. Direct SQL callers may supply an already-encrypted `@CredentialCiphertext`, but must never pass a plaintext password. Use the web connection forms to save or replace a `Secret` password.

## Changing a client

The update procedures apply the same rules as the add procedures.

| Procedure | Arguments | What it changes |
| --- | --- | --- |
| `cfg.UpdateClient` | `@ClientId`, `@ClientCode`, `@DisplayName` | The code and display name of a client. The client keeps its identifier. |
| `cfg.UpdateServer` | `@ClientId`, `@ServerName` | The name of the client's server. The connections of the same client move to the new name in the same transaction, so they never disagree, and the moved connections become untested. |
| `cfg.UpdateDatabase` | `@DatabaseId`, `@DatabaseName`, `@DatabaseRole`, `@EnvironmentCode` | The name, role and environment of a recorded database. |
| `cfg.UpdateConnection` | `@ConnectionId`, `@ConnectionName`, `@ServerName`, `@DatabaseName`, `@AuthenticationMethod`, `@CredentialCiphertext`, `@DatabaseEngine`, `@Port`, `@LoginName`, `@RequiresEncryption`, `@AllowUntrustedCertificate` | Every field of a recorded connection. An optional argument left out takes its default, as in `cfg.AddConnection`; an existing encrypted credential is preserved when no replacement is supplied. A legacy reference requires a replacement encrypted credential. Changing a value used to reach the database clears the latest test result. |
| `cfg.UpdateEnvironment` | `@EnvironmentCode`, `@EnvironmentName`, `@SortOrder` | The display name and sort order of `DEV`, `QA` or `PROD`. The code never changes, and no environment can be added or removed. |

```sql
DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');
DECLARE @DatabaseId INT = (SELECT [DatabaseId] FROM cfg.ClientDatabase WHERE [DatabaseName] = N'Acme_DWH_QA');
DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ClientId] = @ClientId AND [ConnectionName] = N'CRM');

EXEC cfg.UpdateClient @ClientId = @ClientId, @ClientCode = 'ACME', @DisplayName = N'Acme Corporation (Italy)';
EXEC cfg.UpdateServer @ClientId = @ClientId, @ServerName = N'acme-sql02';
EXEC cfg.UpdateDatabase @DatabaseId = @DatabaseId, @DatabaseName = N'Acme_DWH_QA', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';
EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM',
     @ServerName = N'acme-sql02', @DatabaseName = N'CRM',
     @AuthenticationMethod = 'Integrated';
EXEC cfg.UpdateEnvironment @EnvironmentCode = 'QA', @EnvironmentName = N'Quality Assurance', @SortOrder = 2;
```

## Connections

A connection describes how to reach one database. Recording it never connects to anything: a connection can be recorded for a database that does not exist yet. The web application can test it (see [web-application.md](web-application.md)); the test only reads from the target.

| Column | Values | Default |
| --- | --- | --- |
| `DatabaseEngine` | `SQL Server` or `PostgreSQL`, spelled as in `meta.Source.SourceType`. | `SQL Server` |
| `ServerName` | Host name or address of the server. Not blank. | |
| `Port` | 1 to 65535, or `NULL` for the engine's default port: 1433 for SQL Server, 5432 for PostgreSQL. | `NULL` |
| `DatabaseName` | The database to open, or `NULL` for the engine's default: the login's default database on SQL Server, `postgres` on PostgreSQL. | `NULL` |
| `AuthenticationMethod` | See the table below. | |
| `LoginName` | The user name for `Secret` authentication. Required and not blank for `Secret`, and must be `NULL` for the other methods. A login name is not a secret. | `NULL` |
| `CredentialCiphertext` | Application-encrypted password for `Secret`; never plaintext. The value is not returned by the API. | `NULL` |
| `CredentialRef` | Legacy marker only for existing `Secret` rows. It is not resolved or returned and is cleared when an encrypted replacement is saved. | `NULL` |
| `RequiresEncryption` | `1` to encrypt the connection (SQL Server `encrypt`, PostgreSQL `ssl`). | `1` |
| `AllowUntrustedCertificate` | `1` to accept the server certificate without validating it, for example a self-signed one (SQL Server `trustServerCertificate`, PostgreSQL `rejectUnauthorized = false`). | `0` |

Authentication methods allowed by engine:

| Method | SQL Server | PostgreSQL | Meaning |
| --- | --- | --- | --- |
| `Secret` | yes | yes | Login name and password. The application stores the password only as authenticated ciphertext. |
| `Integrated` | yes | no | Windows authentication. The web application tests it through NTLM with a domain account typed for the test. |
| `ManagedIdentity` | yes | yes | An Azure managed identity. Recordable, but not testable yet. |

### Latest test result

Each connection keeps the result of its latest test, and only the latest:

| Column | Meaning |
| --- | --- |
| `LastTestedTs` | When the test ran, in UTC. `NULL` means the connection is untested. |
| `LastTestStatus` | `Succeeded` or `Failed`. |
| `LastTestFailureCategory` | For a failed test only: `Unreachable`, `LoginFailed`, `DatabaseNotFound`, `Timeout`, `Encryption`, `UnsupportedAuthentication` or `Other`. |
| `LastTestMessage` | The server version on success, or a short message without secrets on failure. |

A new connection is untested. The result is cleared, and the connection becomes untested again, when any value used to reach the database changes through `cfg.UpdateConnection`: the engine, server, port, database, authentication method, login name, encrypted credential or either encryption option. The comparison is case-sensitive. Renaming the connection alone keeps the result. `cfg.UpdateServer` clears it on the connections it moves to the new server name.

### Validating and recording tests

| Procedure | Arguments | What it does |
| --- | --- | --- |
| `cfg.ValidateConnection` | The arguments of `cfg.AddConnection`, without `@ConnectionId` | Checks the values under exactly the rules of `cfg.AddConnection` and raises the same error, but records nothing: it runs `AddConnection` in a transaction (or a savepoint inside the caller's transaction) that is always rolled back. Used before testing values that have not been saved. |
| `cfg.RecordConnectionTest` | `@ConnectionId`, `@Succeeded`, `@FailureCategory`, `@Message`, optional `@TestedTs` | Replaces the latest test result. `@TestedTs` defaults to the current UTC time. A failed test needs a known category and a successful one has none. |

```sql
EXEC cfg.ValidateConnection @ClientCode = 'ACME', @ConnectionName = N'Shop reporting',
     @DatabaseEngine = 'PostgreSQL', @ServerName = N'shop-pg01', @DatabaseName = N'shop_reporting',
     @AuthenticationMethod = 'Integrated';
-- Msg 51028: Authentication method 'Integrated' is not allowed for database engine 'PostgreSQL'. Use Secret or ManagedIdentity.

DECLARE @ShopId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ConnectionName] = N'Shop');
EXEC cfg.RecordConnectionTest @ConnectionId = @ShopId, @Succeeded = 0,
     @FailureCategory = 'LoginFailed', @Message = N'The server refused the login for user ''shop_reader''.';
```

### Upgrading databases recorded before these columns

The deployment adds the new columns with their defaults, so existing connections become SQL Server connections with encryption on, no port and no test result. Existing `Secret` connections had no login name, which the new rule requires: the post-deployment script sets it to the **connection name** as a placeholder and prints how many rows it filled:

```
Post-deployment: 2 Secret connection(s) had no login name; it was set to the connection name. Review and correct them.
```

Review those connections and put the real login name in place, on the edit page or with `cfg.UpdateConnection`.

## Removing records

| Procedure | Arguments | What it removes |
| --- | --- | --- |
| `cfg.DeleteDatabase` | `@DatabaseId` | A recorded database. Nothing references a database, so it can always be removed. |
| `cfg.DeleteConnection` | `@ConnectionId` | A recorded connection, while no source uses it; otherwise the error names the sources. |
| `cfg.DeleteServer` | `@ClientId` | The server of a client, while the client has no databases or connections; otherwise the error names them. |
| `cfg.DeleteClient` | `@ClientId` | A client, while it has no server, databases, connections or sources; otherwise the error names them. |

Remove in that order: sources first (in `meta`), then connections and databases, then the server, then the client.

```sql
DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

DECLARE @ConnectionId INT = (SELECT MIN([ConnectionId]) FROM cfg.Connection WHERE [ClientId] = @ClientId);
WHILE @ConnectionId IS NOT NULL
BEGIN
    EXEC cfg.DeleteConnection @ConnectionId = @ConnectionId;
    SET @ConnectionId = (SELECT MIN([ConnectionId]) FROM cfg.Connection WHERE [ClientId] = @ClientId);
END;

DECLARE @DatabaseId INT = (SELECT MIN([DatabaseId]) FROM cfg.ClientDatabase WHERE [ClientId] = @ClientId);
WHILE @DatabaseId IS NOT NULL
BEGIN
    EXEC cfg.DeleteDatabase @DatabaseId = @DatabaseId;
    SET @DatabaseId = (SELECT MIN([DatabaseId]) FROM cfg.ClientDatabase WHERE [ClientId] = @ClientId);
END;

EXEC cfg.DeleteServer @ClientId = @ClientId;
EXEC cfg.DeleteClient @ClientId = @ClientId;
```

## Error numbers

The `cfg` procedures raise two blocks of errors.

`51xxx`: a value or a proposed change is refused; the message names the offending value or record.

| Number | Meaning |
| --- | --- |
| `51001` | A client already has this code (any letter case). |
| `51002` | The client code is blank or malformed. |
| `51003` | The display name of a client is blank. |
| `51010` | `AddServer`: the client does not exist. |
| `51011` | The client already has a server. |
| `51012` | The server name is already recorded for another client. |
| `51013` | The server name is blank. |
| `51020` | `AddConnection`: the client does not exist. |
| `51021` | The client already has a connection with this name. |
| `51023` | A `Secret` connection lacks an encrypted credential, or a non-Secret connection has one. A legacy reference must be replaced before saving. |
| `51024` | The server name of a connection is blank. |
| `51025` | The authentication method is unknown. |
| `51026` | The connection name is blank. |
| `51027` | The database engine is not supported (only `SQL Server` and `PostgreSQL`). |
| `51028` | The authentication method is not allowed for the database engine (`Integrated` on PostgreSQL). |
| `51029` | The port is not a number from 1 to 65535. |
| `51030` | `AddDatabase`: the client does not exist. |
| `51031` | The client has no server recorded yet. |
| `51032` | The database role is unknown. |
| `51033` | The environment code is unknown (only `DEV`, `QA` and `PROD` are allowed). |
| `51034` | A common Landing database was given an environment. |
| `51035` | The environment already has a warehouse database. |
| `51036` | The client already has a common Landing database. |
| `51037` | The database name is already recorded for the client, for another role or environment. |
| `51038` | The database name is blank. |
| `51050` | The environment name is blank. |
| `51051` | The sort order is already used by another environment. |
| `51052` | The sort order is missing. |
| `51060` | The client cannot be removed: it still has a server, databases, connections or sources. |
| `51061` | The server cannot be removed: the client still has databases or connections. |
| `51062` | The connection cannot be removed: sources still use it. |
| `51080` | A `Secret` connection has no login name or a blank one, or another method was given a login name. |
| `51083` | `RecordConnectionTest`: the test result is not valid (a failure without a known category, or a success with one). |

`51081` and `51082` are not raised by the database: the web backend uses them for test credentials (see [web-application.md](web-application.md)).

`519xx`: the record to change or remove does not exist.

| Number | Meaning |
| --- | --- |
| `51901` | No client with this identifier. |
| `51902` | No server for this client. |
| `51903` | No database with this identifier. |
| `51904` | No connection with this identifier. |
| `51905` | The environment code is not `DEV`, `QA` or `PROD`. |

## Checking the result

```sql
SELECT [ClientCode], [EnvironmentCode], [ServerName], [WarehouseDatabase], [CommonLandingDatabase]
FROM cfg.vTopology
WHERE [ClientCode] = 'ACME'
ORDER BY [EnvironmentCode];
```

A database that has not been recorded yet shows as `NULL`, so an incomplete client is easy to spot.

## Naming of the databases

The names of the warehouse and common Landing databases are recorded as data, not derived: use the convention each client already has, or one of your own (for example `<Client>_Landing` and `<Client>_DWH_<ENV>`, as above). The only fixed name is the `Landing` schema inside each environment's warehouse database.
