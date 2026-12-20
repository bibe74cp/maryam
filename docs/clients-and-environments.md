# Clients, servers and environments

All of this configuration lives in the `cfg` schema of the Maryam database. Nothing is stored in files. Recording a client, server, database or connection only changes the Maryam database: nothing is created on the client's server.

## Model

| Table | What it holds |
| --- | --- |
| `cfg.Client` | A client: a unique code (letters, digits and underscore, starting with a letter or underscore, up to 30 characters) and a display name. |
| `cfg.Server` | The one server on which the client's databases are deployed. A server cannot be shared between clients. |
| `cfg.Connection` | A way to reach a database of the client (warehouse or source): server, database, authentication method (`Integrated`, `ManagedIdentity` or `Secret`) and, for `Secret`, a credential **reference**. |
| `cfg.Environment` | The three environments: `DEV`, `QA` and `PROD`. No others are allowed. |
| `cfg.ClientDatabase` | A database of the client: either the warehouse of one environment (role `WAREHOUSE`) or the single common Landing database (role `COMMON_LANDING`). |
| `cfg.vTopology` (view) | One row per client and environment, with the server, the warehouse database, the common Landing database and the name of the environment Landing schema (`Landing`). |

Rules enforced by the database:

- A client has one server, and records its server before its databases.
- Each environment of a client has its own warehouse database; no database serves two environments.
- A client has exactly one common Landing database, shared by DEV, QA and PROD, and it is not tied to an environment.
- Database names are unique per server (case-insensitively).
- Connections never hold secrets. A credential reference looks like `keyvault://vault-name/secret-name` (a scheme, `://` and a path, with no spaces); a password is rejected.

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
     @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://acme-kv/crm-login';
```

`cfg.AddClient`, `cfg.AddConnection` and `cfg.AddDatabase` return the identifier of the row they created (`@ClientId`, `@ConnectionId` and `@DatabaseId`, all `OUTPUT`). The other procedures take that identifier when they change or remove the record.

## Changing a client

The update procedures apply the same rules as the add procedures.

| Procedure | Arguments | What it changes |
| --- | --- | --- |
| `cfg.UpdateClient` | `@ClientId`, `@ClientCode`, `@DisplayName` | The code and display name of a client. The client keeps its identifier. |
| `cfg.UpdateServer` | `@ClientId`, `@ServerName` | The name of the client's server. The connections of the same client move to the new name in the same transaction, so they never disagree. |
| `cfg.UpdateDatabase` | `@DatabaseId`, `@DatabaseName`, `@DatabaseRole`, `@EnvironmentCode` | The name, role and environment of a recorded database. |
| `cfg.UpdateConnection` | `@ConnectionId`, `@ConnectionName`, `@ServerName`, `@DatabaseName`, `@AuthenticationMethod`, `@CredentialRef` | Every field of a recorded connection. |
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
     @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://acme-kv/crm-login';
EXEC cfg.UpdateEnvironment @EnvironmentCode = 'QA', @EnvironmentName = N'Quality Assurance', @SortOrder = 2;
```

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

DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM cfg.Connection WHERE [ClientId] = @ClientId AND [ConnectionName] = N'CRM');
EXEC cfg.DeleteConnection @ConnectionId = @ConnectionId;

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
| `51022` | The credential reference is not a reference such as `keyvault://vault/secret`; a secret value is rejected and never echoed. |
| `51023` | A connection has a credential reference when it must not, or lacks one when its method is `Secret`. |
| `51024` | The server name of a connection is blank. |
| `51025` | The authentication method is unknown. |
| `51026` | The connection name is blank. |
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
