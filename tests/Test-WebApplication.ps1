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
# The password of the application login the backend uses to reach the database container.
$script:dbAppPassword = 'Verif1cationApp!' + [guid]::NewGuid().ToString('N').Substring(0, 8)
# The password of the postgres-test container, the PostgreSQL target of the connection tests.
$postgresPassword = 'Verif1cationPg!' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$keyBytes = New-Object byte[] 32
$keyGenerator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$keyGenerator.GetBytes($keyBytes)
$keyGenerator.Dispose()
$script:credentialEncryptionKey = ([BitConverter]::ToString($keyBytes)).Replace('-', '').ToLowerInvariant()
$ports = @{ MSSQL_PORT = Get-FreePort; BACKEND_PORT = Get-FreePort; FRONTEND_PORT = Get-FreePort }
$database = 'Maryam'
$script:settingsCounter = 0
# The throwaway user the checks sign in with, and the session cookie kept per frontend port.
$script:appUser = @{ Username = 'webverify'; Password = 'Verif1cationUser!' + [guid]::NewGuid().ToString('N').Substring(0, 8) }
$script:sessions = @{}

# Writes a settings file and returns its path. A $null value leaves the setting out.
function New-Settings([hashtable] $Values) {
    $script:settingsCounter++
    $path = Join-Path $workDir "settings-$script:settingsCounter.env"
    $lines = $Values.GetEnumerator() | Where-Object { $null -ne $_.Value } | ForEach-Object { "$($_.Key)=$($_.Value)" }
    Set-Content -Path $path -Value $lines
    return $path
}

function Get-Settings([hashtable] $Override = @{}) {
    $values = @{
        MSSQL_SA_PASSWORD = $password
        MARYAM_APP_PASSWORD = $script:dbAppPassword
        ACCEPT_EULA = $eula
        POSTGRES_TEST_PASSWORD = $postgresPassword
        CONNECTION_CREDENTIAL_ENCRYPTION_KEY = $script:credentialEncryptionKey
    } + $ports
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
        [string] $ExtraFile,
        [string] $InputText
    )
    $prefix = @($composeCommand | Select-Object -Skip 1)
    $files = @('-f', (Join-Path $ProjectDirectory 'docker-compose.yml'))
    if ($ExtraFile) { $files += @('-f', $ExtraFile) }
    $all = $prefix + @('--project-directory', $ProjectDirectory) + $files + @('--env-file', $SettingsFile, '-p', $project) + $Arguments
    $output = if ($InputText) { $InputText | & $composeCommand[0] @all 2>&1 | Out-String } else { & $composeCommand[0] @all 2>&1 | Out-String }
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

# One request to the host, without following redirects. Returns $null when nothing answers, otherwise the
# status code, the body, the redirect target and the cookies set. Unless -Anonymous is given, the session
# cookie kept for the frontend port in the URL is sent.
function Get-Http {
    param(
        [string] $Url,
        [string] $Method = 'GET',
        [hashtable] $Form,
        [string] $Cookie,
        [switch] $Anonymous
    )
    $handler = [System.Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $handler.UseCookies = $false
    $client = [System.Net.Http.HttpClient]::new($handler)
    # A connection test may take up to 25 seconds before the backend answers Timeout itself.
    $client.Timeout = [TimeSpan]::FromSeconds(45)
    try {
        $request = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::new($Method), $Url)
        $session = $Cookie
        if (-not $session -and -not $Anonymous -and $Url -match '^http://127\.0\.0\.1:(\d+)/') {
            $port = [int]$Matches[1]
            if ($script:sessions.ContainsKey($port)) { $session = $script:sessions[$port] }
        }
        if ($session) { $null = $request.Headers.TryAddWithoutValidation('Cookie', $session) }
        if ($Form -and $Form.Count -gt 0) {
            $pairs = foreach ($entry in $Form.GetEnumerator()) {
                foreach ($value in @($entry.Value)) {
                    "$([Uri]::EscapeDataString([string]$entry.Key))=$([Uri]::EscapeDataString([string]$value))"
                }
            }
            $request.Content = [System.Net.Http.StringContent]::new(($pairs -join '&'), [System.Text.Encoding]::UTF8, 'application/x-www-form-urlencoded')
        }
        $response = $client.SendAsync($request).GetAwaiter().GetResult()
        $cookies = [System.Collections.Generic.List[string]]::new()
        $values = $null
        if ($response.Headers.TryGetValues('Set-Cookie', [ref]$values)) { $cookies.AddRange([string[]]$values) }
        # A redirect target is reported path only, whether the server sent it relative or absolute.
        $location = if ($response.Headers.Location) { $response.Headers.Location.ToString() } else { '' }
        if ($location -match '^https?://[^/]+(/.*)?$') { $location = if ($Matches[1]) { $Matches[1] } else { '/' } }
        return [pscustomobject]@{
            Status = [int]$response.StatusCode
            Body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
            Location = $location
            SetCookies = @($cookies)
        }
    }
    catch { return $null }
    finally { $client.Dispose() }
}

function Get-BackendUrl([int] $Port = $ports.BACKEND_PORT) { "http://127.0.0.1:$Port/health" }
function Get-FrontendUrl([int] $Port = $ports.FRONTEND_PORT) { "http://127.0.0.1:$Port/" }
function Get-FrontendPageUrl([string] $Path, [int] $Port = $ports.FRONTEND_PORT) { "http://127.0.0.1:$Port/$($Path.TrimStart('/'))" }
function Get-LoginUrl([int] $Port = $ports.FRONTEND_PORT) { Get-FrontendPageUrl 'login' $Port }

function Wait-Http([string] $Url, [string] $What, [switch] $Anonymous) {
    return Wait-Until { $r = Get-Http $Url -Anonymous:$Anonymous; if ($r -and $r.Status -eq 200) { $r } } $What
}

# Creates the throwaway user the checks sign in with, once the backend is up and the deployment has run.
function Initialize-AppUser {
    $exists = (Invoke-Query "SELECT COUNT(*) FROM app.AppUser WHERE Username = N'$($script:appUser.Username)'")[0]
    if ($exists -ne '0') { return }
    $created = Invoke-Compose -Arguments @('exec', '-T', 'backend', 'npm', 'run', 'user', '--', 'create', $script:appUser.Username) -InputText $script:appUser.Password
    if ($created.ExitCode -ne 0) { throw "Creating the user '$($script:appUser.Username)' failed:`n$($created.Output)" }
}

# Signs the throwaway user in on a frontend port and keeps the session cookie for later requests there.
function Connect-AppUser([int] $Port = $ports.FRONTEND_PORT) {
    if ($script:sessions.ContainsKey($Port)) { return $script:sessions[$Port] }
    $response = Get-Http (Get-LoginUrl $Port) -Method POST -Anonymous -Form @{ username = $script:appUser.Username; password = $script:appUser.Password; next = '/' }
    if (-not $response -or $response.Status -ne 303) { throw "Signing in on port $Port should redirect, got $(if ($response) { $response.Status } else { 'nothing' })." }
    $setCookie = @($response.SetCookies | Where-Object { $_ -cmatch '^maryam_session=[^;]+' }) | Select-Object -First 1
    if (-not $setCookie) { throw 'Signing in should set the maryam_session cookie.' }
    $script:sessions[$Port] = ($setCookie -split ';')[0]
    return $script:sessions[$Port]
}

# Submits a form on a frontend page of the signed-in session and returns the response.
function Send-Form([string] $Path, [hashtable] $Form = @{}) {
    $response = Get-Http (Get-FrontendPageUrl $Path) -Method POST -Form $Form
    if (-not $response) { throw "Nothing answered the form submission to $Path." }
    return $response
}

# A regular expression that finds text in a rendered page, where quotes may be written as HTML entities.
function Get-HtmlPattern([string] $Text) {
    return [regex]::Escape($Text).Replace("'", "(?:'|&#39;)").Replace('"', '(?:"|&quot;)')
}

# The message of the alert a page shows after a rejected submission, or '' when there is none.
function Get-Alert([string] $Html) {
    $match = [regex]::Match($Html, '<p role="alert"[^>]*>([\s\S]*?)</p>')
    if (-not $match.Success) { return '' }
    return $match.Groups[1].Value.Trim()
}

# A name no earlier run used, valid as a client code or a server, database or connection name.
function New-Code([string] $Prefix) { "${Prefix}_$([guid]::NewGuid().ToString('N').Substring(0, 6).ToUpperInvariant())" }

# What the home page says about each part: @{ backend = 'up'; database = 'down' }.
function Get-PageStatus([string] $Url = (Get-FrontendUrl)) {
    $null = Connect-AppUser ([Uri]$Url).Port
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

function Invoke-QueryBatch([string] $Query, [string] $Db = $database) {
    $id = Get-ContainerId 'sqlserver'
    $lines = & docker exec $id /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -P $password -C -b -h -1 -W -d $Db -Q $Query 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Query batch failed: $($lines -join ' ')" }
    return ,@($lines | ForEach-Object { "$_".Trim() } | Where-Object { $_ })
}

function Invoke-PostgresQuery([string] $DatabaseName, [string] $Query) {
    Start-PostgresTarget
    $id = (Invoke-Compose -Arguments @('--profile', 'test', 'ps', '-a', '-q', 'postgres-test')).Output -split "`r?`n" |
        Where-Object { $_ -match '^[0-9a-f]{12,}$' } | Select-Object -First 1
    if (-not $id) { throw 'The throwaway PostgreSQL target has no container.' }
    $lines = & docker exec $id psql -v ON_ERROR_STOP=1 -U postgres -d $DatabaseName -c $Query 2>&1
    if ($LASTEXITCODE -ne 0) { throw "PostgreSQL fixture query failed: $($lines -join ' ')" }
    return ,@($lines)
}

$script:stackReady = $false

# Waits until the backend answers and the sign-in page is served, creates the throwaway user and signs it in.
function Wait-StackReady {
    $null = Wait-Http (Get-BackendUrl) 'the backend health endpoint'
    $null = Wait-Http (Get-LoginUrl) 'the sign-in page' -Anonymous
    Initialize-AppUser
    $null = Connect-AppUser
    $script:stackReady = $true
}

# Makes sure the whole stack is up and signed in (starts it when needed).
function Ensure-Stack {
    if ($script:stackReady) { $null = Connect-AppUser; return }
    $up = Invoke-Compose -Arguments @('up', '-d')
    if ($up.ExitCode -ne 0) { throw "docker-compose up -d failed:`n$($up.Output)" }
    Wait-StackReady
}

function Reset-Stack([switch] $KeepData) {
    # The test profile is named so that postgres-test goes too.
    $arguments = @('--profile', 'test', 'down', '--remove-orphans')
    if (-not $KeepData) { $arguments += '-v' }
    $null = Invoke-Compose -Arguments $arguments
    $script:stackReady = $false
    $script:postgresReady = $false
    $script:sessions = @{}
}

$script:postgresReady = $false

# Starts the PostgreSQL target of the connection tests (profile "test") and waits until it accepts logins.
function Start-PostgresTarget {
    if ($script:postgresReady) { return }
    $up = Invoke-Compose -Arguments @('--profile', 'test', 'up', '-d', 'postgres-test')
    if ($up.ExitCode -ne 0) { throw "Starting postgres-test failed:`n$($up.Output)" }
    $null = Wait-Until {
        $id = (Invoke-Compose -Arguments @('--profile', 'test', 'ps', '-a', '-q', 'postgres-test')).Output -split "`r?`n" |
            Where-Object { $_ -match '^[0-9a-f]{12,}$' } | Select-Object -First 1
        $state = Get-ContainerState $id
        if ($state -and $state.Health -eq 'healthy') { $state }
    } 'postgres-test to become healthy' 5
    $script:postgresReady = $true
}

# Every page body the connection checks received, to show that no password was ever sent back.
$script:connectionBodies = [System.Collections.Generic.List[string]]::new()
$script:connectionPasswords = @()
$script:credentialConnectionId = $null

# The hidden fields a wizard page carries (the step and the values of the other steps).
function Get-HiddenFields([string] $Html) {
    $fields = @{}
    foreach ($m in [regex]::Matches($Html, '<input type="hidden" name="([^"]+)" value="([^"]*)"')) {
        $fields[$m.Groups[1].Value] = [System.Net.WebUtility]::HtmlDecode($m.Groups[2].Value)
    }
    return $fields
}

function Get-WizardStep([string] $Html) { if ($Html -match 'data-wizard-step="(\d)"') { [int]$Matches[1] } else { 0 } }

# Submits a wizard page as a browser would: the hidden fields it carries, the fields typed on it and the button.
function Send-WizardStep($Page, [string] $Action, [hashtable] $Fields = @{}) {
    $form = Get-HiddenFields $Page.Body
    $form['action'] = $Action
    foreach ($key in $Fields.Keys) { $form[$key] = $Fields[$key] }
    $response = Send-Form 'connections/new' $form
    $script:connectionBodies.Add($response.Body)
    return $response
}

# Walks the wizard from step 1 to the review step with the fields of each step and returns the review page.
function Open-WizardReview([hashtable] $Step1, [hashtable] $Step2, [hashtable] $Step3) {
    $page = Get-Http (Get-FrontendPageUrl 'connections/new')
    Assert-True ($page.Status -eq 200 -and (Get-WizardStep $page.Body) -eq 1) 'The wizard should open on step 1.'
    $expected = 2
    foreach ($fields in $Step1, $Step2, $Step3) {
        $page = Send-WizardStep $page 'next' $fields
        Assert-True ((Get-WizardStep $page.Body) -eq $expected) "Next should lead to step $expected, got step $(Get-WizardStep $page.Body): $(Get-Alert $page.Body)"
        $expected++
    }
    return $page
}

# A password field on a page that is shown again must be empty: no value attribute at all.
function Assert-PasswordFieldEmpty([string] $Html) {
    foreach ($m in [regex]::Matches($Html, '<input[^>]*type="password"[^>]*>')) {
        Assert-True ($m.Value -notmatch '\svalue=') "A password field was filled back: $($m.Value)"
    }
}

function Get-TestOutcome([string] $Html) {
    if ($Html -match 'data-test-outcome="(\w+)"(?: data-category="(\w+)")?') { return @{ State = $Matches[1]; Category = $Matches[2] } }
    return @{ State = ''; Category = '' }
}

function Get-LatestTestState([string] $Html) { if ($Html -match 'data-latest-test="(\w+)"') { $Matches[1] } else { '' } }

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

# Checks that a rejected form submission is rendered again (status 200) with the expected alert message.
function Assert-FormError($Response, [string] $Expected) {
    Assert-True ($Response.Status -eq 200) "A rejected form should be shown again with status 200, got $($Response.Status)."
    $alert = Get-Alert $Response.Body
    Assert-True ($alert -match (Get-HtmlPattern $Expected)) "Expected the error '$Expected', got '$alert'."
}

function Get-FormInputValue([string] $Html, [string] $Name) {
    $escapedName = [regex]::Escape($Name)
    $tag = [regex]::Match($Html, "<input\b(?=[^>]*\bname=`"$escapedName`")[^>]*>").Value
    if (-not $tag) { throw "The rendered form has no input named '$Name'." }
    $value = [regex]::Match($tag, '\bvalue="([^"]*)"')
    if (-not $value.Success) { throw "The rendered form input '$Name' has no value." }
    return [System.Net.WebUtility]::HtmlDecode($value.Groups[1].Value)
}

function Get-SchemaDiscoveryState([string] $Html) {
    return Get-FormInputValue $Html 'discoveryState'
}

function Send-SchemaSync {
    param(
        [int] $ConnectionId,
        [string] $Html,
        [string] $SchemaName,
        [string[]] $SelectedTableNames,
        [hashtable] $Scopes,
        [string] $Password,
        [string] $SourceId = '',
        [string] $NewSourceName = '',
        [hashtable] $SynchronizedColumns
    )
    $state = Get-SchemaDiscoveryState $Html
    $discovery = ConvertFrom-Json -InputObject $state
    $tables = @($discovery.tables)
    $savedColumnsByTable = @{}
    if ($SourceId -ne '') {
        $sourceOptionPattern = '<option\b(?=[^>]*\bvalue="' + [regex]::Escape($SourceId) + '")[^>]*>'
        $sourceOption = [regex]::Match($Html, $sourceOptionPattern).Value
        $tablesAttribute = [regex]::Match($sourceOption, '\bdata-tables="([^"]*)"')
        if ($tablesAttribute.Success) {
            $savedTables = ConvertFrom-Json -InputObject ([System.Net.WebUtility]::HtmlDecode($tablesAttribute.Groups[1].Value))
            foreach ($savedTable in @($savedTables)) {
                $identity = ConvertTo-Json -InputObject @([string]$savedTable.schemaName, [string]$savedTable.tableName) -Compress
                $savedColumnsByTable[$identity] = @($savedTable.columns | Where-Object { $_.isSynchronized } | ForEach-Object { [string]$_.columnName })
            }
        }
    }
    $selected = [System.Collections.Generic.List[string]]::new()
    $form = @{
        intent = 'sync'
        discoveryState = $state
        sourceId = $SourceId
        newSourceName = $NewSourceName
        password = $Password
    }
    foreach ($tableName in $SelectedTableNames) {
        $matches = @($tables | Where-Object { $_.schemaName -ceq $SchemaName -and $_.tableName -ceq $tableName })
        $available = ($tables | ForEach-Object { "$($_.schemaName).$($_.tableName)" }) -join ', '
        Assert-True ($matches.Count -eq 1) "Expected exactly one discovered table named $SchemaName.$tableName; found: $available."
        $identity = ConvertTo-Json -InputObject @([string]$matches[0].schemaName, [string]$matches[0].tableName) -Compress
        $selected.Add($identity)
        $scope = [string]$Scopes[$tableName]
        if ($scope -notin 'COMMON', 'ENVIRONMENT') { throw "No valid landing scope was provided for $tableName." }
        $form["landingScope:$identity"] = $scope

        $fieldName = "synchronizedColumn:$identity"
        $columnNames = @()
        if ($SynchronizedColumns -and $SynchronizedColumns.ContainsKey($tableName)) {
            $columnNames = @($SynchronizedColumns[$tableName])
        }
        elseif ($savedColumnsByTable.ContainsKey($identity)) {
            $columnNames = @($savedColumnsByTable[$identity])
        }
        else {
            foreach ($tagMatch in [regex]::Matches($Html, '<input\b[^>]*data-column-checkbox[^>]*>')) {
                $tag = $tagMatch.Value
                $nameAttribute = [regex]::Match($tag, '\bname="([^"]*)"')
                if (-not $nameAttribute.Success -or [System.Net.WebUtility]::HtmlDecode($nameAttribute.Groups[1].Value) -cne $fieldName) { continue }
                if ($tag -match '\bdisabled(?:\s|=|>)' -or $tag -notmatch '\bchecked(?:\s|=|>)') { continue }
                $valueAttribute = [regex]::Match($tag, '\bvalue="([^"]*)"')
                if ($valueAttribute.Success) {
                    $columnNames += [System.Net.WebUtility]::HtmlDecode($valueAttribute.Groups[1].Value)
                }
            }
        }
        if ($columnNames.Count -gt 0) { $form[$fieldName] = @($columnNames) }
    }
    $form['selectedTable'] = @($selected)
    return Send-Form "connections/$ConnectionId/tables" $form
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

    Test-Case 'anonymous visitors are sent to the login page' {
        Ensure-Stack
        $homePage = Get-Http (Get-FrontendUrl) -Anonymous
        Assert-True ($homePage.Status -eq 302 -and $homePage.Location -eq '/login') "An anonymous visitor should be sent to /login, got $($homePage.Status) $($homePage.Location)."
        $list = Get-Http (Get-FrontendPageUrl 'clients?page=2') -Anonymous
        Assert-True ($list.Status -eq 302 -and $list.Location -eq '/login?next=%2Fclients%3Fpage%3D2') "The redirect should keep the requested page, got $($list.Status) $($list.Location)."
    }

    Test-Case 'the login page is styled by the UI library' {
        Ensure-Stack
        $login = Get-Http (Get-LoginUrl) -Anonymous
        Assert-True ($login.Status -eq 200) "The login page should answer 200, got $($login.Status)."
        foreach ($class in 'max-w-sm', 'rounded-lg', 'bg-body', 'bg-canvas') {
            Assert-True ($login.Body -match [regex]::Escape(".$class")) "The delivered stylesheet should define and use .$class."
        }
        Assert-True ($login.Body -match '<form method="post" action="/login"') 'The login form should post to /login.'
        foreach ($field in 'name="username"', 'name="password"', 'type="password"') {
            Assert-True ($login.Body.Contains($field)) "The login form should have the field $field."
        }
    }

    Test-Case 'bad credentials show the generic error' {
        Ensure-Stack
        $wrong = Get-Http (Get-LoginUrl) -Method POST -Anonymous -Form @{ username = $script:appUser.Username; password = 'NotThePassword!123'; next = '/' }
        Assert-True ($wrong.Status -eq 200) "A rejected sign-in should stay on the login page, got $($wrong.Status)."
        Assert-True (@($wrong.SetCookies).Count -eq 0) 'A rejected sign-in must not set a cookie.'
        Assert-True ((Get-Alert $wrong.Body) -eq 'Invalid username or password.') "The alert should be the generic sign-in error, got '$(Get-Alert $wrong.Body)'."
        $unknown = Get-Http (Get-LoginUrl) -Method POST -Anonymous -Form @{ username = 'no-such-user'; password = 'NotThePassword!123'; next = '/' }
        Assert-True ((Get-Alert $unknown.Body) -eq 'Invalid username or password.') "An unknown user should get the same message, got '$(Get-Alert $unknown.Body)'."
    }

    Test-Case 'signing in returns to the requested page with an HttpOnly cookie' {
        Ensure-Stack
        $form = Get-Http (Get-FrontendPageUrl 'login?next=%2Fclients%3Fpage%3D2') -Anonymous
        Assert-True ($form.Status -eq 200 -and $form.Body -match '<input type="hidden" name="next" value="/clients\?page=2"') 'The login form should keep the requested page in its hidden next field.'
        $signedIn = Get-Http (Get-LoginUrl) -Method POST -Anonymous -Form @{ username = $script:appUser.Username; password = $script:appUser.Password; next = '/clients?page=2' }
        Assert-True ($signedIn.Status -eq 303 -and $signedIn.Location -eq '/clients?page=2') "Signing in should redirect to the requested page, got $($signedIn.Status) $($signedIn.Location)."
        $cookie = @($signedIn.SetCookies | Where-Object { $_ -cmatch '^maryam_session=' }) | Select-Object -First 1
        Assert-True ($cookie -ne $null -and $cookie -ne '') 'Signing in should set the maryam_session cookie.'
        foreach ($attribute in 'HttpOnly', 'SameSite=Lax', 'Path=/') {
            Assert-True ($cookie -match [regex]::Escape($attribute)) "The session cookie should carry $attribute, got: $cookie"
        }
        Assert-True ($cookie -notmatch ';\s*Secure') "The session cookie should not be Secure on plain HTTP: $cookie"
        $page = Get-Http (Get-FrontendPageUrl 'clients?page=2') -Cookie (($cookie -split ';')[0])
        Assert-True ($page.Status -eq 200) "The requested page should load with the new cookie, got $($page.Status)."
        Assert-True ($page.Body -match 'aria-current="page"') 'The navigation should mark the current page.'
        $offsite = Get-Http (Get-LoginUrl) -Method POST -Anonymous -Form @{ username = $script:appUser.Username; password = $script:appUser.Password; next = 'https://elsewhere.example/' }
        Assert-True ($offsite.Status -eq 303 -and $offsite.Location -eq '/') "Signing in with an off-site next should go home, got $($offsite.Status) $($offsite.Location)."
    }

    Test-Case 'signed-in pages show the user, the navigation and sign-out' {
        Ensure-Stack
        $homePage = Get-Http (Get-FrontendUrl)
        Assert-True ($homePage.Status -eq 200) "The signed-in home page should answer 200, got $($homePage.Status)."
        Assert-True ($homePage.Body -match ('data-current-user[^>]*>\s*' + [regex]::Escape($script:appUser.Username))) 'The layout should show the signed-in username.'
        Assert-True ($homePage.Body -match '<nav aria-label="Main"') 'The layout should show the main navigation.'
        foreach ($link in @(@('/', 'Home'), @('/clients', 'Clients'), @('/client-databases', 'Client databases'), @('/connections', 'Connections'), @('/environments', 'Environments'), @('/servers', 'Servers'))) {
            $pattern = 'href="' + [regex]::Escape($link[0]) + '"[^>]*>\s*' + [regex]::Escape($link[1]) + '\s*<'
            Assert-True ($homePage.Body -match $pattern) "The navigation should link to $($link[1]) at $($link[0])."
        }
        Assert-True ($homePage.Body -match '<form method="post" action="/logout"') 'The layout should offer the sign-out form.'
        Assert-True ($homePage.Body -match '>\s*Sign out\s*<') 'The sign-out button should be labelled Sign out.'
    }

    Test-Case 'every page carries the logo, the favicon and the theme toggle' {
        Ensure-Stack
        foreach ($asset in 'favicon.svg', 'site.webmanifest') {
            $response = Get-Http (Get-FrontendPageUrl $asset) -Anonymous
            Assert-True ($response -and $response.Status -eq 200) "/$asset should be served without a session, got $(if ($response) { $response.Status } else { 'nothing' })."
        }
        $login = Get-Http (Get-LoginUrl) -Anonymous
        Assert-True ($login.Status -eq 200) "The login page should answer 200 without a session, got $($login.Status)."
        foreach ($page in @($login, (Get-Http (Get-FrontendUrl)))) {
            Assert-True ($page.Body -match '<link rel="icon" type="image/svg\+xml" href="/favicon\.svg"') 'The page should link the SVG favicon.'
            Assert-True ($page.Body -match '<link rel="manifest" href="/site\.webmanifest"') 'The page should link the web app manifest.'
            Assert-True ($page.Body -match 'src="/_astro/logo-(?:mark|horizontal)[^"]*\.svg"') 'The page should show the Maryam logo.'
            Assert-True ($page.Body -match 'data-theme-toggle[^>]*aria-label="Switch to (light|dark) theme"') 'The page should offer the theme toggle with an accessible label.'
        }
        Assert-True ($login.Body -match 'logo-mark' -and $login.Body -match 'class="theme-logo-light') 'The login page should show the mark in both theme variants.'
        $homePage = Get-Http (Get-FrontendUrl)
        Assert-True ($homePage.Body -match 'logo-horizontal[^"]*\.svg".*class="theme-logo-light') 'The signed-in header should show the horizontal lockup in the light variant.'
        Assert-True ($homePage.Body -match 'logo-horizontal-dark[^"]*\.svg".*class="theme-logo-dark') 'The signed-in header should show the horizontal lockup in the dark variant.'
    }

    Test-Case 'the theme is resolved from the cookie and the toggle switches it' {
        Ensure-Stack
        $session = Connect-AppUser
        foreach ($theme in 'dark', 'light') {
            $page = Get-Http (Get-FrontendUrl) -Cookie "$session; theme=$theme"
            Assert-True ($page.Status -eq 200) "The home page should answer 200 with theme=$theme, got $($page.Status)."
            Assert-True ($page.Body -match "<html lang=`"en`" data-theme=`"$theme`"") "The page should carry data-theme=`"$theme`" when the cookie asks for it."
        }
        $unchosen = Get-Http (Get-FrontendUrl) -Cookie "$session; theme=sepia"
        Assert-True ($unchosen.Body -match '<html lang="en">') 'An unknown theme cookie should leave the theme to the system preference.'
        $anonymous = Get-Http (Get-LoginUrl) -Anonymous -Cookie 'theme=dark'
        Assert-True ($anonymous.Body -match '<html lang="en" data-theme="dark">') 'An anonymous visitor should get the theme from the cookie too.'
        # The toggle runs in the browser, so the check asserts the delivered script flips data-theme and writes the cookie.
        $dark = Get-Http (Get-FrontendUrl) -Cookie "$session; theme=dark"
        Assert-True ($dark.Body -match 'aria-label="Switch to light theme"') 'The toggle should offer to switch to the light theme while dark is active.'
        Assert-True ($dark.Body -match "root\.dataset\.theme = next") 'The toggle script should flip the data-theme attribute.'
        Assert-True ($dark.Body -match "'theme=' \+ next \+ '; Path=/; Max-Age=31536000; SameSite=Lax'") 'The toggle script should write the long-lived theme cookie.'
    }

    Test-Case 'a signed-in visitor is sent away from the login page' {
        Ensure-Stack
        $login = Get-Http (Get-LoginUrl)
        Assert-True ($login.Status -eq 302 -and $login.Location -eq '/') "A signed-in visitor should be sent away from /login, got $($login.Status) $($login.Location)."
    }

    Test-Case 'signing out ends the session' {
        Ensure-Stack
        $cookie = Connect-AppUser
        try {
            $out = Get-Http (Get-FrontendPageUrl 'logout') -Method POST -Cookie $cookie
            Assert-True ($out.Status -eq 303 -and $out.Location -eq '/login') "Signing out should redirect to /login, got $($out.Status) $($out.Location)."
            $cleared = @($out.SetCookies | Where-Object { $_ -cmatch '^maryam_session=' })
            Assert-True ($cleared.Count -gt 0 -and $cleared[0] -match 'Max-Age=0') "Signing out should clear the session cookie, got: $($out.SetCookies -join ' | ')"
            $after = Get-Http (Get-FrontendUrl) -Cookie $cookie
            Assert-True ($after.Status -eq 302 -and $after.Location -eq '/login') "The old cookie should no longer open the home page, got $($after.Status) $($after.Location)."
        }
        finally { $script:sessions.Remove($ports.FRONTEND_PORT) }
    }

    Test-Case 'the health endpoint stays public while the API needs a session' {
        Ensure-Stack
        $health = Get-Http (Get-BackendUrl) -Anonymous
        Assert-True ($health.Status -eq 200) "The health endpoint should answer 200 without a session, got $($health.Status)."
        $body = $health.Body | ConvertFrom-Json
        Assert-True ($body.status -eq 'ok') "Unexpected health body: $($health.Body)"
        $api = Get-Http "http://127.0.0.1:$($ports.BACKEND_PORT)/api/clients" -Anonymous
        Assert-True ($api.Status -eq 401) "The API should answer 401 without a session, got $($api.Status)."
        Assert-True ($api.Body -match 'Authentication required') "The API refusal should say authentication is required: $($api.Body)"
    }

    Test-Case 'the backend connects to the database as the application user, not sa' {
        Ensure-Stack
        $api = Invoke-WebRequest -Uri "http://127.0.0.1:$($ports.BACKEND_PORT)/health" -UseBasicParsing -SkipHttpErrorCheck
        Assert-True ($api.StatusCode -eq 200) "The backend should be healthy, got $($api.StatusCode)."
        $logins = (Invoke-Query "SELECT STRING_AGG(login_name, ',') FROM (SELECT DISTINCT login_name FROM sys.dm_exec_sessions WHERE is_user_process = 1 AND program_name NOT LIKE 'SQLCMD%' AND program_name NOT LIKE 'go-mssqldb%') AS s" 'master')[0]
        Assert-True ($logins -match 'maryam_app') "The backend should hold sessions as maryam_app, got '$logins'."
        Assert-True ($logins -notmatch '\bsa\b') "No application session may run as sa, got '$logins'."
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
            $null = Wait-Http (Get-LoginUrl $other.FRONTEND_PORT) 'the frontend on its new port' -Anonymous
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

    Test-Case 'a client is created, listed, viewed, edited and deleted through the pages' {
        Ensure-Stack
        $code = New-Code 'CLI'
        $name = "Client $code"
        $created = Send-Form 'clients/new' @{ clientCode = $code; displayName = $name }
        Assert-True ($created.Status -eq 303) "Creating a client should redirect to its page, got $($created.Status)."
        $id = if ($created.Location -match '^/clients/(\d+)$') { $Matches[1] } else { '' }
        Assert-True ($id -ne '') "The redirect should point at the new client, got $($created.Location)."
        $detail = Get-Http (Get-FrontendPageUrl "clients/$id")
        Assert-True ($detail.Status -eq 200 -and $detail.Body -match 'data-record="client"') "The client page should show the record, got $($detail.Status)."
        Assert-True ($detail.Body.Contains($code) -and $detail.Body.Contains($name)) 'The client page should show its code and display name.'
        $list = Get-Http (Get-FrontendPageUrl 'clients')
        Assert-True ($list.Status -eq 200 -and $list.Body -match ('data-client-id="' + $id + '"')) 'The new client should be listed.'
        $duplicate = Send-Form 'clients/new' @{ clientCode = $code; displayName = 'Another' }
        Assert-FormError $duplicate "Client code '$code' is already in use."
        $blank = Send-Form 'clients/new' @{ clientCode = (New-Code 'BLK'); displayName = '' }
        Assert-FormError $blank "Display name '' is not valid: it must not be blank."
        $renamed = "Client $code renamed"
        $saved = Send-Form "clients/$id/edit" @{ clientCode = $code; displayName = $renamed }
        Assert-True ($saved.Status -eq 303 -and $saved.Location -eq "/clients/$id") "Saving the edit should redirect back to the client, got $($saved.Status) $($saved.Location)."
        Assert-True ((Get-Http (Get-FrontendPageUrl "clients/$id")).Body.Contains($renamed)) 'The client page should show the new display name.'
        $confirm = Get-Http (Get-FrontendPageUrl "clients/$id/delete")
        Assert-True ($confirm.Status -eq 200 -and $confirm.Body -match 'data-delete="client"') 'The delete page should name the record and offer deletion.'
        $deleted = Send-Form "clients/$id/delete"
        Assert-True ($deleted.Status -eq 303 -and $deleted.Location -eq '/clients') "Deleting should return to the clients list, got $($deleted.Status) $($deleted.Location)."
        Assert-True ((Get-Http (Get-FrontendPageUrl 'clients')).Body -notmatch ('data-client-id="' + $id + '"')) 'The deleted client should no longer be listed.'
    }

    Test-Case 'a server is created, listed, viewed, edited and deleted through the pages' {
        Ensure-Stack
        $clientCode = New-Code 'SRVCLI'
        $createdClient = Send-Form 'clients/new' @{ clientCode = $clientCode; displayName = "Client $clientCode" }
        $clientId = if ($createdClient.Location -match '^/clients/(\d+)$') { $Matches[1] } else { '' }
        Assert-True ($clientId -ne '') "Creating the client for the server should redirect to it, got $($createdClient.Status) $($createdClient.Location)."
        $serverName = New-Code 'SRV'
        $created = Send-Form 'servers/new' @{ clientCode = $clientCode; serverName = $serverName }
        Assert-True ($created.Status -eq 303 -and $created.Location -eq "/servers/$clientId") "Creating a server should redirect to its page, got $($created.Status) $($created.Location)."
        $detail = Get-Http (Get-FrontendPageUrl "servers/$clientId")
        Assert-True ($detail.Status -eq 200 -and $detail.Body -match 'data-record="server"' -and $detail.Body.Contains($serverName)) 'The server page should show the server name.'
        $list = Get-Http (Get-FrontendPageUrl 'servers')
        Assert-True ($list.Status -eq 200 -and $list.Body -match ('data-server-client-id="' + $clientId + '"')) 'The server should be listed.'
        $duplicate = Send-Form 'servers/new' @{ clientCode = $clientCode; serverName = (New-Code 'SRV') }
        Assert-FormError $duplicate "Client '$clientCode' already has a server recorded."
        $renamed = New-Code 'SRV'
        $saved = Send-Form "servers/$clientId/edit" @{ clientCode = $clientCode; serverName = $renamed }
        Assert-True ($saved.Status -eq 303 -and $saved.Location -eq "/servers/$clientId") "Saving the server should redirect back, got $($saved.Status) $($saved.Location)."
        Assert-True ((Get-Http (Get-FrontendPageUrl "servers/$clientId")).Body.Contains($renamed)) 'The server page should show the new name.'
        $confirm = Get-Http (Get-FrontendPageUrl "servers/$clientId/delete")
        Assert-True ($confirm.Status -eq 200 -and $confirm.Body -match 'data-delete="server"') 'The delete page should offer deletion.'
        $deleted = Send-Form "servers/$clientId/delete"
        Assert-True ($deleted.Status -eq 303 -and $deleted.Location -eq '/servers') "Deleting the server should return to the list, got $($deleted.Status) $($deleted.Location)."
        Assert-True ((Get-Http (Get-FrontendPageUrl 'servers')).Body -notmatch ('data-server-client-id="' + $clientId + '"')) 'The deleted server should no longer be listed.'
        $null = Send-Form "clients/$clientId/delete"
    }

    Test-Case 'a client database is created, listed, viewed, edited and deleted through the pages' {
        Ensure-Stack
        $clientCode = New-Code 'DBCLI'
        $createdClient = Send-Form 'clients/new' @{ clientCode = $clientCode; displayName = "Client $clientCode" }
        $clientId = if ($createdClient.Location -match '^/clients/(\d+)$') { $Matches[1] } else { '' }
        Assert-True ($clientId -ne '') "Creating the client for the database should redirect to it, got $($createdClient.Status) $($createdClient.Location)."
        $createdServer = Send-Form 'servers/new' @{ clientCode = $clientCode; serverName = (New-Code 'SRV') }
        Assert-True ($createdServer.Status -eq 303) "Creating the server the database sits on should redirect, got $($createdServer.Status)."
        $databaseName = New-Code 'DB'
        $created = Send-Form 'client-databases/new' @{ clientCode = $clientCode; databaseName = $databaseName; databaseRole = 'WAREHOUSE'; environmentCode = 'QA' }
        Assert-True ($created.Status -eq 303) "Creating a client database should redirect to its page, got $($created.Status)."
        $databaseId = if ($created.Location -match '^/client-databases/(\d+)$') { $Matches[1] } else { '' }
        Assert-True ($databaseId -ne '') "The redirect should point at the new database, got $($created.Location)."
        $detail = Get-Http (Get-FrontendPageUrl "client-databases/$databaseId")
        Assert-True ($detail.Status -eq 200 -and $detail.Body -match 'data-record="client-database"' -and $detail.Body.Contains($databaseName)) 'The database page should show the record.'
        Assert-True ($detail.Body.Contains('QA')) 'The database page should show its environment.'
        $list = Get-Http (Get-FrontendPageUrl 'client-databases')
        Assert-True ($list.Status -eq 200 -and $list.Body -match ('data-database-id="' + $databaseId + '"')) 'The client database should be listed.'
        $saved = Send-Form "client-databases/$databaseId/edit" @{ clientCode = $clientCode; databaseName = $databaseName; databaseRole = 'COMMON_LANDING'; environmentCode = '' }
        Assert-True ($saved.Status -eq 303 -and $saved.Location -eq "/client-databases/$databaseId") "Saving the database should redirect back, got $($saved.Status) $($saved.Location)."
        $editedDetail = Get-Http (Get-FrontendPageUrl "client-databases/$databaseId")
        Assert-True ($editedDetail.Body.Contains('Common landing')) 'The database page should show the new role.'
        $confirm = Get-Http (Get-FrontendPageUrl "client-databases/$databaseId/delete")
        Assert-True ($confirm.Status -eq 200 -and $confirm.Body -match 'data-delete="client-database"') 'The delete page should offer deletion.'
        $deleted = Send-Form "client-databases/$databaseId/delete"
        Assert-True ($deleted.Status -eq 303 -and $deleted.Location -eq '/client-databases') "Deleting the database should return to the list, got $($deleted.Status) $($deleted.Location)."
        Assert-True ((Get-Http (Get-FrontendPageUrl 'client-databases')).Body -notmatch ('data-database-id="' + $databaseId + '"')) 'The deleted database should no longer be listed.'
        $null = Send-Form "servers/$clientId/delete"
        $null = Send-Form "clients/$clientId/delete"
    }

    Test-Case 'a Secret connection stores an encrypted password and never exposes it' {
        Ensure-Stack
        $clientCode = New-Code 'CXCLI'
        $createdClient = Send-Form 'clients/new' @{ clientCode = $clientCode; displayName = "Client $clientCode" }
        $clientId = if ($createdClient.Location -match '^/clients/(\d+)$') { $Matches[1] } else { '' }
        Assert-True ($clientId -ne '') "Creating the client for the connection should redirect to it, got $($createdClient.Status) $($createdClient.Location)."
        $serverName = New-Code 'SRV'
        $createdServer = Send-Form 'servers/new' @{ clientCode = $clientCode; serverName = $serverName }
        Assert-True ($createdServer.Status -eq 303) "Creating the server of the connection should redirect, got $($createdServer.Status)."
        $databaseName = New-Code 'DB'
        $connectionName = New-Code 'CX'
        $secret = 'Secret-Cx-' + [guid]::NewGuid().ToString('N')
        $review = Open-WizardReview @{ clientCode = $clientCode; connectionName = $connectionName; databaseEngine = 'SQL Server' } `
            @{ serverName = $serverName; port = ''; databaseName = $databaseName; requiresEncryption = 'true' } `
            @{ authenticationMethod = 'Secret'; loginName = 'reader' }
        $saveButton = [regex]::Match($review.Body, '<button\b[^>]*value="save"[^>]*>')
        Assert-True ($saveButton.Success -and $saveButton.Value -notmatch '\bformnovalidate') 'Saving a Secret connection should validate the required password in the browser.'
        Assert-True ($review.Body -match '<input\b(?=[^>]*\bname="password")(?=[^>]*\brequired\b)[^>]*>') 'The Secret password field should be required before saving.'
        Assert-True ($review.Body -match 'enter the password again before saving') 'The review step should explain that testing clears the password before save.'
        $missingCredential = Send-WizardStep $review 'save'
        Assert-FormError $missingCredential "Connection '$connectionName' needs an encrypted credential"
        $script:connectionPasswords += $secret
        $created = Send-WizardStep $review 'save' @{ password = $secret }
        Assert-True ($created.Status -eq 303) "Saving a connection should redirect to its page, got $($created.Status): $(Get-Alert $created.Body)"
        $connectionId = if ($created.Location -match '^/connections/(\d+)$') { $Matches[1] } else { '' }
        Assert-True ($connectionId -ne '') "The redirect should point at the new connection, got $($created.Location)."
        $script:credentialConnectionId = [int]$connectionId
        $detail = Get-Http (Get-FrontendPageUrl "connections/$connectionId")
        Assert-True ($detail.Status -eq 200 -and $detail.Body -match 'data-record="connection"' -and $detail.Body.Contains($connectionName)) 'The connection page should show the record.'
        Assert-True ($detail.Body -match 'Credential status[\s\S]*Saved encrypted') 'The connection page should report that a password is saved without showing it.'
        Assert-True (-not $detail.Body.Contains($secret) -and $detail.Body -notmatch 'credentialCiphertext|credentialRef') 'The connection page must not expose its password, ciphertext, or legacy reference.'
        $storedCredential = Invoke-Query "SELECT CONCAT(CASE WHEN [CredentialCiphertext] IS NOT NULL AND DATALENGTH([CredentialCiphertext]) > 0 THEN 'encrypted' ELSE 'missing' END, '|', CASE WHEN [CredentialRef] IS NULL THEN 'no-reference' ELSE 'reference' END) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId"
        Assert-True ($storedCredential[0] -eq 'encrypted|no-reference') 'The database should contain ciphertext and no credential reference.'
        $session = $script:sessions[$ports.FRONTEND_PORT]
        $apiRecord = Get-Http "http://127.0.0.1:$($ports.BACKEND_PORT)/api/connections/$connectionId" -Cookie $session
        Assert-True ($apiRecord.Status -eq 200) "The connection API should return a record, got $($apiRecord.Status)."
        $apiJson = $apiRecord.Body | ConvertFrom-Json
        Assert-True ($apiJson.hasCredential -eq $true -and $apiRecord.Body -notmatch 'credentialCiphertext|credentialRef' -and -not $apiRecord.Body.Contains($secret)) 'The connection API should expose credential presence only, never password or ciphertext.'
        $script:connectionBodies.Add($detail.Body)
        Assert-True ((Get-LatestTestState $detail.Body) -eq 'untested') 'A connection saved without a test should say it has not been tested.'
        $list = Get-Http (Get-FrontendPageUrl 'connections')
        Assert-True ($list.Status -eq 200 -and $list.Body -match ('data-connection-id="' + $connectionId + '"')) 'The connection should be listed.'
        $renamed = New-Code 'CX'
        $saved = Send-Form "connections/$connectionId/edit" @{ clientCode = $clientCode; connectionName = $renamed; databaseEngine = 'SQL Server'; serverName = $serverName; port = ''; databaseName = $databaseName; authenticationMethod = 'ManagedIdentity'; loginName = ''; requiresEncryption = 'on' }
        Assert-True ($saved.Status -eq 303 -and $saved.Location -eq "/connections/$connectionId") "Saving the connection should redirect back, got $($saved.Status) $($saved.Location): $(Get-Alert $saved.Body)"
        $clearedCredential = Invoke-Query "SELECT CONCAT(CASE WHEN [CredentialCiphertext] IS NULL THEN 'cleared' ELSE 'present' END, '|', CASE WHEN [CredentialRef] IS NULL THEN 'no-reference' ELSE 'reference' END) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId"
        Assert-True ($clearedCredential[0] -eq 'cleared|no-reference') 'Switching away from Secret authentication should clear the ciphertext.'
        $editedDetail = Get-Http (Get-FrontendPageUrl "connections/$connectionId")
        Assert-True ($editedDetail.Body.Contains($renamed) -and $editedDetail.Body.Contains('ManagedIdentity')) 'The connection page should show the new name and authentication method.'
        Assert-True ($editedDetail.Body -match 'data-not-testable') 'A managed identity connection page should say it cannot be tested yet.'
        $confirm = Get-Http (Get-FrontendPageUrl "connections/$connectionId/delete")
        Assert-True ($confirm.Status -eq 200 -and $confirm.Body -match 'data-delete="connection"') 'The delete page should offer deletion.'
        $deleted = Send-Form "connections/$connectionId/delete"
        Assert-True ($deleted.Status -eq 303 -and $deleted.Location -eq '/connections') "Deleting the connection should return to the list, got $($deleted.Status) $($deleted.Location)."
        Assert-True ((Get-Http (Get-FrontendPageUrl 'connections')).Body -notmatch ('data-connection-id="' + $connectionId + '"')) 'The deleted connection should no longer be listed.'
        $null = Send-Form "servers/$clientId/delete"
        $null = Send-Form "clients/$clientId/delete"
    }

    Test-Case 'a SQL Server connection reuses its encrypted password after backend restart and rejects a wrong key' {
        Ensure-Stack
        $clientCode = New-Code 'CXSQL'
        $createdClient = Send-Form 'clients/new' @{ clientCode = $clientCode; displayName = "Client $clientCode" }
        $clientId = if ($createdClient.Location -match '^/clients/(\d+)$') { $Matches[1] } else { '' }
        $connectionName = New-Code 'CXS'
        $page = Get-Http (Get-FrontendPageUrl 'connections/new')
        $page = Send-WizardStep $page 'next' @{ clientCode = $clientCode; connectionName = $connectionName; databaseEngine = 'SQL Server' }
        # The development SQL Server as the backend container reaches it, with its self-signed certificate trusted.
        $page = Send-WizardStep $page 'next' @{ serverName = 'sqlserver'; port = ''; databaseName = 'master'; requiresEncryption = 'true'; allowUntrustedCertificate = 'true' }
        Assert-True ((Get-WizardStep $page.Body) -eq 3) 'Step 2 should lead to the authentication step.'
        Assert-True ($page.Body -match 'value="Integrated"') 'SQL Server should offer integrated authentication.'
        # Back to step 2 and forward again: every value is kept.
        $page = Send-WizardStep $page 'back' @{ authenticationMethod = 'Secret'; loginName = 'sa' }
        Assert-True ((Get-WizardStep $page.Body) -eq 2) 'Back should return to step 2.'
        Assert-True ($page.Body -match 'name="serverName"[^>]*value="sqlserver"') 'Going back should keep the server name.'
        Assert-True ((Get-HiddenFields $page.Body)['loginName'] -eq 'sa') 'Going back should carry the login name of step 3.'
        $page = Send-WizardStep $page 'back'
        Assert-True ((Get-WizardStep $page.Body) -eq 1 -and $page.Body.Contains($connectionName)) 'Back again should return to step 1 with the name kept.'
        $page = Send-WizardStep $page 'next' @{ clientCode = $clientCode; connectionName = $connectionName; databaseEngine = 'SQL Server' }
        $page = Send-WizardStep $page 'next' @{ serverName = 'sqlserver'; port = ''; databaseName = 'master'; requiresEncryption = 'true'; allowUntrustedCertificate = 'true' }
        Assert-True ($page.Body -match 'name="loginName"[^>]*value="sa"') 'Forward again should show the login name typed before.'
        $review = Send-WizardStep $page 'next' @{ authenticationMethod = 'Secret'; loginName = 'sa' }
        Assert-True ((Get-WizardStep $review.Body) -eq 4) 'Step 3 should lead to the review step.'
        Assert-True ($review.Body -match 'saved as untested') 'Before a test the review step should say the connection would be saved untested.'
        $tested = Send-WizardStep $review 'test' @{ password = $password }
        $outcome = Get-TestOutcome $tested.Body
        Assert-True ($outcome.State -eq 'succeeded') "The test against the development SQL Server should succeed, got $($outcome.State) $($outcome.Category): $(Get-Alert $tested.Body)"
        Assert-True ($tested.Body -match 'Microsoft SQL Server') 'The successful test should show the server version.'
        Assert-True ((Get-WizardStep $tested.Body) -eq 4) 'The test should stay on the review step.'
        Assert-PasswordFieldEmpty $tested.Body
        $saveButton = [regex]::Match($tested.Body, '<button\b[^>]*value="save"[^>]*>')
        Assert-True ($saveButton.Success -and $saveButton.Value -notmatch '\bformnovalidate') 'After testing a Secret connection, Save should require a newly entered password.'
        Assert-True ($tested.Body -match 'enter the password again before saving') 'After testing, the review step should explain that the password must be entered again before saving.'
        $saved = Send-WizardStep $tested 'save' @{ password = $password }
        Assert-True ($saved.Status -eq 303 -and $saved.Location -match '^/connections/(\d+)$') "Saving after the test should open the connection, got $($saved.Status): $(Get-Alert $saved.Body)"
        $connectionId = $Matches[1]
        $script:credentialConnectionId = [int]$connectionId
        $script:connectionPasswords += $password
        $detail = Get-Http (Get-FrontendPageUrl "connections/$connectionId")
        $script:connectionBodies.Add($detail.Body)
        Assert-True ($detail.Body -match 'Credential status[\s\S]*Saved encrypted') 'The saved connection should indicate that its credential is encrypted.'
        $cipherState = Invoke-Query "SELECT CONCAT(CASE WHEN [CredentialCiphertext] IS NOT NULL THEN 'encrypted' ELSE 'missing' END, '|', CASE WHEN [CredentialRef] IS NULL THEN 'no-reference' ELSE 'reference' END) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId"
        Assert-True ($cipherState[0] -eq 'encrypted|no-reference') 'Saving after a successful test should persist ciphertext and clear the legacy reference.'
        Assert-True ((Get-LatestTestState $detail.Body) -eq 'succeeded') 'The saved connection should keep the successful test as its latest result.'
        Assert-True ($detail.Body -match 'Microsoft SQL Server') 'The detail page should show the server version of the test.'
        Assert-True (-not $detail.Body.Contains($password)) 'The saved password must not appear on the connection page.'
        $list = Get-Http (Get-FrontendPageUrl 'connections')
        Assert-True ($list.Body -match ('data-connection-id="' + $connectionId + '"[\s\S]*?SQL Server[\s\S]*?data-latest-test="succeeded"')) 'The list should show the engine and the latest test.'

        $backendStartedAt = (Get-ServiceState 'backend').StartedAt
        $restart = Invoke-Compose -Arguments @('restart', 'backend')
        Assert-True ($restart.ExitCode -eq 0) "Restarting the backend should succeed: $($restart.Output)"
        $null = Wait-Http (Get-BackendUrl) 'the restarted backend'
        $restartedAt = (Get-ServiceState 'backend').StartedAt
        Assert-True ($restartedAt -gt $backendStartedAt) 'The backend should have restarted before the saved password is reused.'
        $script:sessions.Remove($ports.FRONTEND_PORT)
        $null = Connect-AppUser
        $reused = Send-Form "connections/$connectionId" @{ password = '' }
        $script:connectionBodies.Add($reused.Body)
        Assert-True ((Get-TestOutcome $reused.Body).State -eq 'succeeded') "The saved encrypted password should work after a backend restart: $(Get-Alert $reused.Body)"
        Assert-True (-not $reused.Body.Contains($password)) 'The saved password must not appear in the post-restart response.'

        $wrongKey = '00' * 32
        Assert-True ($wrongKey -cne $script:credentialEncryptionKey) 'The wrong key fixture must differ from the configured key.'
        $wrongKeySettings = Get-Settings @{ CONNECTION_CREDENTIAL_ENCRYPTION_KEY = $wrongKey }
        $wrongKeyUp = Invoke-Compose -Arguments @('up', '-d', '--force-recreate', 'backend') -SettingsFile $wrongKeySettings
        Assert-True ($wrongKeyUp.ExitCode -eq 0) "Starting the backend with another valid key should succeed: $($wrongKeyUp.Output)"
        try {
            $null = Wait-Http (Get-BackendUrl) 'the backend using the wrong key'
            $script:sessions.Remove($ports.FRONTEND_PORT)
            $null = Connect-AppUser
            $undecryptable = Send-Form "connections/$connectionId" @{ password = '' }
            $script:connectionBodies.Add($undecryptable.Body)
            Assert-True ((Get-Alert $undecryptable.Body) -match 'could not be decrypted') "A different valid key should produce an explicit safe decryption error, got '$(Get-Alert $undecryptable.Body)'."
            Assert-True (-not $undecryptable.Body.Contains($password) -and $undecryptable.Body -notmatch 'credentialCiphertext|credentialRef') 'Wrong-key errors must not expose the password, ciphertext, or legacy reference.'
        }
        finally {
            $restore = Invoke-Compose -Arguments @('up', '-d', '--force-recreate', 'backend')
            Assert-True ($restore.ExitCode -eq 0) "Restoring the original key should succeed: $($restore.Output)"
            $null = Wait-Http (Get-BackendUrl) 'the backend restored to its original key'
            $script:sessions.Remove($ports.FRONTEND_PORT)
            $null = Connect-AppUser
        }
        $restored = Send-Form "connections/$connectionId" @{ password = '' }
        $script:connectionBodies.Add($restored.Body)
        Assert-True ((Get-TestOutcome $restored.Body).State -eq 'succeeded') 'Restoring the original key should restore access to the saved credential.'
        $null = Send-Form "connections/$connectionId/delete"
        $null = Send-Form "clients/$clientId/delete"
    }

    Test-Case 'a PostgreSQL connection is saved untested, then tested from its page with a wrong and a right password' {
        Ensure-Stack
        Start-PostgresTarget
        $clientCode = New-Code 'CXPG'
        $createdClient = Send-Form 'clients/new' @{ clientCode = $clientCode; displayName = "Client $clientCode" }
        $clientId = if ($createdClient.Location -match '^/clients/(\d+)$') { $Matches[1] } else { '' }
        $connectionName = New-Code 'CXP'
        $page = Get-Http (Get-FrontendPageUrl 'connections/new')
        $page = Send-WizardStep $page 'next' @{ clientCode = $clientCode; connectionName = $connectionName; databaseEngine = 'PostgreSQL' }
        $page = Send-WizardStep $page 'next' @{ serverName = 'postgres-test'; port = ''; databaseName = '' }
        Assert-True ((Get-WizardStep $page.Body) -eq 3) 'Step 2 should lead to the authentication step.'
        Assert-True ($page.Body -notmatch 'value="Integrated"' -and $page.Body -match 'value="ManagedIdentity"') 'PostgreSQL should offer only Secret and ManagedIdentity.'
        # A rule error from the backend is shown on the step that owns the value: a Secret connection needs a login name.
        $review = Send-WizardStep $page 'next' @{ authenticationMethod = 'Secret'; loginName = '' }
        $refused = Send-WizardStep $review 'save'
        Assert-True ((Get-WizardStep $refused.Body) -eq 3) 'A missing login name should be shown on the authentication step.'
        Assert-FormError $refused "Connection '$connectionName' needs a login name"
        $review = Send-WizardStep $refused 'next' @{ authenticationMethod = 'Secret'; loginName = 'postgres' }
        $saved = Send-WizardStep $review 'save' @{ password = $postgresPassword }
        Assert-True ($saved.Status -eq 303 -and $saved.Location -match '^/connections/(\d+)$') "Saving untested should open the connection, got $($saved.Status): $(Get-Alert $saved.Body)"
        $connectionId = $Matches[1]
        $script:credentialConnectionId = [int]$connectionId
        $script:connectionPasswords += $postgresPassword
        $detail = Get-Http (Get-FrontendPageUrl "connections/$connectionId")
        Assert-True ((Get-LatestTestState $detail.Body) -eq 'untested') 'A connection saved without a test should be untested.'
        Assert-True ($detail.Body -match 'Credential status[\s\S]*Saved encrypted') 'The saved PostgreSQL connection should report an encrypted password.'
        $cipherBeforeFailure = Invoke-Query "SELECT CONVERT(VARCHAR(128), HASHBYTES('SHA2_256', [CredentialCiphertext]), 2) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId"
        Assert-True ($cipherBeforeFailure.Count -eq 1 -and $cipherBeforeFailure[0] -ne '') 'The PostgreSQL password should be encrypted before testing.'

        $wrongPassword = 'Wrong-Pg-Pa55-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
        $script:connectionPasswords += $wrongPassword
        $failed = Send-Form "connections/$connectionId" @{ password = $wrongPassword }
        $script:connectionBodies.Add($failed.Body)
        $outcome = Get-TestOutcome $failed.Body
        Assert-True ($outcome.State -eq 'failed' -and $outcome.Category -eq 'LoginFailed') "A wrong password should fail with LoginFailed, got $($outcome.State) $($outcome.Category)."
        Assert-True ((Get-LatestTestState $failed.Body) -eq 'failed') 'The failed test should become the latest result.'
        Assert-True (-not $failed.Body.Contains($wrongPassword)) 'The wrong password must not be shown again.'
        Assert-PasswordFieldEmpty $failed.Body
        $cipherAfterFailure = Invoke-Query "SELECT CONVERT(VARCHAR(128), HASHBYTES('SHA2_256', [CredentialCiphertext]), 2) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId"
        Assert-True ($cipherAfterFailure[0] -ceq $cipherBeforeFailure[0]) 'A failed password override must not replace the saved ciphertext.'

        $succeeded = Send-Form "connections/$connectionId" @{ password = '' }
        $script:connectionBodies.Add($succeeded.Body)
        Assert-True ((Get-TestOutcome $succeeded.Body).State -eq 'succeeded') "The right password should succeed, got $((Get-TestOutcome $succeeded.Body).State): $(Get-Alert $succeeded.Body)"
        Assert-True ($succeeded.Body -match 'PostgreSQL 17') 'The successful test should show the PostgreSQL version.'
        Assert-True ((Get-LatestTestState $succeeded.Body) -eq 'succeeded') 'The successful test should become the latest result.'
        Assert-True (-not $succeeded.Body.Contains($postgresPassword)) 'The saved password must not appear in the successful test response.'
        Assert-PasswordFieldEmpty $succeeded.Body

        # Changing how the database is reached makes the connection untested again.
        $edited = Send-Form "connections/$connectionId/edit" @{ clientCode = $clientCode; connectionName = $connectionName; databaseEngine = 'PostgreSQL'; serverName = 'postgres-test-moved'; port = ''; databaseName = ''; authenticationMethod = 'Secret'; loginName = 'postgres' }
        Assert-True ($edited.Status -eq 303) "Changing the server should save, got $($edited.Status): $(Get-Alert $edited.Body)"
        $cipherAfterEdit = Invoke-Query "SELECT CONVERT(VARCHAR(128), HASHBYTES('SHA2_256', [CredentialCiphertext]), 2) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId"
        Assert-True ($cipherAfterEdit[0] -ceq $cipherBeforeFailure[0]) 'Leaving the replacement password blank should preserve the encrypted credential.'
        $afterEdit = Get-Http (Get-FrontendPageUrl "connections/$connectionId")
        Assert-True ((Get-LatestTestState $afterEdit.Body) -eq 'untested') 'Changing the server should make the connection untested.'
        Assert-PasswordFieldEmpty $afterEdit.Body

        $null = Send-Form "connections/$connectionId/delete"
        $null = Send-Form "clients/$clientId/delete"
        $script:connectionPasswords += @($wrongPassword, $postgresPassword, $password)
    }

    Test-Case 'legacy credential references require re-entry and migrate only after a successful operation' {
        Ensure-Stack
        Start-PostgresTarget
        $clientCode = New-Code 'CXLEG'
        $createdClient = Send-Form 'clients/new' @{ clientCode = $clientCode; displayName = "Client $clientCode" }
        $clientId = if ($createdClient.Location -match '^/clients/(\d+)$') { $Matches[1] } else { '' }
        $connectionName = New-Code 'CXL'
        $review = Open-WizardReview @{ clientCode = $clientCode; connectionName = $connectionName; databaseEngine = 'PostgreSQL' } `
            @{ serverName = 'postgres-test'; port = ''; databaseName = '' } `
            @{ authenticationMethod = 'Secret'; loginName = 'postgres' }
        $created = Send-WizardStep $review 'save' @{ password = $postgresPassword }
        Assert-True ($created.Status -eq 303 -and $created.Location -match '^/connections/(\d+)$') "Creating the legacy fixture failed: $($created.Status) $(Get-Alert $created.Body)"
        $connectionId = [int]$Matches[1]
        $script:credentialConnectionId = $connectionId
        $script:connectionPasswords += $postgresPassword
        Invoke-QueryBatch "UPDATE [cfg].[Connection] SET [CredentialCiphertext] = NULL, [CredentialRef] = N'env://POSTGRES_TEST_PASSWORD' WHERE [ConnectionId] = $connectionId"

        $missing = Send-Form "connections/$connectionId" @{ password = '' }
        Assert-FormError $missing "A password is needed to test connection '$connectionName'"
        Assert-True (-not $missing.Body.Contains($postgresPassword)) 'A missing-password error must not expose a credential.'
        $legacyState = Invoke-Query "SELECT CONCAT(CASE WHEN [CredentialCiphertext] IS NULL THEN 'no-ciphertext' ELSE 'ciphertext' END, '|', CASE WHEN [CredentialRef] IS NOT NULL THEN 'legacy-reference' ELSE 'no-reference' END) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId"
        Assert-True ($legacyState[0] -eq 'no-ciphertext|legacy-reference') 'A missing password must not alter the legacy marker.'

        $wrongPassword = 'Wrong-Legacy-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
        $script:connectionPasswords += $wrongPassword
        $failed = Send-Form "connections/$connectionId" @{ password = $wrongPassword }
        $script:connectionBodies.Add($failed.Body)
        Assert-True ((Get-TestOutcome $failed.Body).State -eq 'failed') 'An incorrect re-entry should fail without migrating the legacy reference.'
        Assert-True (-not $failed.Body.Contains($wrongPassword) -and -not $failed.Body.Contains($postgresPassword)) 'A failed legacy operation must not expose either password.'
        $legacyState = Invoke-Query "SELECT CONCAT(CASE WHEN [CredentialCiphertext] IS NULL THEN 'no-ciphertext' ELSE 'ciphertext' END, '|', CASE WHEN [CredentialRef] IS NOT NULL THEN 'legacy-reference' ELSE 'no-reference' END) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId"
        Assert-True ($legacyState[0] -eq 'no-ciphertext|legacy-reference') 'A failed operation must retain the legacy marker unchanged.'

        $migrated = Send-Form "connections/$connectionId" @{ password = $postgresPassword }
        $script:connectionBodies.Add($migrated.Body)
        Assert-True ((Get-TestOutcome $migrated.Body).State -eq 'succeeded') "Re-entering the correct password should succeed: $(Get-Alert $migrated.Body)"
        $migratedState = Invoke-Query "SELECT CONCAT(CASE WHEN [CredentialCiphertext] IS NOT NULL AND DATALENGTH([CredentialCiphertext]) > 0 THEN 'encrypted' ELSE 'missing' END, '|', CASE WHEN [CredentialRef] IS NULL THEN 'cleared' ELSE 'legacy-reference' END) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId"
        Assert-True ($migratedState[0] -eq 'encrypted|cleared') 'A successful re-entry should encrypt the password and clear the legacy marker.'
        Assert-True (-not $migrated.Body.Contains($postgresPassword) -and $migrated.Body -notmatch 'credentialCiphertext|credentialRef') 'The migration response must not expose a password, ciphertext, or reference.'

        $reused = Send-Form "connections/$connectionId" @{ password = '' }
        $script:connectionBodies.Add($reused.Body)
        Assert-True ((Get-TestOutcome $reused.Body).State -eq 'succeeded') 'After migration, the saved encrypted password should be used automatically.'
        $null = Send-Form "connections/$connectionId/delete"
        $null = Send-Form "clients/$clientId/delete"
    }

    Test-Case 'missing and malformed encryption keys prevent backend startup' {
        Ensure-Stack
        $missingKeySettings = Get-Settings @{ CONNECTION_CREDENTIAL_ENCRYPTION_KEY = $null }
        $missingKeyConfig = Invoke-Compose -Arguments @('config') -SettingsFile $missingKeySettings
        Assert-True ($missingKeyConfig.ExitCode -ne 0 -and $missingKeyConfig.Output -match 'CONNECTION_CREDENTIAL_ENCRYPTION_KEY') 'Compose configuration should reject a missing encryption key.'

        $malformedKey = 'not-a-64-character-hex-key'
        $malformedSettings = Get-Settings @{ CONNECTION_CREDENTIAL_ENCRYPTION_KEY = $malformedKey }
        try {
            $invalidStart = Invoke-Compose -Arguments @('up', '-d', '--force-recreate', 'backend') -SettingsFile $malformedSettings
            Assert-True ($invalidStart.ExitCode -eq 0) "Compose should create the backend container to check its startup validation: $($invalidStart.Output)"
            $invalidContainer = Get-ContainerId 'backend'
            $invalidLog = Wait-Until {
                $log = (& docker logs --tail 100 $invalidContainer 2>&1 | Out-String)
                if ($log -match 'CONNECTION_CREDENTIAL_ENCRYPTION_KEY must be 64 hexadecimal characters') { $log }
            } 'the malformed-key startup error' 2
            Assert-True (-not $invalidLog.Contains($malformedKey)) 'The startup error must not echo the malformed key.'
        }
        finally {
            $restore = Invoke-Compose -Arguments @('up', '-d', '--force-recreate', 'backend')
            Assert-True ($restore.ExitCode -eq 0) "Restoring the valid key should succeed: $($restore.Output)"
            $null = Wait-Http (Get-BackendUrl) 'the backend restored to its valid key'
            $null = $script:sessions.Remove($ports.FRONTEND_PORT)
            $null = Connect-AppUser
        }
    }

    Test-Case 'schema discovery browses and synchronizes SQL Server and PostgreSQL tables additively' {
        Ensure-Stack
        Start-PostgresTarget

        foreach ($engine in 'SQL Server', 'PostgreSQL') {
            $clientCode = New-Code 'SCDCLI'
            $createdClient = Send-Form 'clients/new' @{ clientCode = $clientCode; displayName = "Client $clientCode" }
            $clientId = if ($createdClient.Location -match '^/clients/(\d+)$') { $Matches[1] } else { '' }
            Assert-True ($clientId -ne '') "Creating the $engine discovery client should succeed, got $($createdClient.Status)."

            $schemaName = New-Code 'SCD'
            $sourceDatabase = if ($engine -eq 'SQL Server') { New-Code 'SCDB' } else { 'postgres' }
            if ($engine -eq 'SQL Server') {
                Invoke-QueryBatch "CREATE DATABASE [$sourceDatabase] COLLATE Latin1_General_100_CS_AS;" 'master'
                Invoke-QueryBatch "CREATE SCHEMA [$schemaName];" $sourceDatabase
                Invoke-QueryBatch @"
CREATE TABLE [$schemaName].[TOne] ([Id] INT NOT NULL PRIMARY KEY, [MutableValue] VARCHAR(40) NOT NULL, [RemovedColumn] VARCHAR(20) NULL);
CREATE TABLE [$schemaName].[TTwo] ([Id] BIGINT NOT NULL PRIMARY KEY, [Amount] DECIMAL(12,2) NULL);
CREATE TABLE [$schemaName].[TThree] ([Id] INT NOT NULL PRIMARY KEY, [Label] NVARCHAR(30) NULL);
"@ $sourceDatabase
                $serverName = 'sqlserver'
                $loginName = 'sa'
                $credential = $password
            }
            else {
                Invoke-PostgresQuery $sourceDatabase @"
CREATE SCHEMA "$schemaName";
CREATE TABLE "$schemaName"."TOne" ("Id" integer PRIMARY KEY, "MutableValue" varchar(40) NOT NULL, "RemovedColumn" varchar(20));
CREATE TABLE "$schemaName"."TTwo" ("Id" bigint PRIMARY KEY, "Amount" numeric(12,2));
CREATE TABLE "$schemaName"."TThree" ("Id" integer PRIMARY KEY, "Label" varchar(30));
"@
                $serverName = 'postgres-test'
                $loginName = 'postgres'
                $credential = $postgresPassword
            }

            $connectionName = New-Code 'SCDCX'
            $serverFields = if ($engine -eq 'SQL Server') {
                @{ serverName = $serverName; port = ''; databaseName = $sourceDatabase; requiresEncryption = 'true'; allowUntrustedCertificate = 'true' }
            }
            else {
                @{ serverName = $serverName; port = ''; databaseName = $sourceDatabase; requiresEncryption = 'false'; allowUntrustedCertificate = 'false' }
            }
            $review = Open-WizardReview @{ clientCode = $clientCode; connectionName = $connectionName; databaseEngine = $engine } `
                $serverFields `
                @{ authenticationMethod = 'Secret'; loginName = $loginName }
            $saved = Send-WizardStep $review 'save' @{ password = $credential }
            Assert-True ($saved.Status -eq 303 -and $saved.Location -match '^/connections/(\d+)$') "Saving the $engine discovery connection failed: $($saved.Status) $(Get-Alert $saved.Body)"
            $connectionId = [int]$Matches[1]
            $script:credentialConnectionId = $connectionId
            $script:connectionPasswords += $credential

            $detail = Get-Http (Get-FrontendPageUrl "connections/$connectionId")
            Assert-True ($detail.Status -eq 200 -and $detail.Body -match ('href="/connections/' + $connectionId + '/tables"[^>]*>\s*Browse tables\s*</a>')) 'The connection detail should link to its table browser.'
            $test = Send-Form "connections/$connectionId" @{ password = $credential }
            $testOutcome = Get-TestOutcome $test.Body
            Assert-True ($test.Status -eq 200 -and $testOutcome.State -eq 'succeeded') "The $engine connection test should succeed before discovery; got status $($test.Status), outcome $($testOutcome.State) $($testOutcome.Category), alert '$(Get-Alert $test.Body)'."
            Assert-PasswordFieldEmpty $test.Body
            $testSnapshot = (Invoke-Query "SELECT CONCAT(COALESCE(CONVERT(VARCHAR(19), [LastTestedTs], 126), 'untested'), '|', COALESCE([LastTestStatus], ''), '|', COALESCE([LastTestFailureCategory], ''), '|', COALESCE([LastTestMessage], '')) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId")[0]
            Assert-True ($testSnapshot -match '\|Succeeded\|') "The $engine connection's successful test should be persisted before discovery."

            $browserPath = "connections/$connectionId/tables"
            $initialBrowser = Get-Http (Get-FrontendPageUrl $browserPath)
            Assert-True ($initialBrowser.Status -eq 200 -and $initialBrowser.Body -match 'data-schema-browser') "The $engine schema browser should open, got $($initialBrowser.Status)."
            Assert-True ($initialBrowser.Body -match '<form[^>]*data-discovery-form[\s\S]*?<button[^>]*>\s*Browse tables\s*</button>') 'The initial Browse tables button should be enabled before any Source or table selection exists.'

            $sourceName = New-Code 'SCDSRC'
            $wrongPassword = 'Wrong-schema-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
            $badBrowse = Send-Form $browserPath @{ intent = 'browse'; password = $wrongPassword }
            Assert-True ($badBrowse.Status -eq 200 -and (Get-Alert $badBrowse.Body) -ne '') "An invalid $engine credential should produce an explicit browse error."
            Assert-True (-not $badBrowse.Body.Contains($wrongPassword)) "The failed $engine browse must not echo its password."
            Assert-PasswordFieldEmpty $badBrowse.Body
            $sourceCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[Source] WHERE [ConnectionId] = $connectionId AND [SourceName] = N'$sourceName'")[0]
            Assert-True ($sourceCount -eq '0') "A failed $engine browse must not create a Source."

            $browse = Send-Form $browserPath @{ intent = 'browse'; password = $credential }
            Assert-True ($browse.Status -eq 200 -and $browse.Body -match 'data-discovery-results') "Browsing the $engine tables should succeed: $(Get-Alert $browse.Body)"
            Assert-True ($browse.Body.Contains($schemaName) -and $browse.Body.Contains('Effective database:') -and $browse.Body.Contains('MutableValue') -and $browse.Body.Contains('RemovedColumn')) "The $engine browser should show its database, schema and discovered columns."
            Assert-True ($browse.Body -match 'name="selectedTable"') 'The discovered tables should have independent selection controls.'

            $newScopes = @{ TOne = 'COMMON'; TTwo = 'ENVIRONMENT' }
            $createdSource = Send-SchemaSync $connectionId $browse.Body $schemaName @('TOne', 'TTwo') $newScopes $credential '' $sourceName
            Assert-True ($createdSource.Status -eq 200 -and $createdSource.Body -match 'Synchronization completed') "The first $engine synchronization should create a Source and import both tables: $(Get-Alert $createdSource.Body)"
            $sourceIdText = (Invoke-Query "SELECT [SourceId] FROM [meta].[Source] WHERE [ConnectionId] = $connectionId AND [SourceName] = N'$sourceName'")[0]
            Assert-True ($sourceIdText -match '^\d+$') "The $engine Source should be persisted after synchronization."
            $sourceId = [int]$sourceIdText
            $tableCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[SourceTable] WHERE [SourceId] = $sourceId AND [SchemaName] = N'$schemaName'")[0]
            $columnCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[SourceColumn] AS c JOIN [meta].[SourceTable] AS t ON t.[SourceTableId] = c.[SourceTableId] WHERE t.[SourceId] = $sourceId AND t.[SchemaName] = N'$schemaName'")[0]
            Assert-True ($tableCount -eq '2' -and $columnCount -eq '5') "The initial $engine import should persist two selected tables and five columns, got $tableCount tables and $columnCount columns."
            $defaultColumnFlags = (Invoke-Query "SELECT CONCAT(SUM(CASE WHEN c.[IsKey] = 1 AND c.[IsSynchronized] = 1 THEN 1 ELSE 0 END), '|', SUM(CASE WHEN c.[IsKey] = 0 AND c.[IsSynchronized] = 0 THEN 1 ELSE 0 END), '|', SUM(CASE WHEN c.[IsKey] = 1 AND c.[IsSynchronized] = 0 THEN 1 ELSE 0 END), '|', SUM(CASE WHEN c.[IsKey] = 0 AND c.[IsSynchronized] = 1 THEN 1 ELSE 0 END)) FROM [meta].[SourceColumn] AS c JOIN [meta].[SourceTable] AS t ON t.[SourceTableId] = c.[SourceTableId] WHERE t.[SourceId] = $sourceId AND t.[SchemaName] = N'$schemaName'")[0]
            Assert-True ($defaultColumnFlags -eq '2|3|0|0') "The initial $engine import should store both keys synchronized and all three non-key columns unsynchronized, got '$defaultColumnFlags'."
            $scopeCounts = (Invoke-Query "SELECT CONCAT(SUM(CASE WHEN [LandingScope] = 'COMMON' THEN 1 ELSE 0 END), '|', SUM(CASE WHEN [LandingScope] = 'ENVIRONMENT' THEN 1 ELSE 0 END)) FROM [meta].[SourceTable] WHERE [SourceId] = $sourceId")[0]
            Assert-True ($scopeCounts -eq '1|1') "The $engine import should persist COMMON and ENVIRONMENT scopes, got '$scopeCounts'."
            Assert-True ($createdSource.Body -match 'Existing tables retain their') 'After creation, the selected Source should be available for subsequent syncs with retained scopes.'

            $chosenColumns = Send-SchemaSync $connectionId $createdSource.Body $schemaName @('TOne', 'TTwo') $newScopes $credential "$sourceId" '' @{ TOne = @('MutableValue'); TTwo = @() }
            Assert-True ($chosenColumns.Status -eq 200 -and $chosenColumns.Body -match '1 columns changed') "The $engine browser should persist a changed non-key synchronization choice."
            $chosenColumnFlags = (Invoke-Query "SELECT CONCAT(MAX(CASE WHEN c.[ColumnName] = N'Id' THEN CONCAT(CONVERT(VARCHAR(1), c.[IsKey]), '|', CONVERT(VARCHAR(1), c.[IsSynchronized])) END), '|', MAX(CASE WHEN c.[ColumnName] = N'MutableValue' THEN CONCAT(CONVERT(VARCHAR(1), c.[IsKey]), '|', CONVERT(VARCHAR(1), c.[IsSynchronized])) END), '|', MAX(CASE WHEN c.[ColumnName] = N'RemovedColumn' THEN CONCAT(CONVERT(VARCHAR(1), c.[IsKey]), '|', CONVERT(VARCHAR(1), c.[IsSynchronized])) END)) FROM [meta].[SourceColumn] AS c JOIN [meta].[SourceTable] AS t ON t.[SourceTableId] = c.[SourceTableId] WHERE t.[SourceId] = $sourceId AND t.[TableName] = N'TOne'")[0]
            Assert-True ($chosenColumnFlags -eq '1|1|0|1|0|0') "The $engine changed choice should be synchronized independently of IsKey, got '$chosenColumnFlags'."
            $sourcesResponse = Get-Http "http://127.0.0.1:$($ports.BACKEND_PORT)/api/connections/$connectionId/sources" -Cookie $script:sessions[$ports.FRONTEND_PORT]
            Assert-True ($sourcesResponse.Status -eq 200) "The $engine source API should return persisted column choices."
            $listedSources = @(ConvertFrom-Json -InputObject $sourcesResponse.Body)
            $listedSource = @($listedSources | Where-Object { $_.sourceId -eq $sourceId }) | Select-Object -First 1
            $listedTable = @($listedSource.tables | Where-Object { $_.schemaName -ceq $schemaName -and $_.tableName -ceq 'TOne' }) | Select-Object -First 1
            $listedColumn = @($listedTable.columns | Where-Object { $_.columnName -ceq 'MutableValue' }) | Select-Object -First 1
            Assert-True ($listedColumn -and $listedColumn.isSynchronized -eq $true) "The $engine source API should return the saved MutableValue synchronization choice."

            $repeat = Send-SchemaSync $connectionId $chosenColumns.Body $schemaName @('TOne', 'TTwo') $newScopes $credential "$sourceId" ''
            Assert-True ($repeat.Status -eq 200 -and $repeat.Body -match 'No metadata changes were needed' -and $repeat.Body -match '0 tables added, 0 tables changed, 0 columns added and 0 columns changed') "An identical $engine synchronization should be a no-op."

            $addThird = Send-SchemaSync $connectionId $repeat.Body $schemaName @('TThree') @{ TThree = 'COMMON' } $credential "$sourceId" ''
            Assert-True ($addThird.Status -eq 200 -and $addThird.Body -match 'Synchronization completed') "A second $engine sync should add the previously unchecked table."
            $tableCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[SourceTable] WHERE [SourceId] = $sourceId AND [SchemaName] = N'$schemaName'")[0]
            Assert-True ($tableCount -eq '3') "The $engine Source should now hold three tables."

            if ($engine -eq 'SQL Server') {
                Invoke-QueryBatch "DROP TABLE [$schemaName].[TThree];" $sourceDatabase
            }
            else {
                Invoke-PostgresQuery $sourceDatabase "DROP TABLE `"$schemaName`".`"TThree`";"
            }
            $freshBrowse = Send-Form $browserPath @{ intent = 'browse'; password = $credential }
            Assert-True ($freshBrowse.Status -eq 200 -and $freshBrowse.Body -notmatch [regex]::Escape("$schemaName.TThree")) "The dropped $engine table should be absent from a fresh discovery."
            $sourcesAfterBrowse = Get-Http "http://127.0.0.1:$($ports.BACKEND_PORT)/api/connections/$connectionId/sources" -Cookie $script:sessions[$ports.FRONTEND_PORT]
            Assert-True ($sourcesAfterBrowse.Status -eq 200) "The $engine source API should continue returning saved choices after a fresh browse."
            $listedAfterBrowse = @(ConvertFrom-Json -InputObject $sourcesAfterBrowse.Body | Where-Object { $_.sourceId -eq $sourceId }) | Select-Object -First 1
            $tableAfterBrowse = @($listedAfterBrowse.tables | Where-Object { $_.schemaName -ceq $schemaName -and $_.tableName -ceq 'TOne' }) | Select-Object -First 1
            $columnAfterBrowse = @($tableAfterBrowse.columns | Where-Object { $_.columnName -ceq 'MutableValue' }) | Select-Object -First 1
            Assert-True ($columnAfterBrowse -and $columnAfterBrowse.isSynchronized -eq $true) "The $engine saved non-key choice should remain available after browsing fresh schema."
            $preserveAbsent = Send-SchemaSync $connectionId $freshBrowse.Body $schemaName @('TOne', 'TTwo') $newScopes $credential "$sourceId" ''
            Assert-True ($preserveAbsent.Status -eq 200 -and $preserveAbsent.Body -match 'No metadata changes were needed') "Syncing two $engine tables must not change absent metadata."
            $tableCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[SourceTable] WHERE [SourceId] = $sourceId AND [SchemaName] = N'$schemaName'")[0]
            $absentCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[SourceTable] WHERE [SourceId] = $sourceId AND [SchemaName] = N'$schemaName' AND [TableName] = N'TThree'")[0]
            Assert-True ($tableCount -eq '3' -and $absentCount -eq '1') "The absent $engine table should remain in metadata after synchronization."

            if ($engine -eq 'SQL Server') {
                Invoke-QueryBatch "ALTER TABLE [$schemaName].[TOne] ALTER COLUMN [MutableValue] NVARCHAR(80) NOT NULL; ALTER TABLE [$schemaName].[TOne] DROP COLUMN [RemovedColumn];" $sourceDatabase
                $expectedType = 'nvarchar(80)'
            }
            else {
                Invoke-PostgresQuery $sourceDatabase "ALTER TABLE `"$schemaName`".`"TOne`" ALTER COLUMN `"MutableValue`" TYPE varchar(80); ALTER TABLE `"$schemaName`".`"TOne`" DROP COLUMN `"RemovedColumn`";"
                $expectedType = 'character varying(80)'
            }
            $changedBrowse = Send-Form $browserPath @{ intent = 'browse'; password = $credential }
            Assert-True ($changedBrowse.Status -eq 200 -and $changedBrowse.Body.Contains($expectedType) -and $changedBrowse.Body -notmatch 'Column</th>\s*<th[^>]*>Type</th>[\s\S]*RemovedColumn') "The refreshed $engine discovery should show the changed type and omit the dropped column."
            $refresh = Send-SchemaSync $connectionId $changedBrowse.Body $schemaName @('TOne', 'TTwo') $newScopes $credential "$sourceId" ''
            Assert-True ($refresh.Status -eq 200 -and $refresh.Body -match '1 tables changed' -and $refresh.Body -match '1 columns changed') "The changed $engine definition should refresh exactly one table and one column."
            $changedTypeCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[SourceColumn] AS c JOIN [meta].[SourceTable] AS t ON t.[SourceTableId] = c.[SourceTableId] WHERE t.[SourceId] = $sourceId AND t.[TableName] = N'TOne' AND c.[ColumnName] = N'MutableValue' AND c.[DataType] = N'$expectedType'")[0]
            $retainedColumnCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[SourceColumn] AS c JOIN [meta].[SourceTable] AS t ON t.[SourceTableId] = c.[SourceTableId] WHERE t.[SourceId] = $sourceId AND t.[TableName] = N'TOne' AND c.[ColumnName] = N'RemovedColumn'")[0]
            Assert-True ($changedTypeCount -eq '1' -and $retainedColumnCount -eq '1') "The changed $engine column should update while the absent column remains recorded."
            $finalScopes = (Invoke-Query "SELECT CONCAT(SUM(CASE WHEN [LandingScope] = 'COMMON' THEN 1 ELSE 0 END), '|', SUM(CASE WHEN [LandingScope] = 'ENVIRONMENT' THEN 1 ELSE 0 END)) FROM [meta].[SourceTable] WHERE [SourceId] = $sourceId")[0]
            Assert-True ($finalScopes -eq '2|1') "The $engine synchronization should retain existing table scopes."

            $rollbackSourceName = New-Code 'SCDRB'
            Invoke-QueryBatch @"
CREATE TRIGGER [meta].[TR_SchemaDiscoveryRollbackProbe]
ON [meta].[SourceColumn]
AFTER INSERT
AS
BEGIN
    THROW 52000, 'Schema discovery rollback verification.', 1;
END
"@
            try {
                $rollback = Send-SchemaSync $connectionId $refresh.Body $schemaName @('TOne') @{ TOne = 'COMMON' } $credential '' $rollbackSourceName
    Assert-True ($rollback.Status -eq 200 -and (Get-Alert $rollback.Body) -ne '') "A metadata failure during column insertion should be shown as an error; got status $($rollback.Status) and alert '$(Get-Alert $rollback.Body)'."
                Assert-True (-not $rollback.Body.Contains($credential)) 'A failed synchronization must not echo its credential.'
                Assert-PasswordFieldEmpty $rollback.Body
            }
            finally {
                Invoke-QueryBatch 'DROP TRIGGER [meta].[TR_SchemaDiscoveryRollbackProbe];'
            }
            $rollbackSourceCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[Source] WHERE [ConnectionId] = $connectionId AND [SourceName] = N'$rollbackSourceName'")[0]
            $rollbackTableCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[SourceTable] AS t JOIN [meta].[Source] AS s ON s.[SourceId] = t.[SourceId] WHERE s.[ConnectionId] = $connectionId AND s.[SourceName] = N'$rollbackSourceName'")[0]
            $rollbackColumnCount = (Invoke-Query "SELECT COUNT(*) FROM [meta].[SourceColumn] AS c JOIN [meta].[SourceTable] AS t ON t.[SourceTableId] = c.[SourceTableId] JOIN [meta].[Source] AS s ON s.[SourceId] = t.[SourceId] WHERE s.[ConnectionId] = $connectionId AND s.[SourceName] = N'$rollbackSourceName'")[0]
            Assert-True ($rollbackSourceCount -eq '0' -and $rollbackTableCount -eq '0' -and $rollbackColumnCount -eq '0') "The failed $engine synchronization must roll back the new Source, tables and columns."

            $finalTestSnapshot = (Invoke-Query "SELECT CONCAT(COALESCE(CONVERT(VARCHAR(19), [LastTestedTs], 126), 'untested'), '|', COALESCE([LastTestStatus], ''), '|', COALESCE([LastTestFailureCategory], ''), '|', COALESCE([LastTestMessage], '')) FROM [cfg].[Connection] WHERE [ConnectionId] = $connectionId")[0]
            $finalDetail = Get-Http (Get-FrontendPageUrl "connections/$connectionId")
            Assert-True ($finalTestSnapshot -ceq $testSnapshot -and (Get-LatestTestState $finalDetail.Body) -eq 'succeeded') "Browsing and synchronizing $engine tables must leave the latest connection test unchanged."
        }
    }

    Test-Case 'no connection test password appears in a page or a container log' {
        Ensure-Stack
        $passwords = @($script:connectionPasswords) + @($password, $postgresPassword) | Where-Object { $_ } | Select-Object -Unique
        Assert-True ($script:connectionBodies.Count -gt 0) 'The connection checks should have run first.'
        foreach ($body in $script:connectionBodies) {
            foreach ($secret in $passwords) { Assert-True (-not $body.Contains($secret)) 'A page sent a test password back.' }
        }
        foreach ($service in 'backend', 'frontend') {
            $logs = (Invoke-Compose -Arguments @('logs', '--no-color', $service)).Output
            foreach ($secret in $passwords) { Assert-True (-not $logs.Contains($secret)) "The $service log holds a test password." }
        }
    }

    Test-Case 'deleting a record that still has dependants is refused with the reason' {
        Ensure-Stack
        $clientCode = New-Code 'REF'
        $createdClient = Send-Form 'clients/new' @{ clientCode = $clientCode; displayName = "Client $clientCode" }
        $clientId = if ($createdClient.Location -match '^/clients/(\d+)$') { $Matches[1] } else { '' }
        Assert-True ($clientId -ne '') "Creating the referenced client should redirect to it, got $($createdClient.Status) $($createdClient.Location)."
        $serverName = New-Code 'SRV'
        $createdServer = Send-Form 'servers/new' @{ clientCode = $clientCode; serverName = $serverName }
        Assert-True ($createdServer.Status -eq 303) "Creating the referenced server should redirect, got $($createdServer.Status)."
        $databaseName = New-Code 'DB'
        $createdDatabase = Send-Form 'client-databases/new' @{ clientCode = $clientCode; databaseName = $databaseName; databaseRole = 'WAREHOUSE'; environmentCode = 'DEV' }
        $databaseId = if ($createdDatabase.Location -match '^/client-databases/(\d+)$') { $Matches[1] } else { '' }
        Assert-True ($databaseId -ne '') "Creating the referenced database should redirect to it, got $($createdDatabase.Status) $($createdDatabase.Location)."
        $connectionName = New-Code 'CX'
        $review = Open-WizardReview @{ clientCode = $clientCode; connectionName = $connectionName; databaseEngine = 'SQL Server' } `
            @{ serverName = $serverName; port = ''; databaseName = $databaseName; requiresEncryption = 'true' } `
            @{ authenticationMethod = 'Integrated'; loginName = '' }
        $createdConnection = Send-WizardStep $review 'save'
        $connectionId = if ($createdConnection.Location -match '^/connections/(\d+)$') { $Matches[1] } else { '' }
        Assert-True ($connectionId -ne '') "Creating the referenced connection should redirect to it, got $($createdConnection.Status) $($createdConnection.Location)."

        $clientRefusal = Send-Form "clients/$clientId/delete"
        Assert-FormError $clientRefusal ("Client '$clientCode' still has the server '$serverName', databases '$databaseName', connections '$connectionName' recorded. Remove them before removing the client.")
        $serverRefusal = Send-Form "servers/$clientId/delete"
        Assert-FormError $serverRefusal ("Server '$serverName' of client '$clientCode' still has databases '$databaseName', connections '$connectionName' recorded. Remove them before removing the server.")

        $removed = Send-Form "connections/$connectionId/delete"
        Assert-True ($removed.Status -eq 303) "Removing the connection first should succeed, got $($removed.Status) $($removed.Location)."
        $removed = Send-Form "client-databases/$databaseId/delete"
        Assert-True ($removed.Status -eq 303) "Removing the database next should succeed, got $($removed.Status) $($removed.Location)."
        $removed = Send-Form "servers/$clientId/delete"
        Assert-True ($removed.Status -eq 303) "Removing the server next should succeed, got $($removed.Status) $($removed.Location)."
        $removed = Send-Form "clients/$clientId/delete"
        Assert-True ($removed.Status -eq 303 -and $removed.Location -eq '/clients') "Removing the unreferenced client should succeed, got $($removed.Status) $($removed.Location)."
    }

    Test-Case 'environments can only be edited, never created or deleted' {
        Ensure-Stack
        $list = Get-Http (Get-FrontendPageUrl 'environments')
        Assert-True ($list.Status -eq 200) "The environments list should answer 200, got $($list.Status)."
        $actions = @([regex]::Matches($list.Body, '<form[^>]*action="([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
        $others = @($actions | Where-Object { $_ -ne '/logout' })
        Assert-True ($others.Count -eq 0) "The environments list should offer no action besides sign-out, found: $($others -join ', ')."
        Assert-True ($list.Body -notmatch 'href="/environments/new"' -and $list.Body -notmatch 'href="/environments/[A-Z]+/delete"') 'The environments list should offer no create or delete link.'
        $devPosition = $list.Body.IndexOf('data-environment-code="DEV"')
        $qaPosition = $list.Body.IndexOf('data-environment-code="QA"')
        $prodPosition = $list.Body.IndexOf('data-environment-code="PROD"')
        Assert-True ($devPosition -gt 0 -and $qaPosition -gt $devPosition -and $prodPosition -gt $qaPosition) 'The environments should be listed in sort order: DEV, QA, PROD.'
        Assert-True ($list.Body -match 'href="/environments/DEV/edit"') 'The environments list should link to the edit page.'
        foreach ($path in 'environments/new', 'environments/DEV/delete') {
            $missing = Get-Http (Get-FrontendPageUrl $path)
            Assert-True ($missing.Status -eq 404) "/$path should not exist, got $($missing.Status)."
        }
        $editPage = Get-Http (Get-FrontendPageUrl 'environments/DEV/edit')
        Assert-True ($editPage.Status -eq 200 -and $editPage.Body -match '<form method="post" action="/environments/DEV/edit"') 'The environment edit page should post to its own address.'
        Assert-True ($editPage.Body.Contains('name="environmentName"') -and $editPage.Body.Contains('name="sortOrder"')) 'The environment edit page should offer the name and sort order fields.'

        $original = ((Invoke-Query "SELECT [EnvironmentName] + '|' + CAST([SortOrder] AS VARCHAR(3)) FROM cfg.Environment WHERE EnvironmentCode = 'DEV'")[0]) -split '\|', 2
        try {
            $editedName = 'Development (verification)'
            $saved = Send-Form 'environments/DEV/edit' @{ environmentName = $editedName; sortOrder = '10' }
            Assert-True ($saved.Status -eq 303 -and $saved.Location -eq '/environments/DEV') "Saving the environment should redirect to its page, got $($saved.Status) $($saved.Location)."
            $detail = Get-Http (Get-FrontendPageUrl 'environments/DEV')
            Assert-True ($detail.Status -eq 200 -and $detail.Body -match 'data-record="environment"' -and $detail.Body.Contains($editedName)) 'The environment page should show the new name.'
            $reordered = Get-Http (Get-FrontendPageUrl 'environments')
            Assert-True ($reordered.Body.IndexOf('data-environment-code="DEV"') -gt $reordered.Body.IndexOf('data-environment-code="PROD"')) 'A higher sort order should move the environment last.'
            $duplicate = Send-Form 'environments/DEV/edit' @{ environmentName = $editedName; sortOrder = '2' }
            Assert-FormError $duplicate "Sort order 2 is already used by environment 'QA'."
        }
        finally {
            $restored = Send-Form 'environments/DEV/edit' @{ environmentName = $original[0]; sortOrder = $original[1] }
            Assert-True ($restored.Status -eq 303) "Restoring the environment should succeed, got $($restored.Status) $($restored.Location)."
        }
    }

    Test-Case 'the new settings are documented in the settings example' {
        $example = Get-Content (Join-Path $repo '.env.example') -Raw
        foreach ($setting in 'BACKEND_PORT', 'FRONTEND_PORT') {
            Assert-True ($example -match "(?m)^#\s*$setting=\d+") "$setting should be listed, commented out, with its default."
        }
        Assert-True ($example -match '(?m)^CONNECTION_CREDENTIAL_ENCRYPTION_KEY=$' -and $example -match '64-character hexadecimal') 'The required encryption key should be documented as a 32-byte hexadecimal value.'
    }

    Test-Case 'no password or encryption key is in the repository files or images' {
        Ensure-Stack
        $secrets = @($password, $script:dbAppPassword, $script:appUser.Password, $script:credentialEncryptionKey)
        $real = Get-EnvFileValue 'MSSQL_SA_PASSWORD'
        if ($real) { $secrets += $real }
        $realApp = Get-EnvFileValue 'MARYAM_APP_PASSWORD'
        if ($realApp) { $secrets += $realApp }
        $realKey = Get-EnvFileValue 'CONNECTION_CREDENTIAL_ENCRYPTION_KEY'
        if ($realKey) { $secrets += $realKey }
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
