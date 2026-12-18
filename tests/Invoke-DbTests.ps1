<#
.SYNOPSIS
    Builds the Maryam SQL projects, deploys them to a disposable SQL Server and runs their tSQLt tests.

.DESCRIPTION
    For each target the script: builds the SQL project, creates a fresh test database from the dacpac,
    installs tSQLt, loads the test files from tests/<target>/*.sql, runs every test and drops the database.

    By default it uses a dedicated LocalDB instance named MaryamTests (created on first use), because tSQLt
    needs instance-level changes (CLR enabled) that must not touch a real server. Use -Server to target
    another disposable instance with Windows authentication.

.PARAMETER Target
    maryam-db, warehouse-core or all.

.PARAMETER Server
    SQL Server to use instead of the LocalDB instance, for example "localhost" or "np:\\.\pipe\...".

.PARAMETER SqlUser
    Use SQL authentication with this login (with -Server) instead of Windows authentication. The password is given
    with -SqlPassword or, when that is left out, taken from the MSSQL_SA_PASSWORD environment variable. The Docker
    test container uses this to run the same suite.

.PARAMETER SqlPassword
    Password for -SqlUser.

.PARAMETER Keep
    Do not drop the test databases at the end, to inspect them.

.PARAMETER SkipBuild
    Reuse the dacpac from the last build.

.EXAMPLE
    ./tests/Invoke-DbTests.ps1 -Target maryam-db
#>
[CmdletBinding()]
param(
    [ValidateSet('maryam-db', 'warehouse-core', 'all')]
    [string] $Target = 'all',
    [string] $Server,
    [string] $SqlUser,
    [string] $SqlPassword,
    [string] $LocalDbInstance = 'MaryamTests',
    [switch] $Keep,
    [switch] $SkipBuild
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot

$targets = @{
    'maryam-db'      = @{ Project = 'core/maryam-db';      Dacpac = 'Maryam.Database.dacpac';      Database = 'Maryam_Test' }
    'warehouse-core' = @{ Project = 'core/warehouse-core'; Dacpac = 'Maryam.WarehouseCore.dacpac'; Database = 'MaryamWarehouse_Test' }
}

function Assert-Tool([string] $Name) {
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) { throw "'$Name' was not found on PATH." }
}

function Invoke-Native {
    param([string] $Command, [string[]] $Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Command failed with exit code $LASTEXITCODE." }
}

function Resolve-Server {
    if ($Server) { return $Server }

    Assert-Tool 'sqllocaldb'
    $existing = & sqllocaldb info
    if ($existing -notcontains $LocalDbInstance) { Invoke-Native sqllocaldb @('create', $LocalDbInstance) | Out-Null }
    Invoke-Native sqllocaldb @('start', $LocalDbInstance) | Out-Null
    $pipe = (& sqllocaldb info $LocalDbInstance | Where-Object { $_ -like 'Instance pipe name:*' }) -replace '^Instance pipe name:\s*', ''
    if (-not $pipe) { throw "Could not find the pipe name of LocalDB instance '$LocalDbInstance'." }
    return $pipe
}

# Authentication arguments for sqlcmd: Windows authentication unless -SqlUser is given.
function Get-SqlcmdAuthArguments {
    if ($SqlUser) { return @('-U', $SqlUser, '-P', $script:sqlPassword) }
    return @('-E')
}

# Arguments for "sqlpackage /Action:Publish" to a database that is created when missing.
function Get-PublishArguments([string] $DacpacPath, [string] $Database) {
    $arguments = @('/Action:Publish', "/SourceFile:$DacpacPath", '/p:CreateNewDatabase=True', '/Quiet:True')
    if ($SqlUser) {
        # Separate parameters instead of a connection string, so a password with special characters needs no quoting.
        return $arguments + @("/TargetServerName:$script:serverName", "/TargetDatabaseName:$Database", "/TargetUser:$SqlUser", "/TargetPassword:$script:sqlPassword", '/TargetTrustServerCertificate:True')
    }
    $connection = "Server=$script:serverName;Database=$Database;Integrated Security=true;TrustServerCertificate=true"
    return $arguments + @("/TargetConnectionString:$connection")
}

function Invoke-Sql {
    param([string] $Database = 'master', [string] $Query, [string] $File)
    $arguments = @('-S', $script:serverName) + (Get-SqlcmdAuthArguments) + @('-C', '-b', '-I', '-d', $Database)
    if ($File) { $arguments += @('-i', $File) } else { $arguments += @('-Q', $Query) }
    Invoke-Native sqlcmd $arguments
}

# Lists the objects of the warehouse core (schemas core and log) of a database, one fact per line.
function Get-CoreFingerprint([string] $Database) {
    $authentication = @(Get-SqlcmdAuthArguments)
    $output = & sqlcmd -S $script:serverName @authentication -C -b -I -d $Database -h -1 -W -i (Join-Path $PSScriptRoot 'support/Fingerprint.sql')
    if ($LASTEXITCODE -ne 0) { throw "sqlcmd failed with exit code $LASTEXITCODE." }
    return @($output | Where-Object { $_ })
}

# The same dacpac is deployed into every client warehouse: deploy it twice, give each database a different
# identity and check that the objects of the warehouse core are identical in both.
function Test-WarehouseCoreParity([string] $DacpacPath) {
    $databases = @{ 'MaryamWarehouse_Test_A' = @('ACME', 'DEV'); 'MaryamWarehouse_Test_B' = @('GLOBEX', 'PROD') }
    try {
        foreach ($database in $databases.Keys) {
            Invoke-Sql -Query "IF DB_ID(N'$database') IS NOT NULL BEGIN ALTER DATABASE [$database] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$database]; END"
            Invoke-Native sqlpackage (Get-PublishArguments -DacpacPath $DacpacPath -Database $database)
            $client, $environment = $databases[$database]
            Invoke-Sql -Database $database -Query "EXEC core.SetWarehouseIdentity @ClientCode = '$client', @EnvironmentCode = '$environment';"
        }

        $a = Get-CoreFingerprint 'MaryamWarehouse_Test_A'
        $b = Get-CoreFingerprint 'MaryamWarehouse_Test_B'
        if ($a.Count -lt 20) { throw "Parity check found only $($a.Count) facts; the fingerprint query is not seeing the warehouse core." }
        $differences = Compare-Object $a $b
        if ($differences) {
            $differences | ForEach-Object { Write-Host "  $($_.SideIndicator) $($_.InputObject)" }
            throw 'The warehouse core differs between two deployed warehouses.'
        }
        Write-Host "Parity: the warehouse core is identical in both warehouses ($($a.Count) facts compared)." -ForegroundColor Green
    }
    finally {
        if (-not $Keep) {
            foreach ($database in $databases.Keys) {
                Invoke-Sql -Query "IF DB_ID(N'$database') IS NOT NULL BEGIN ALTER DATABASE [$database] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$database]; END"
            }
        }
    }
}

Assert-Tool 'dotnet'
Assert-Tool 'sqlcmd'
Assert-Tool 'sqlpackage'

if ($SqlUser) {
    if (-not $Server) { throw '-SqlUser needs -Server: SQL authentication is not available on the LocalDB instance.' }
    $script:sqlPassword = if ($SqlPassword) { $SqlPassword } else { $env:MSSQL_SA_PASSWORD }
    if (-not $script:sqlPassword) { throw '-SqlUser needs a password: give -SqlPassword or set MSSQL_SA_PASSWORD.' }
}

$script:serverName = Resolve-Server
Write-Host "Using SQL Server: $script:serverName"

# tSQLt needs CLR enabled at instance level (see tests/tsqlt/README.md).
Invoke-Sql -File (Join-Path $PSScriptRoot 'tsqlt/PrepareServer.sql')

$selected = if ($Target -eq 'all') { $targets.Keys | Sort-Object } else { @($Target) }
$failed = @()

foreach ($name in $selected) {
    $t = $targets[$name]
    $database = $t.Database
    Write-Host "`n=== $name ===" -ForegroundColor Cyan

    if (-not $SkipBuild) {
        Invoke-Native dotnet @('build', (Join-Path $repo $t.Project), '--nologo', '-v', 'q')
    }
    $dacpac = Get-ChildItem (Join-Path $repo $t.Project) -Recurse -Filter $t.Dacpac |
        Where-Object { $_.FullName -match '[\\/]bin[\\/]' } | Select-Object -First 1
    if (-not $dacpac) { throw "Dacpac $($t.Dacpac) not found. Build the project first." }

    try {
        Invoke-Sql -Query "IF DB_ID(N'$database') IS NOT NULL BEGIN ALTER DATABASE [$database] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$database]; END"

        Invoke-Native sqlpackage (Get-PublishArguments -DacpacPath $dacpac.FullName -Database $database)

        Invoke-Sql -Database $database -File (Join-Path $PSScriptRoot 'tsqlt/tSQLt.class.sql')

        foreach ($file in Get-ChildItem (Join-Path $PSScriptRoot $name) -Filter '*.sql' | Sort-Object Name) {
            Write-Host "Loading $($file.Name)"
            Invoke-Sql -Database $database -File $file.FullName
        }

        # RunAll raises an error when any test fails, which makes sqlcmd exit with a non-zero code.
        try { Invoke-Sql -Database $database -Query 'EXEC tSQLt.RunAll;' }
        catch { $failed += $name; Write-Host "Tests FAILED for $name" -ForegroundColor Red }

        if ($name -eq 'warehouse-core') {
            try { Test-WarehouseCoreParity -DacpacPath $dacpac.FullName }
            catch { $failed += "$name (parity)"; Write-Host $_.Exception.Message -ForegroundColor Red }
        }
    }
    finally {
        if (-not $Keep) {
            Invoke-Sql -Query "IF DB_ID(N'$database') IS NOT NULL BEGIN ALTER DATABASE [$database] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$database]; END"
        }
    }
}

if ($failed.Count -gt 0) { throw "Tests failed for: $($failed -join ', ')" }
Write-Host "`nAll tests passed." -ForegroundColor Green
