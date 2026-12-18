# Tasks

## 1. Scaffolding

- [x] 1.1 Create the repository layout (`core/maryam-db`, `core/warehouse-core`, `tests/`, `docs/`) and verify the folders and project files are present
- [x] 1.2 Add the two SDK-style SQL database projects (`Microsoft.Build.Sql`) with empty `cfg`, `meta` and `log` schemas as appropriate, and verify each builds to a dacpac
- [x] 1.3 Set up the tSQLt test harness against a disposable SQL Server instance with a script that creates, deploys and tears down a test database, and verify an empty sample test passes

## 2. Maryam database: clients, servers, connections and environments

- [x] 2.1 Add the `cfg.Client` table with a unique, SQL-safe identifier constraint and a display name; verify tests for adding a client, a duplicate identifier and an invalid identifier
- [x] 2.2 Add the server table with exactly one server per client and no server shared between clients; verify tests for a client without a server and for a server shared by two clients
- [x] 2.3 Add the connection table (server, database, authentication method, credential reference) with a check that rejects secret values; verify tests for a valid connection and for a password supplied in place of a reference
- [x] 2.4 Add the database and environment tables: environments limited to DEV, QA and PROD, one distinct warehouse database per environment, exactly one common Landing database per client and unique database names per server; verify tests for each rule and for a rejected unknown environment
- [x] 2.5 Add a view that resolves the topology of a client (its three environments, their warehouse databases and the common Landing) and verify a test with a sample client
- [x] 2.6 Verify that recording a server, database or connection requires no connection to the client's server, by running the tests with no other server available
- [x] 2.7 Document the configuration tables and how to add a client in `docs/clients-and-environments.md` and verify the example statements run as written

## 3. Maryam database: warehouse metadata

- [x] 3.1 Add the source table with a closed list of source types (SQL Server, PostgreSQL, MongoDB, Azure, Salesforce), a name unique per client and a reference to a connection; verify tests for a valid source, an unsupported type and a duplicate name
- [x] 3.2 Add the source-table table (schema and name) with a foreign key to its source and a required Landing scope of `COMMON` or `ENVIRONMENT`; verify tests for a table under an undefined source and for a missing scope
- [x] 3.3 Add the column table (name, data type, nullability, position, key flag) with a unique name per table; verify tests for valid columns and a duplicate column
- [x] 3.4 Make the metadata tables system-versioned and record the user who made each change; verify a test that changing a column data type keeps the previous definition with the time and the user
- [x] 3.5 Add procedures to create and update sources, tables and columns that enforce the rules and return errors naming the offending value; verify tests for a valid call and for an invalid call that changes nothing
- [x] 3.6 Add the function that resolves the Landing location (database, schema, table) of a table for an environment, including a length check; verify tests for `CRM.dbo_Customers` in the common Landing, for `Landing.CRM_dbo_Orders` in QA, and for a name that is too long
- [x] 3.7 Verify metadata isolation by describing a source with the same name for two clients and checking that each client holds its own definition
- [x] 3.8 Document the metadata model, the Landing rules and the procedures in `docs/warehouse-metadata.md` and verify the example calls run as written

## 4. Warehouse core: identity and logging

- [x] 4.1 Add the single-row warehouse identity table (client identifier and environment restricted to DEV, QA and PROD); verify tests that a second row and an unknown environment are rejected
- [x] 4.2 Add the execution log table and the procedures to start and complete an execution (success or failure), tagging the client and environment from the identity table; verify tests for a successful and a failed execution
- [x] 4.3 Add the step log table and procedures, linked to the execution, with row counts; verify a test with three steps keeps their order and execution link
- [x] 4.4 Add the error log table and a procedure that records an error against its step and execution and re-throws the original error; verify a test that the error is recorded and still reaches the caller
- [x] 4.5 Deploy the warehouse core dacpac to two test databases and verify that the logging objects are identical in both
- [x] 4.6 Document the logging objects and how to use them in `docs/core-logging.md` and verify the example calls run as written

## 5. Integration

- [x] 5.1 Run `openspec validate define-client-dwh-foundation` and verify it passes
- [x] 5.2 Build both SQL projects and run the full test suite from a clean checkout, and verify everything passes
- [x] 5.3 Update the README with the repository layout and a pointer to the docs, and verify the links resolve
