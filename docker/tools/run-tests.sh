#!/usr/bin/env bash
# Builds both SQL projects and runs the tSQLt suite on the disposable test SQL Server, using the same script
# as the LocalDB run. Exits non-zero when any test fails; the report names the failing tests.
set -euo pipefail
source /usr/local/bin/common.sh

: "${MSSQL_SA_PASSWORD:?MSSQL_SA_PASSWORD must be set}"
SERVER="${MSSQL_SERVER:-sqlserver-test}"
TARGET="${TEST_TARGET:-all}"

wait_for_login "$SERVER"

log "copying the projects and the tests from the repository"
copy_project core/maryam-db
copy_project core/warehouse-core
copy_project tests

log "running the tests ($TARGET) on $SERVER"
cd /work/tests
exec pwsh -NoProfile -File ./Invoke-DbTests.ps1 -Target "$TARGET" -Server "$SERVER" -SqlUser sa
