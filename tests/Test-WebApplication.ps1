<#
.SYNOPSIS
    Verifies the web application containers of docker-compose.yml end to end, on throwaway stacks.

.DESCRIPTION
    Runs the scenarios of the web-application spec against a stack of its own: its own Compose project name,
    ports, settings file and password, so it never touches a running development stack. It starts and stops
    containers, builds the backend and frontend images, and the first start installs the npm packages of both
    projects into fresh volumes, so the whole run takes a long time (tens of minutes on a slow machine).

    The SQL Server licence is not accepted by this script: the answer is read from the ACCEPT_EULA environment
    variable or from your .env file, and the script stops when it is not Y.

.PARAMETER Only
    Run only the checks whose name contains one of these words, for example -Only 'health', 'ports'.

.PARAMETER KeepStack
    Leave the throwaway stack running at the end, to inspect it. It is project "maryam-webverify".

.EXAMPLE
    ./tests/Test-WebApplication.ps1
#>
[CmdletBinding()]
param(
    [string[]] $Only,
    [switch] $KeepStack,
    [int] $TimeoutMinutes = 20
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$project = 'maryam-webverify'
$workDir = Join-Path ([IO.Path]::GetTempPath()) "maryam-webverify-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
New-Item -ItemType Directory -Path $workDir | Out-Null

# ---- settings -------------------------------------------------------------------------------------------------

function Get-EnvFileValue([string] $Name) {
    $file = Join-Path $repo '.env'
    if (Test-Path $file) {
        $line = Get-Content $file | Where-Object { $_ -match "^\s*$Name\s*=" } | Select-Object -First 1
        if ($line) { return ($line -replace "^\s*$Name\s*=\s*", '').Trim() }
    }
    return ''
}

$eula = if ($env:ACCEPT_EULA) { $env:ACCEPT_EULA } else { Get-EnvFileValue 'ACCEPT_EULA' }
if ($eula.ToUpperInvariant() -notin 'Y', 'YES') {
    throw 'Read the SQL Server licence and accept it first: set ACCEPT_EULA=Y in .env (or in the environment). This script does not accept it for you.'
}

function Get-FreePort {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $port = $listener.LocalEndpoint.Port
    $listener.Stop()
    return $port
}

$password = 'Verif1cation!' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$ports = @{ MSSQL_PORT = Get-FreePort; BACKEND_PORT = Get-FreePort; FRONTEND_PORT = Get-FreePort }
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
    $values = @{ MSSQL_SA_PASSWORD = $password; ACCEPT_EULA = $eula } + $ports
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
        [string] $ProjectDirectory = $script:projectDirectory,
        [string] $ExtraFile
    )
    $prefix = @($composeCommand | Select-Object -Skip 1)
    $files = @('-f', (Join-Path $ProjectDirectory 'docker-compose.yml'))
    if ($ExtraFile) { $files += @('-f', $ExtraFile) }
    $all = $prefix + @('--project-directory', $ProjectDirectory) + $files + @('--env-file', $SettingsFile, '-p', $project) + $Arguments
    $output = & $composeCommand[0] @all 2>&1 | Out-String
    return [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $output }
}

# The directory the stack is started from: the repository, or a copy of it when a check has to edit the sources.
$script:projectDirectory = $repo

function Get-ContainerId([string] $Service) {
    $result = Invoke-Compose -Arguments @('ps', '-a', '-q', $Service)
    return ($result.Output -split "`r?`n" | Where-Object { $_ -match '^[0-9a-f]{12,}$' } | Select-Object -First 1)
}

function Get-ContainerState([string] $Id) {
    if (-not $Id) { return $null }
    $state = (& docker inspect -f '{{.State.Status}}|{{.State.ExitCode}}|{{if .State.Health}}{{.State.Health.Status}}{{end}}|{{.State.StartedAt}}|{{.State.FinishedAt}}' $Id 2>$null)
    if ($LASTEXITCODE -ne 0 -or -not $state) { return $null }
    $parts = $state.Trim() -split '\|'
    return [pscustomobject]@{
        Status = $parts[0]; ExitCode = [int]$parts[1]; Health = $parts[2]
        StartedAt = [datetime]::Parse($parts[3]).ToUniversalTime(); FinishedAt = [datetime]::Parse($parts[4]).ToUniversalTime()
    }
}

function Get-ServiceState([string] $Service) { return Get-ContainerState (Get-ContainerId $Service) }

function Wait-Until([scriptblock] $Condition, [string] $What, [int] $Minutes = $TimeoutMinutes) {
    $deadline = (Get-Date).AddMinutes($Minutes)
    while ((Get-Date) -lt $deadline) {
        $value = & $Condition
        if ($value) { return $value }
        Start-Sleep -Seconds 3
    }
    throw "Timed out after $Minutes minutes waiting for $What."
}

# One request to the host. Returns $null when nothing answers, otherwise the status code and the body.
function Get-Http([string] $Url) {
    try {
        $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -SkipHttpErrorCheck -TimeoutSec 15
        return [pscustomobject]@{ Status = [int]$response.StatusCode; Body = [string]$response.Content }
    }
    catch { return $null }
}

function Get-BackendUrl([int] $Port = $ports.BACKEND_PORT) { "http://127.0.0.1:$Port/health" }
function Get-FrontendUrl([int] $Port = $ports.FRONTEND_PORT) { "http://127.0.0.1:$Port/" }

function Wait-Http([string] $Url, [string] $What) {
    return Wait-Until { $r = Get-Http $Url; if ($r -and $r.Status -eq 200) { $r } } $What
}

# What the home page says about each part: @{ backend = 'up'; database = 'down' }.
function Get-PageStatus([string] $Url = (Get-FrontendUrl)) {
    $page = Get-Http $Url
    if (-not $page -or $page.Status -ne 200) { throw "The home page at $Url did not answer with 200 (got $(if ($page) { $page.Status } else { 'nothing' }))." }
    $status = @{}
    foreach ($m in [regex]::Matches($page.Body, 'data-part="(\w+)" data-state="(\w+)"')) { $status[$m.Groups[1].Value] = $m.Groups[2].Value }
    return $status
}

# Runs a query in the development SQL Server container and returns the output lines.
function Invoke-Query([string] $Query, [string] $Db = $database) {
    $id = Get-ContainerId 'sqlserver'
    $lines = & docker exec $id /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P $password -C -b -h -1 -W -d $Db -Q "SET NOCOUNT ON; $Query" 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Query failed: $($lines -join ' ')" }
    return ,@($lines | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
}

$script:stackReady = $false

# Waits until the backend and the page answer, after an "up -d" that has already succeeded.
function Wait-StackReady {
    $null = Wait-Http (Get-BackendUrl) 'the backend health endpoint'
    $null = Wait-Http (Get-FrontendUrl) 'the frontend page'
    $script:stackReady = $true
}

# Makes sure the whole stack is up, with the page answering (starts it when needed).
function Ensure-Stack {
    if ($script:stackReady) { return }
    $up = Invoke-Compose -Arguments @('up', '-d')
    if ($up.ExitCode -ne 0) { throw "docker-compose up -d failed:`n$($up.Output)" }
    Wait-StackReady
}

function Reset-Stack([switch] $KeepData) {
    $arguments = @('down', '--remove-orphans')
    if (-not $KeepData) { $arguments += '-v' }
    $null = Invoke-Compose -Arguments $arguments
    $script:stackReady = $false
}

# A copy of the files the containers use, to change without touching the repository.
function New-ProjectCopy([string] $Name) {
    $target = Join-Path $workDir $Name
    New-Item -ItemType Directory -Path $target | Out-Null
    foreach ($item in 'core', 'tests', 'docker', 'web', 'docker-compose.yml') {
        Copy-Item -Path (Join-Path $repo $item) -Destination $target -Recurse
    }
    Get-ChildItem $target -Recurse -Directory -Include bin, obj, node_modules, .astro -Force | Remove-Item -Recurse -Force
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

function Assert-Refused([int] $Port, [string] $What) {
    $client = [Net.Sockets.TcpClient]::new()
    $refused = $false
    try { $client.Connect('127.0.0.1', $Port) } catch { $refused = $true } finally { $client.Dispose() }
    Assert-True $refused "Nothing should listen on $What (port $Port)."
}

try {
    Write-Host "Throwaway stack: project $project, ports $(($ports.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' '), work directory $workDir"
    $null = Invoke-Compose -Arguments @('down', '-v', '--remove-orphans')

    # "up -d" starts the one-shot deployment again every time, so the start order is read right after the first one.
    $script:firstStart = $null

    Test-Case 'first start brings up the database, backend and frontend' {
        Reset-Stack
        $up = Invoke-Compose -Arguments @('up', '-d')
        Assert-True ($up.ExitCode -eq 0) "docker-compose up -d failed:`n$($up.Output)"
        $script:firstStart = @{ Deploy = Get-ServiceState 'deploy'; Backend = Get-ServiceState 'backend'; Frontend = Get-ServiceState 'frontend' }
        Wait-StackReady
        $backend = Get-Http (Get-BackendUrl)
        Assert-True ($backend.Status -eq 200) "The health endpoint should answer 200, got $($backend.Status)."
        $body = $backend.Body | ConvertFrom-Json
        Assert-True ($body.status -eq 'ok' -and $body.database -eq 'up') "Unexpected health body: $($backend.Body)"
        $page = Get-PageStatus
        Assert-True ($page.backend -eq 'up' -and $page.database -eq 'up') "The page should show both up, it shows: $($page | ConvertTo-Json -Compress)"
        foreach ($service in 'sqlserver', 'backend') {
            $health = (Get-ServiceState $service).Health
            Assert-True ($health -eq 'healthy') "$service should be healthy, it is '$health'."
        }
        Assert-True ((Get-ServiceState 'frontend').Status -eq 'running') 'The frontend should be running.'
    }

    Test-Case 'services start in dependency order' {
        Assert-True ($null -ne $script:firstStart) 'Run the first start check first.'
        $deploy, $backend, $frontend = $script:firstStart.Deploy, $script:firstStart.Backend, $script:firstStart.Frontend
        Assert-True ($deploy.ExitCode -eq 0) 'The deployment should have finished successfully.'
        Assert-True ($deploy.FinishedAt -le $backend.StartedAt) "The backend started ($($backend.StartedAt)) before the deployment finished ($($deploy.FinishedAt))."
        Assert-True ($backend.StartedAt -le $frontend.StartedAt) "The frontend started ($($frontend.StartedAt)) before the backend ($($backend.StartedAt))."
    }

    Test-Case 'the home page is styled by the UI library' {
        Ensure-Stack
        $html = (Get-Http (Get-FrontendUrl)).Body
        foreach ($class in 'bg-emerald-100', 'rounded-xl', 'max-w-2xl') {
            Assert-True ($html -match [regex]::Escape(".$class")) "The delivered stylesheet should define .$class."
        }
    }

    Test-Case 'the backend and the page report a database that is down, and recover' {
        Ensure-Stack
        $startedBefore = (Get-ServiceState 'backend').StartedAt
        $null = Invoke-Compose -Arguments @('stop', 'sqlserver')
        try {
            $health = Get-Http (Get-BackendUrl)
            Assert-True ($health.Status -eq 503) "The health endpoint should answer 503, got $($health.Status)."
            $body = $health.Body | ConvertFrom-Json
            Assert-True ($body.database -eq 'down') "The body should say the database is down: $($health.Body)"
            foreach ($secret in $password, 'sqlserver', '1433', 'Login failed') {
                Assert-True (-not $health.Body.Contains($secret)) "The body must not mention '$secret': $($health.Body)"
            }
            $page = Get-PageStatus
            Assert-True ($page.backend -eq 'up' -and $page.database -eq 'down') "The page should show the backend up and the database down, it shows: $($page | ConvertTo-Json -Compress)"
        }
        finally { $null = Invoke-Compose -Arguments @('start', 'sqlserver') }
        $null = Wait-Http (Get-BackendUrl) 'the health endpoint to recover'
        Assert-True ((Get-ServiceState 'backend').StartedAt -eq $startedBefore) 'The backend should recover without being restarted.'
    }

    Test-Case 'the page shows a backend that is down instead of failing' {
        Ensure-Stack
        $null = Invoke-Compose -Arguments @('stop', 'backend')
        try {
            $page = Get-PageStatus
            Assert-True ($page.backend -eq 'down') "The page should show the backend down, it shows: $($page | ConvertTo-Json -Compress)"
        }
        finally { $null = Invoke-Compose -Arguments @('start', 'backend') }
        $null = Wait-Http (Get-BackendUrl) 'the backend to come back'
    }

    Test-Case 'the ports are published on the loopback address only' {
        Ensure-Stack
        foreach ($entry in @(@('backend', '3000/tcp', $ports.BACKEND_PORT), @('frontend', '4321/tcp', $ports.FRONTEND_PORT))) {
            $published = @(& docker port (Get-ContainerId $entry[0]) $entry[1])
            Assert-True ($published.Count -gt 0) "$($entry[0]) does not publish its port."
            $others = @($published | Where-Object { $_ -notmatch '^127\.0\.0\.1:' })
            Assert-True ($others.Count -eq 0) "$($entry[0]) must publish on 127.0.0.1 only, got: $($published -join ', ')"
            Assert-True ($published[0] -match ":$($entry[2])$") "Expected port $($entry[2]) for $($entry[0]), got $($published[0])."
        }
    }

    Test-Case 'other ports in the settings are used and the page still reaches the backend' {
        Ensure-Stack
        $other = @{ BACKEND_PORT = Get-FreePort; FRONTEND_PORT = Get-FreePort }
        $settings = Get-Settings $other
        $up = Invoke-Compose -Arguments @('up', '-d') -SettingsFile $settings
        Assert-True ($up.ExitCode -eq 0) "up with other ports failed:`n$($up.Output)"
        try {
            $null = Wait-Http (Get-BackendUrl $other.BACKEND_PORT) 'the backend on its new port'
            $null = Wait-Http (Get-FrontendUrl $other.FRONTEND_PORT) 'the frontend on its new port'
            $page = Get-PageStatus (Get-FrontendUrl $other.FRONTEND_PORT)
            Assert-True ($page.backend -eq 'up' -and $page.database -eq 'up') "The page should still show both up, it shows: $($page | ConvertTo-Json -Compress)"
            Assert-Refused $ports.BACKEND_PORT 'the previous backend port'
            Assert-Refused $ports.FRONTEND_PORT 'the previous frontend port'
        }
        finally { $script:stackReady = $false; $null = Invoke-Compose -Arguments @('up', '-d') }
        Ensure-Stack
    }

    Test-Case 'data survives down and up, and the packages are not installed again' {
        Ensure-Stack
        $null = Invoke-Query "IF NOT EXISTS (SELECT 1 FROM cfg.Client WHERE ClientCode = 'WEBVERIFY') EXEC cfg.AddClient @ClientCode = 'WEBVERIFY', @DisplayName = N'Marker'"
        Reset-Stack -KeepData
        Ensure-Stack
        $marker = (Invoke-Query "SELECT COUNT(*) FROM cfg.Client WHERE ClientCode = 'WEBVERIFY'")[0]
        Assert-True ($marker -eq '1') 'The marker row should survive down and up.'
        foreach ($service in 'backend', 'frontend') {
            $log = (& docker logs (Get-ContainerId $service) 2>&1 | Out-String)
            Assert-True ($log -match 'skipping npm install') "The $service should skip the package install on a second start. Its log starts:`n$($log.Substring(0, [Math]::Min(300, $log.Length)))"
            Assert-True ($log -notmatch 'installing packages') "The $service must not install packages again."
        }
    }

    Test-Case 'a failed deployment keeps the backend and the frontend from starting' {
        Ensure-Stack
        Reset-Stack -KeepData
        $copy = New-ProjectCopy 'broken'
        Add-Content -Path (Join-Path $copy 'core/maryam-db/cfg/Tables/Client.sql') -Value "`nTHIS IS NOT VALID SQL;"
        $up = Invoke-Compose -Arguments @('up', '-d') -ProjectDirectory $copy
        try {
            Assert-True ($up.ExitCode -ne 0) 'up -d should fail when the deployment fails.'
            $deploy = Get-ServiceState 'deploy'
            Assert-True ($deploy.Status -eq 'exited' -and $deploy.ExitCode -ne 0) 'The deployment should have exited with a non-zero status.'
            Assert-True ($up.Output -match 'deploy') "The message should name the deploy service:`n$($up.Output)"
            foreach ($service in 'backend', 'frontend') {
                $state = Get-ServiceState $service
                Assert-True ($null -eq $state -or $state.Status -ne 'running') "The $service must not be running after a failed deployment."
            }
        }
        finally { Reset-Stack -KeepData }
    }

    Test-Case 'the frontend waits for a healthy backend' {
        Reset-Stack -KeepData
        $override = Join-Path $workDir 'unhealthy-backend.yml'
        Set-Content -Path $override -Value @'
services:
  backend:
    healthcheck:
      test: ["CMD", "false"]
      interval: 3s
      retries: 2
      start_period: 1s
'@
        try {
            $up = Invoke-Compose -Arguments @('up', '-d') -ExtraFile $override
            Assert-True ($up.ExitCode -ne 0) 'up -d should fail when the backend never becomes healthy.'
            $state = Get-ServiceState 'frontend'
            Assert-True ($null -eq $state -or $state.Status -ne 'running') 'The frontend must not start while the backend is unhealthy.'
        }
        finally { Reset-Stack -KeepData }
    }

    Test-Case 'edits to the sources show up without rebuilding' {
        Reset-Stack -KeepData
        $copy = New-ProjectCopy 'edit'
        $script:projectDirectory = $copy
        try {
            Ensure-Stack
            $page = Join-Path $copy 'web/frontend/src/pages/index.astro'
            (Get-Content $page -Raw).Replace('System status', 'System status edited by the verification') | Set-Content $page -NoNewline
            $null = Wait-Until { (Get-Http (Get-FrontendUrl)).Body -match 'edited by the verification' } 'the edited page text' 2

            $app = Join-Path $copy 'web/backend/src/app.ts'
            (Get-Content $app -Raw).Replace("database: 'up' }", "database: 'up', edited: true }") | Set-Content $app -NoNewline
            $null = Wait-Until { (Get-Http (Get-BackendUrl)).Body -match 'edited' } 'the edited backend answer' 2
        }
        finally {
            Reset-Stack -KeepData
            $script:projectDirectory = $repo
        }
    }

    Test-Case 'the new settings are documented in the settings example' {
        $example = Get-Content (Join-Path $repo '.env.example') -Raw
        foreach ($setting in 'BACKEND_PORT', 'FRONTEND_PORT') {
            Assert-True ($example -match "(?m)^#\s*$setting=\d+") "$setting should be listed, commented out, with its default."
        }
    }

    Test-Case 'no password is in the repository files or in the images' {
        Ensure-Stack
        $secrets = @($password)
        $real = Get-EnvFileValue 'MSSQL_SA_PASSWORD'
        if ($real) { $secrets += $real }
        # Every file git would commit: tracked, or untracked and not ignored.
        $files = @(& git -C $repo ls-files --cached --others --exclude-standard) | Where-Object { Test-Path -LiteralPath (Join-Path $repo $_) -PathType Leaf }
        foreach ($secret in $secrets) {
            $hits = @($files | Where-Object { Select-String -LiteralPath (Join-Path $repo $_) -SimpleMatch $secret -Quiet })
            Assert-True ($hits.Count -eq 0) "A password was found in: $($hits -join ', ')"
        }
        foreach ($image in 'maryam-backend', 'maryam-frontend') {
            $text = (& docker history --no-trunc $image 2>&1 | Out-String) + (& docker image inspect $image 2>&1 | Out-String)
            foreach ($secret in $secrets) { Assert-True (-not $text.Contains($secret)) "The $image image holds the password." }
        }
    }
}
finally {
    if (-not $KeepStack) { $null = Invoke-Compose -Arguments @('--profile', 'test', 'down', '-v', '--remove-orphans') -ProjectDirectory $repo }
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
