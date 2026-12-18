<#
Installs the real Windows agent as a service against a local server, updates it, and uninstalls it.
Expects a published server in .\srv with the agent package in srv\wwwroot\Content.
Needs an elevated session and Python (for reading SQLite).  Meant for a throwaway CI machine.
#>
$ErrorActionPreference = 'Stop'
$brand = ([xml](Get-Content branding\Brand.props -Raw)).Project.PropertyGroup
$slug = $brand.BrandSlug
$url = 'http://localhost:5000'
$db = "$PWD\srv\AppData\server.db"
$info = "$env:ProgramFiles\$slug\ConnectionInfo.json"
$orgId = [guid]::NewGuid().ToString()

function Invoke-Sql($query) {
    $result = python -c "import sqlite3,sys; c=sqlite3.connect(sys.argv[1],timeout=20); r=c.execute(sys.argv[2]).fetchall(); c.commit(); print('\n'.join('|'.join(map(str,x)) for x in r))" $db $query
    if ($LASTEXITCODE) { throw "SQL failed: $query" }
    $result
}
function Wait-For($description, [scriptblock]$check) {
    for ($i = 0; $i -lt 45; $i++) { if (& $check) { Write-Host "PASS $description"; return }; Start-Sleep 2 }
    throw "Timed out: $description"
}
function Assert($description, $condition) { if (!$condition) { throw "FAILED: $description" }; Write-Host "PASS $description" }
function Invoke-Installer([string[]]$extra) {
    powershell.exe -ExecutionPolicy Bypass -File "$env:TEMP\Install-Agent.ps1" -Quiet @extra
    if ($LASTEXITCODE) { throw "Installer exited with $LASTEXITCODE" }
}

$env:ASPNETCORE_ENVIRONMENT = 'Production'
$env:ASPNETCORE_HTTP_PORTS = '5000'
$server = Start-Process dotnet 'RemoteServer.dll' -WorkingDirectory "$PWD\srv" -PassThru -RedirectStandardOutput server.log -RedirectStandardError server.err
try {
    Wait-For 'server starts' { try { (Invoke-WebRequest "$url/api/healthcheck" -UseBasicParsing).StatusCode -eq 204 } catch { $false } }
    Invoke-Sql "insert into Organizations (ID, OrganizationName, IsDefaultOrganization) values ('$orgId', 'Test', 1)"

    Invoke-WebRequest "$url/api/ClientDownloads/WindowsInstaller/$orgId" -OutFile "$env:TEMP\Install-Agent.ps1"
    Invoke-Installer @('-DeviceAlias', 'TestAlias')
    Wait-For 'service is running' { (Get-Service "${slug}_Service").Status -eq 'Running' }
    Wait-For 'agent enrolls' { (Invoke-Sql 'select Alias, IsOnline, length(SecretHash) from Devices') -eq 'TestAlias|1|64' }

    $who = (Get-Acl $info).Access.IdentityReference.Value | Sort-Object -Unique
    Assert "credentials are limited to SYSTEM and Administrators ($($who -join ', '))" (($who -join ';') -eq 'BUILTIN\Administrators;NT AUTHORITY\SYSTEM')

    $before = Get-Content $info -Raw | ConvertFrom-Json
    Invoke-Sql 'update Devices set IsOnline = 0'
    Invoke-Installer @()
    Wait-For 'agent reconnects after an update' { (Invoke-Sql 'select Alias, IsOnline, length(SecretHash) from Devices') -eq 'TestAlias|1|64' }
    $after = Get-Content $info -Raw | ConvertFrom-Json
    Assert 'update keeps the device identity' ($before.DeviceID -eq $after.DeviceID -and $before.DeviceSecret -eq $after.DeviceSecret)

    Assert 'desktop client is installed with the agent' (Test-Path "$env:ProgramFiles\$slug\Desktop\${slug}_Desktop.exe")
    Assert 'desktop client carries the brand' ((Get-Item "$env:ProgramFiles\$slug\Desktop\${slug}_Desktop.exe").VersionInfo.ProductName -like "$($brand.BrandName)*")

    Invoke-Installer @('-Uninstall')
    Assert 'uninstall removes the service and files' (!(Get-Service "${slug}_Service" -ErrorAction SilentlyContinue) -and !(Test-Path $info))
}
catch {
    Get-Content server.log, server.err -Tail 60 -ErrorAction SilentlyContinue
    Get-ChildItem "$env:ProgramData\$slug\Logs" -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { Get-Content $_ -Tail 60 }
    throw
}
finally { Stop-Process -Id $server.Id -Force -ErrorAction SilentlyContinue }
