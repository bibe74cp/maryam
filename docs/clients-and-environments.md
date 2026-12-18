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
