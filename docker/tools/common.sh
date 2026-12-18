#!/usr/bin/env bash
# Shared by deploy.sh and run-tests.sh.

log() { echo "[$(basename "$0" .sh)] $*"; }

# Copies a project from the read-only repository mount (/src) into /work without build output,
# so building never writes into the host's working tree.
copy_project() {
    local project="$1"
    rm -rf "/work/$project"
    mkdir -p "/work/$project"
    cp -r "/src/$project/." "/work/$project/"
    find "/work/$project" -type d \( -name bin -o -name obj \) -prune -exec rm -rf {} +
}

# Waits until the server accepts the SA login. A healthy server can restart once during its first start.
wait_for_login() {
    local server="$1" attempt
    for attempt in $(seq 1 30); do
        if sqlcmd -S "$server" -U sa -P "$MSSQL_SA_PASSWORD" -C -b -Q "SELECT 1" > /dev/null 2>&1; then
            return 0
        fi
        log "waiting for $server to accept logins ($attempt/30)"
        sleep 2
    done
    log "ERROR: $server did not accept the sa login within 60 seconds"
    return 1
}
