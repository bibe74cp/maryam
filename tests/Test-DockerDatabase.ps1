<#
.SYNOPSIS
    Verifies the behaviour of docker-compose.yml end to end, on throwaway stacks.

.DESCRIPTION
    Runs the scenarios of the database-container spec against a stack of its own: its own Compose project name,
    port, settings file and password, so it never touches a running development database. It starts and stops
    containers, builds the tools image (shared by name with the development stack) and can take several minutes
    for the first deployment.

    The SQL Server licence is not accepted by this script: the answer is read from the ACCEPT_EULA environment
    variable or from your .env file, and the script stops when it is not Y.

.PARAMETER Only
    Run only the checks whose name contains one of these words, for example -Only 'port', 'persist'.

.PARAMETER KeepStack
    Leave the throwaway stack running at the end, to inspect it. It is project "maryam-verify".

.EXAMPLE
    ./tests/Test-DockerDatabase.ps1
#>
[CmdletBinding()]
param(
    [string[]] $Only,
    [switch] $KeepStack,
    [int] $TimeoutMinutes = 20
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$project = 'maryam-verify'
$workDir = Join-Path ([IO.Path]::GetTempPath()) "maryam-verify-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
New-Item -ItemType Directory -Path $workDir | Out-Null

# ---- settings -------------------------------------------------------------------------------------------------

function Get-EulaAnswer {
    if ($env:ACCEPT_EULA) { return $env:ACCEPT_EULA }
    $file = Join-Path $repo '.env'
    if (Test-Path $file) {
        $line = Get-Content $file | Where-Object { $_ -match '^\s*ACCEPT_EULA\s*=' } | Select-Object -First 1
        if ($line) { return ($line -replace '^\s*ACCEPT_EULA\s*=\s*', '').Trim() }
    }
    return ''
}

$eula = Get-EulaAnswer
if ($eula.ToUpperInvariant() -notin 'Y', 'YES') {
    throw 'Read the SQL Server licence and accept it first: set ACCEPT_EULA=Y in .env (or in the environment). This script does not accept it for you.'
}

# Settings given in the environment would override the settings files this script writes: drop them.
foreach ($name in 'ACCEPT_EULA', 'MSSQL_SA_PASSWORD', 'MARYAM_APP_USER', 'MARYAM_APP_PASSWORD', 'MSSQL_PORT', 'MSSQL_DATABASE', 'TEST_TARGET') {
    Remove-Item "Env:$name" -ErrorAction SilentlyContinue
}

function Get-FreePort {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $port = $listener.LocalEndpoint.Port
    $listener.Stop()
    return $port
}

$password = 'Verif1cation!' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$appPassword = 'AppVerif1cation!' + [guid]::NewGuid().ToString('N').Substring(0, 8)
# Compose requires the key even though this script starts only the database services.
$encryptionKey = -join ((1..64) | ForEach-Object { '{0:x}' -f (Get-Random -Maximum 16) })
$port = Get-FreePort
$database = 'Maryam'
$script:settingsCounter = 0

# Writes a settings file and returns its path. A $null value leaves the setting out.
function New-Settings([hashtable] $Values) {
    $script:settingsCounter++
    $path = Join-Path $workDir "settings-$script:settingsCounter.env"
    $lines = $Values.GetEnumerator() | Where-Object { $null -ne $_.Value } | ForEach-Object { "$($_.Key)=$($_.Value)" }
    Set-Content -Path $path -Value $lines
    return $path
}

function Get-Settings([hashtable] $Override = @{}) {
    $values = @{ MSSQL_SA_PASSWORD = $password; MARYAM_APP_PASSWORD = $appPassword; ACCEPT_EULA = $eula; MSSQL_PORT = $port; CONNECTION_CREDENTIAL_ENCRYPTION_KEY = $encryptionKey }
    foreach ($key in $Override.Keys) { $values[$key] = $Override[$key] }
    return New-Settings $values
}

# ---- docker helpers ---------------------------------------------------------------------------------------------

$composeCommand = @(if (Get-Command docker-compose -ErrorAction SilentlyContinue) { 'docker-compose' } else { 'docker'; 'compose' })

# Runs Compose for the throwaway project and returns the exit code and the combined output.
function Invoke-Compose {
    param(
        [string[]] $Arguments,
        [string] $SettingsFile = (Get-Settings),
        [string] $ProjectDirectory = $repo
    )
    $prefix = @($composeCommand | Select-Object -Skip 1)
    $all = $prefix + @('--project-directory', $ProjectDirectory, '-f', (Join-Path $ProjectDirectory 'docker-compose.yml'), '--env-file', $SettingsFile, '-p', $project) + $Arguments
    $output = & $composeCommand[0] @all 2>&1 | Out-String
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
}

function Get-ContainerId([string] $Service) {
    $result = Invoke-Compose -Arguments @('ps', '-a', '-q', $Service)
    return ($result.Output -split "`r?`n" | Where-Object { $_ -match '^[0-9a-f]{12,}$' } | Select-Object -First 1)
}

function Get-ContainerState([string] $Id) {
    if (-not $Id) { return $null }
    $state = (& docker inspect -f '{{.State.Status}}|{{.State.ExitCode}}|{{if .State.Health}}{{.State.Health.Status}}{{end}}' $Id 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $state) { return $null }
    $parts = $state.Trim() -split '\|'
    return [pscustomobject]@{ Status = $parts[0]; ExitCode = [int]$parts[1]; Health = $parts[2] }
}

function Wait-Until([scriptblock] $Condition, [string] $What, [int] $Minutes = $TimeoutMinutes) {
    $deadline = (Get-Date).AddMinutes($Minutes)
    while ((Get-Date) -lt $deadline) {
        $value = & $Condition
        if ($value) { return $value }
        Start-Sleep -Seconds 3
    }
    throw "Timed out after $Minutes minutes waiting for $What."
}

function Wait-Healthy([string] $Service) {
    Wait-Until { $s = Get-ContainerState (Get-ContainerId $Service); if ($s -and $s.Health -eq 'healthy') { $s } } "$Service to be healthy" | Out-Null
}

# Waits for the one-shot deploy container to finish and returns its exit code.
function Wait-Deploy {
    $state = Wait-Until { $s = Get-ContainerState (Get-ContainerId 'deploy'); if ($s -and $s.Status -eq 'exited') { $s } } 'the deploy job to finish'
    return $state.ExitCode
}

# Runs a query in the development SQL Server container and returns the output lines.
function Invoke-Query([string] $Query, [string] $Database = $database, [string] $Service = 'sqlserver') {
    $id = Get-ContainerId $Service
    $lines = & docker exec $id /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P $password -C -b -h -1 -W -d $Database -Q "SET NOCOUNT ON; $Query" 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Query failed: $($lines -join ' ')" }
    return ,@($lines | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
}

$script:stackReady = $false

# Makes sure the development stack is up and deployed (starts it when needed).
function Ensure-Stack {
    if ($script:stackReady) { return }
    # The database and its deployment only: other services of the file (such as the web application) are not
    # part of what this script verifies and would slow it down.
    $up = Invoke-Compose -Arguments @('up', '-d', '--build', 'sqlserver', 'deploy')
    if ($up.ExitCode -ne 0) { throw "docker-compose up -d failed:`n$($up.Output)" }
    $code = Wait-Deploy
    if ($code -ne 0) { throw "The deploy job exited with status $code." }
    $script:stackReady = $true
}

function Reset-Stack {
    $null = Invoke-Compose -Arguments @('down', '-v', '--remove-orphans')
    $script:stackReady = $false
}

function Get-LastDeployLog {
    $log = (& docker logs (Get-ContainerId 'deploy') 2>&1 | Out-String)
    $runs = $log -split '\[deploy\] building'
    return $runs[-1]
}

# A copy of the files the containers use, to change without touching the repository.
function New-ProjectCopy([string] $Name) {
    $target = Join-Path $workDir $Name
    New-Item -ItemType Directory -Path $target | Out-Null
    foreach ($item in 'core', 'tests', 'docker', 'docker-compose.yml') {
        Copy-Item -Path (Join-Path $repo $item) -Destination $target -Recurse
    }
    Get-ChildItem $target -Recurse -Directory -Include bin, obj | Remove-Item -Recurse -Force
    return $target
}

# ---- checks ---------------------------------------------------------------------------------------------------

$results = [System.Collections.Generic.List[object]]::new()

function Test-Case([string] $Name, [scriptblock] $Body) {
    if ($Only -and -not ($Only | Where-Object { $Name -like "*$_*" })) { return }
    Write-Host "`nCHECK $Name" -ForegroundColor Cyan
    try {
        & $Body
        $results.Add([pscustomobject]@{ Name = $Name; Passed = $true; Message = '' })
        Write-Host '  PASS' -ForegroundColor Green
    }
    catch {
        $results.Add([pscustomobject]@{ Name = $Name; Passed = $false; Message = $_.Exception.Message })
        Write-Host "  FAIL: $($_.Exception.Message)" -ForegroundColor Red
    }
}

function Assert-True([bool] $Condition, [string] $Message) { if (-not $Condition) { throw $Message } }

function Get-ProjectContainerCount {
    return @(& docker ps -a -q --filter "label=com.docker.compose.project=$project").Count
}

try {
    Write-Host "Throwaway stack: project $project, port $port, work directory $workDir"
    $null = Invoke-Compose -Arguments @('down', '-v', '--remove-orphans')

    Test-Case 'missing password stops before any container starts' {
        $settings = Get-Settings @{ MSSQL_SA_PASSWORD = $null }
        $result = Invoke-Compose -Arguments @('up', '-d') -SettingsFile $settings
        Assert-True ($result.ExitCode -ne 0) 'up -d should fail without a password.'
        Assert-True ($result.Output -match 'MSSQL_SA_PASSWORD') "The message should name MSSQL_SA_PASSWORD:`n$($result.Output)"
        Assert-True ((Get-ProjectContainerCount) -eq 0) 'No container should have been created.'
    }

    Test-Case 'missing application password stops before any container starts' {
        $settings = Get-Settings @{ MARYAM_APP_PASSWORD = $null }
        $result = Invoke-Compose -Arguments @('up', '-d') -SettingsFile $settings
        Assert-True ($result.ExitCode -ne 0) 'up -d should fail without an application password.'
        Assert-True ($result.Output -match 'MARYAM_APP_PASSWORD') "The message should name MARYAM_APP_PASSWORD:`n$($result.Output)"
        Assert-True ((Get-ProjectContainerCount) -eq 0) 'No container should have been created.'
    }

    Test-Case 'missing licence acceptance stops before any container starts' {
        $settings = Get-Settings @{ ACCEPT_EULA = '' }
        $result = Invoke-Compose -Arguments @('up', '-d') -SettingsFile $settings
        Assert-True ($result.ExitCode -ne 0) 'up -d should fail without a licence answer.'
        Assert-True ($result.Output -match 'ACCEPT_EULA') "The message should name ACCEPT_EULA:`n$($result.Output)"
        Assert-True ((Get-ProjectContainerCount) -eq 0) 'No container should have been created.'
    }

    Test-Case 'a licence answer other than acceptance keeps SQL Server from starting' {
        $settings = Get-Settings @{ ACCEPT_EULA = 'N' }
        $null = Invoke-Compose -Arguments @('up', '-d', 'sqlserver') -SettingsFile $settings
        try {
            $state = Wait-Until { $s = Get-ContainerState (Get-ContainerId 'sqlserver'); if ($s -and $s.Status -eq 'exited') { $s } } 'the SQL Server container to stop' 3
            Assert-True ($state.ExitCode -ne 0) 'The container should stop with a non-zero status.'
            Assert-True ($null -eq (Get-ContainerId 'deploy')) 'The database must not be deployed.'
        }
        finally { Reset-Stack }
    }

    Test-Case 'first start deploys the database and reference data' {
        Reset-Stack
        Ensure-Stack
        $health = (Get-ContainerState (Get-ContainerId 'sqlserver')).Health
        Assert-True ($health -eq 'healthy') "The server should be healthy, it is '$health'."
        $objects = Invoke-Query "SELECT CONCAT(COUNT(CASE WHEN type='U' THEN 1 END), '/', COUNT(CASE WHEN type='P' THEN 1 END), '/', COUNT(CASE WHEN type='V' THEN 1 END)) FROM sys.objects WHERE is_ms_shipped = 0 AND schema_id IN (SCHEMA_ID('cfg'), SCHEMA_ID('meta'))"
        $tables, $procedures, $views = $objects[0] -split '/'
        Assert-True ([int]$tables -gt 0 -and [int]$procedures -gt 0 -and [int]$views -gt 0) "Expected tables, procedures and views, got $($objects[0])."
        $environments = (Invoke-Query "SELECT STRING_AGG(EnvironmentCode, ',') WITHIN GROUP (ORDER BY SortOrder) FROM cfg.Environment")[0]
        Assert-True ($environments -eq 'DEV,QA,PROD') "Expected the environments DEV,QA,PROD, got '$environments'."
    }

    Test-Case 'the server is SQL Server 2025' {
        Ensure-Stack
        $major = (Invoke-Query "SELECT CONVERT(varchar(10), SERVERPROPERTY('ProductMajorVersion'))" 'master')[0]
        Assert-True ($major -eq '17') "Expected major version 17, got $major."
    }

    Test-Case 'a client on the host can connect on the configured port' {
        Ensure-Stack
        $client = [Net.Sockets.TcpClient]::new()
        try { $client.Connect('127.0.0.1', $port) } finally { $client.Dispose() }
        if (Get-Command sqlcmd -ErrorAction SilentlyContinue) {
            $out = & sqlcmd -S "127.0.0.1,$port" -U sa -P $password -C -b -h -1 -W -Q 'SET NOCOUNT ON; SELECT 1' 2>&1
            Assert-True ($LASTEXITCODE -eq 0) "sqlcmd on the host could not log in: $out"
        }
        else { Write-Host '  (host sqlcmd not found: only the TCP connection was checked)' }
    }

    Test-Case 'the port is published on the loopback address only' {
        Ensure-Stack
        $published = @(& docker port (Get-ContainerId 'sqlserver') '1433/tcp')
        Assert-True ($published.Count -gt 0) 'The port is not published.'
        $others = @($published | Where-Object { $_ -notmatch '^127\.0\.0\.1:' })
        Assert-True ($others.Count -eq 0) "The port must be published on 127.0.0.1 only, got: $($published -join ', ')"
        Assert-True ($published[0] -match ":$port$") "Expected port $port, got $($published[0])."
    }

    Test-Case 'starting again with no change changes nothing and keeps data' {
        Ensure-Stack
        $null = Invoke-Query "IF NOT EXISTS (SELECT 1 FROM cfg.Client WHERE ClientCode = 'VERIFY') EXEC cfg.AddClient @ClientCode = 'VERIFY', @DisplayName = N'Marker'"
        $script:stackReady = $false
        Ensure-Stack
        $changes = @((Get-LastDeployLog) -split "`r?`n" | Where-Object { $_ -match '^(Creating|Altering|Dropping|Rebuilding|Refreshing) ' })
        Assert-True ($changes.Count -eq 0) "The second deployment should change nothing, but it did:`n$($changes -join "`n")"
        $marker = (Invoke-Query "SELECT COUNT(*) FROM cfg.Client WHERE ClientCode = 'VERIFY'")[0]
        Assert-True ($marker -eq '1') 'The marker row should still be there.'
    }

    Test-Case 'data survives stop and start' {
        Ensure-Stack
        $null = Invoke-Query "IF NOT EXISTS (SELECT 1 FROM cfg.Client WHERE ClientCode = 'VERIFY') EXEC cfg.AddClient @ClientCode = 'VERIFY', @DisplayName = N'Marker'"
        $down = Invoke-Compose -Arguments @('down')
        Assert-True ($down.ExitCode -eq 0) "down failed:`n$($down.Output)"
        $script:stackReady = $false
        Ensure-Stack
        $marker = (Invoke-Query "SELECT COUNT(*) FROM cfg.Client WHERE ClientCode = 'VERIFY'")[0]
        Assert-True ($marker -eq '1') 'The marker row should survive down and up.'
    }

    Test-Case 'removing the volume deletes the data and the database is created again' {
        Ensure-Stack
        $null = Invoke-Query "IF NOT EXISTS (SELECT 1 FROM cfg.Client WHERE ClientCode = 'VERIFY') EXEC cfg.AddClient @ClientCode = 'VERIFY', @DisplayName = N'Marker'"
        Reset-Stack
        Ensure-Stack
        $marker = (Invoke-Query "SELECT COUNT(*) FROM cfg.Client WHERE ClientCode = 'VERIFY'")[0]
        Assert-True ($marker -eq '0') 'The marker row should be gone after down -v.'
        $environments = (Invoke-Query 'SELECT COUNT(*) FROM cfg.Environment')[0]
        Assert-True ($environments -eq '3') 'The database should have been deployed again.'
    }

    Test-Case 'another port in the settings is used' {
        Reset-Stack
        $other = Get-FreePort
        $settings = Get-Settings @{ MSSQL_PORT = $other }
        $up = Invoke-Compose -Arguments @('up', '-d', 'sqlserver') -SettingsFile $settings
        Assert-True ($up.ExitCode -eq 0) "up failed:`n$($up.Output)"
        try {
            Wait-Healthy 'sqlserver'
            $client = [Net.Sockets.TcpClient]::new()
            try { $client.Connect('127.0.0.1', $other) } finally { $client.Dispose() }
            $old = [Net.Sockets.TcpClient]::new()
            $refused = $false
            try { $old.Connect('127.0.0.1', $port) } catch { $refused = $true } finally { $old.Dispose() }
            Assert-True $refused "Nothing should listen on the previous port $port."
        }
        finally { Reset-Stack }
    }

    Test-Case 'a broken project makes the deployment fail visibly' {
        Ensure-Stack
        $copy = New-ProjectCopy 'broken'
        Add-Content -Path (Join-Path $copy 'core/maryam-db/cfg/Tables/Client.sql') -Value "`nTHIS IS NOT VALID SQL;"
        $result = Invoke-Compose -Arguments @('run', '--rm', 'deploy') -ProjectDirectory $copy
        Assert-True ($result.ExitCode -ne 0) 'The deployment should exit with a non-zero status.'
        Assert-True ($result.Output -match 'Client\.sql' -and $result.Output -match 'error') "The log should name the cause:`n$($result.Output)"
    }

    Test-Case 'a change that would lose data is refused and the data is left alone' {
        Ensure-Stack
        $settings = Get-Settings @{ MSSQL_DATABASE = 'MaryamLoss' }
        # 1. a project with an extra column is deployed, and a row uses it
        $withColumn = New-ProjectCopy 'with-column'
        $clientTable = Join-Path $withColumn 'core/maryam-db/cfg/Tables/Client.sql'
        (Get-Content $clientTable -Raw) -replace '(\[DisplayName\]\s+NVARCHAR \(100\) NOT NULL,)', "`$1`n    [Notes] NVARCHAR (200) NULL," | Set-Content $clientTable
        $first = Invoke-Compose -Arguments @('run', '--rm', 'deploy') -SettingsFile $settings -ProjectDirectory $withColumn
        Assert-True ($first.ExitCode -eq 0) "Deploying the project with the extra column failed:`n$($first.Output)"
        $null = Invoke-Query "EXEC cfg.AddClient @ClientCode = 'LOSS', @DisplayName = N'x'; UPDATE cfg.Client SET Notes = N'keep me' WHERE ClientCode = 'LOSS'" 'MaryamLoss'
        # 2. the real project no longer has the column: dropping it would lose that data
        $second = Invoke-Compose -Arguments @('run', '--rm', 'deploy') -SettingsFile $settings
        Assert-True ($second.ExitCode -ne 0) 'The deployment should be refused.'
        Assert-True ($second.Output -match 'data loss') "The log should say data loss:`n$($second.Output)"
        $notes = (Invoke-Query "SELECT Notes FROM cfg.Client WHERE ClientCode = 'LOSS'" 'MaryamLoss')[0]
        Assert-True ($notes -eq 'keep me') 'The data should be untouched.'
    }

    Test-Case 'the test command passes on a clean checkout and leaves the development database untouched' {
        Ensure-Stack
        $null = Invoke-Query "IF NOT EXISTS (SELECT 1 FROM cfg.Client WHERE ClientCode = 'VERIFY') EXEC cfg.AddClient @ClientCode = 'VERIFY', @DisplayName = N'Marker'"
        $before = Invoke-Query "SELECT CONCAT((SELECT COUNT(*) FROM cfg.Client), '|', (SELECT COUNT(*) FROM sys.schemas WHERE name = 'tSQLt'), '|', (SELECT CONVERT(varchar(10), value_in_use) FROM sys.configurations WHERE name = 'clr enabled'))"
        $run = Invoke-Compose -Arguments @('run', '--rm', 'tests')
        Assert-True ($run.ExitCode -eq 0) "The tests should pass:`n$($run.Output)"
        Assert-True ($run.Output -match 'All tests passed') 'The report should say all tests passed.'
        Assert-True (([regex]::Matches($run.Output, 'Test Case Summary')).Count -eq 2) 'Both projects should report a summary.'
        Assert-True ($run.Output -match 'Parity: the warehouse core is identical') 'The parity check should have run.'
        $after = Invoke-Query "SELECT CONCAT((SELECT COUNT(*) FROM cfg.Client), '|', (SELECT COUNT(*) FROM sys.schemas WHERE name = 'tSQLt'), '|', (SELECT CONVERT(varchar(10), value_in_use) FROM sys.configurations WHERE name = 'clr enabled'))"
        Assert-True ($before[0] -eq $after[0]) "The development database changed: $($before[0]) -> $($after[0])."
        Assert-True ($after[0] -match '\|0\|0$') 'tSQLt must not be installed and CLR must stay off in the development database.'
    }

    Test-Case 'the test command fails and names the failing test when a test fails' {
        Ensure-Stack
        $copy = New-ProjectCopy 'failing-test'
        Set-Content -Path (Join-Path $copy 'tests/maryam-db/999_Failing.test.sql') -Value @"
EXEC tSQLt.NewTestClass 'VerifyFailing';
GO
CREATE PROCEDURE VerifyFailing.[test this one fails on purpose]
AS EXEC tSQLt.Fail 'failing on purpose';
GO
"@
        $settings = Get-Settings @{ TEST_TARGET = 'maryam-db' }
        $run = Invoke-Compose -Arguments @('run', '--rm', 'tests') -SettingsFile $settings -ProjectDirectory $copy
        Assert-True ($run.ExitCode -ne 0) 'The test command should exit with a non-zero status.'
        Assert-True ($run.Output -match 'test this one fails on purpose') "The report should name the failing test:`n$($run.Output)"
    }

    Test-Case 'the test server has no volume, no published port, and nothing is left after removal' {
        Ensure-Stack
        $up = Invoke-Compose -Arguments @('up', '-d', 'sqlserver-test')
        Assert-True ($up.ExitCode -eq 0) "Starting the test server failed:`n$($up.Output)"
        $id = Get-ContainerId 'sqlserver-test'
        $mounts = @(& docker inspect -f '{{range .Mounts}}{{.Type}} {{end}}' $id)
        Assert-True (-not ($mounts -join '').Trim()) "The test server must have no mounts, got: $mounts"
        $ports = @(& docker port $id)
        Assert-True ($ports.Count -eq 0) "The test server must not publish a port, got: $ports"
        $null = Invoke-Compose -Arguments @('--profile', 'test', 'down')
        Assert-True ($null -eq (Get-ContainerId 'sqlserver-test')) 'The test container should be gone after down.'
        $volumes = @(& docker volume ls -q --filter "label=com.docker.compose.project=$project")
        Assert-True (@($volumes | Where-Object { $_ -notmatch 'sqldata|nuget' }).Count -eq 0) "Unexpected volumes: $($volumes -join ', ')"
        $script:stackReady = $false
    }

    Test-Case 'up -d never starts the test services' {
        # Services in the "test" profile are left out of a plain up -d: they are not in the default service list.
        $default = Invoke-Compose -Arguments @('config', '--services')
        $services = @($default.Output -split "`r?`n" | Where-Object { $_ })
        Assert-True ($services -contains 'sqlserver' -and $services -contains 'deploy') "Expected sqlserver and deploy in: $($services -join ', ')"
        Assert-True ($services -notcontains 'sqlserver-test' -and $services -notcontains 'tests') "The test services must not be started by up -d, but the default services are: $($services -join ', ')"
        $withProfile = Invoke-Compose -Arguments @('--profile', 'test', 'config', '--services')
        Assert-True ($withProfile.Output -match 'sqlserver-test' -and $withProfile.Output -match 'tests') 'The test services should exist under the test profile.'
    }

    Test-Case 'the application user is provisioned with least privilege and its password follows the settings' {
        Ensure-Stack
        function Invoke-AsApp([string] $Pass, [string] $Query) {
            $lines = & docker exec (Get-ContainerId 'sqlserver') /opt/mssql-tools18/bin/sqlcmd -S localhost -U maryam_app -P $Pass -C -b -h -1 -W -d $database -Q "SET NOCOUNT ON; $Query" 2>&1
            return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = ($lines -join "`n") }
        }
        $who = Invoke-AsApp $appPassword 'SELECT SUSER_SNAME()'
        Assert-True ($who.ExitCode -eq 0 -and $who.Output.Trim() -eq 'maryam_app') "The application user should sign in: $($who.Output)"
        Assert-True ((Invoke-AsApp $appPassword 'SELECT COUNT(*) FROM cfg.Environment').ExitCode -eq 0) 'The application user should read cfg tables.'
        Assert-True ((Invoke-AsApp $appPassword 'EXEC cfg.AddClient @ClientCode = ''APPUSR'', @DisplayName = N''x''').ExitCode -eq 0) 'The application user should run procedures.'
        Assert-True ((Invoke-AsApp $appPassword 'DELETE FROM cfg.Client WHERE ClientCode = ''APPUSR''').ExitCode -ne 0) 'Direct writes must be denied.'
        Assert-True ((Invoke-AsApp $appPassword 'SELECT COUNT(*) FROM app.AppUser').ExitCode -ne 0) 'Reading the user table must be denied.'
        Assert-True ((Invoke-AsApp $appPassword 'CREATE TABLE dbo.Denied (Id INT)').ExitCode -ne 0) 'Creating tables must be denied.'
        Assert-True ((Invoke-AsApp $appPassword 'CREATE LOGIN denied_login WITH PASSWORD = ''Xx1!xxxxxxxx''').ExitCode -ne 0) 'Creating logins must be denied.'

        $newPassword = $appPassword + 'N'
        $changed = Get-Settings @{ MARYAM_APP_PASSWORD = $newPassword }
        $run = Invoke-Compose -Arguments @('run', '--rm', 'deploy') -SettingsFile $changed
        Assert-True ($run.ExitCode -eq 0) "Deploying with a new application password failed:`n$($run.Output)"
        Assert-True ((Invoke-AsApp $newPassword 'SELECT 1').ExitCode -eq 0) 'The new password should work.'
        Assert-True ((Invoke-AsApp $appPassword 'SELECT 1').ExitCode -ne 0) 'The old password should no longer work.'
        $back = Invoke-Compose -Arguments @('run', '--rm', 'deploy')
        Assert-True ($back.ExitCode -eq 0) "Deploying again failed:`n$($back.Output)"
    }

    Test-Case 'no password is committed' {
        $tracked = & git -C $repo ls-files
        Assert-True (@($tracked | Where-Object { $_ -eq '.env' }).Count -eq 0) '.env must not be tracked.'
        $ignored = & git -C $repo check-ignore .env
        Assert-True ($LASTEXITCODE -eq 0) '.env must be ignored by git.'
        $example = Get-Content (Join-Path $repo '.env.example')
        Assert-True (@($example | Where-Object { $_ -match '^\s*(MSSQL_SA_PASSWORD|MARYAM_APP_PASSWORD|ACCEPT_EULA)\s*=\s*\S' }).Count -eq 0) '.env.example must leave the passwords and the licence answer empty.'
        Assert-True (@($example | Where-Object { $_ -match '^#?\s*MARYAM_APP_USER\s*=' }).Count -eq 1) '.env.example must list MARYAM_APP_USER.'
    }
}
finally {
    if (-not $KeepStack) { $null = Invoke-Compose -Arguments @('--profile', 'test', 'down', '-v', '--remove-orphans') }
    Remove-Item -Recurse -Force $workDir -ErrorAction SilentlyContinue
}

Write-Host "`n==== Summary ====" -ForegroundColor Cyan
foreach ($result in $results) {
    $mark = if ($result.Passed) { 'PASS' } else { 'FAIL' }
    Write-Host ("{0}  {1}" -f $mark, $result.Name) -ForegroundColor $(if ($result.Passed) { 'Green' } else { 'Red' })
}
$failed = @($results | Where-Object { -not $_.Passed })
if ($failed.Count -gt 0) { throw "$($failed.Count) of $($results.Count) checks failed." }
Write-Host "All $($results.Count) checks passed." -ForegroundColor Green
