#!/usr/bin/env bash
# Builds core/maryam-db from the repository mount and publishes it to the development SQL Server.
# Incremental: only the differences are applied, and a change that would lose data is refused.
# Exits non-zero, with the cause in the log, when anything fails.
# SQLPACKAGE_ARGS can add extra sqlpackage arguments, for example /DiagnosticsLevel:Verbose.
set -euo pipefail
source /usr/local/bin/common.sh

: "${MSSQL_SA_PASSWORD:?MSSQL_SA_PASSWORD must be set}"
: "${MARYAM_APP_USER:?MARYAM_APP_USER must be set}"
: "${MARYAM_APP_PASSWORD:?MARYAM_APP_PASSWORD must be set}"
SERVER="${MSSQL_SERVER:-sqlserver}"
DATABASE="${MSSQL_DATABASE:-Maryam}"

wait_for_login "$SERVER"

log "building core/maryam-db"
copy_project core/maryam-db
dotnet build /work/core/maryam-db -c Release --nologo -v q

DACPAC=$(find /work/core/maryam-db -name 'Maryam.Database.dacpac' -path '*Release*' | head -n 1)
[ -n "$DACPAC" ] || { log "ERROR: Maryam.Database.dacpac was not produced by the build"; exit 1; }

# The first publish to a new SQL Server can take several minutes on a busy machine: do not give up early.
log "publishing to $SERVER, database $DATABASE"
# shellcheck disable=SC2086  # SQLPACKAGE_ARGS is meant to split into separate arguments
sqlpackage /Action:Publish \
    /SourceFile:"$DACPAC" \
    /TargetServerName:"$SERVER" \
    /TargetDatabaseName:"$DATABASE" \
    /TargetUser:sa \
    /TargetPassword:"$MSSQL_SA_PASSWORD" \
    /TargetTrustServerCertificate:True \
    /p:BlockOnPossibleDataLoss=True \
    /p:DropObjectsNotInSource=False \
    /TargetTimeout:1800 \
    /p:CommandTimeout=1800 \
    ${SQLPACKAGE_ARGS:-}

log "provisioning the application user $MARYAM_APP_USER"
sqlcmd -S "$SERVER" -U sa -P "$MSSQL_SA_PASSWORD" -C -b \
    -v AppUser="$MARYAM_APP_USER" AppPassword="$MARYAM_APP_PASSWORD" DatabaseName="$DATABASE" \
    -i /usr/local/bin/provision-app-user.sql

log "done: database $DATABASE is deployed"
