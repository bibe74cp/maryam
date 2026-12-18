# tSQLt

Vendored copy of [tSQLt](https://tsqlt.org) V1.0.8083.3529 (Apache License 2.0, see `License.txt`), the unit test framework for T-SQL used by the Maryam database tests.

- `tSQLt.class.sql` installs the framework into a database.
- `PrepareServer.sql` enables CLR on the SQL Server instance, which tSQLt needs. It changes instance-level settings, so run it only on a disposable instance; `Invoke-DbTests.ps1` does this on a dedicated LocalDB instance.

Download: https://tsqlt.org/download/tsqlt/ (zip SHA-256 `af841f357dd9189f8b197c34c5014fe0dbabd3be34b024ed46967dafe13d4f50`).
