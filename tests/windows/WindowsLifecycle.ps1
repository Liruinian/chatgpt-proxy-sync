# No live Run key, environment changes, real logs, or background process.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\windows\src\ProxySync.ps1')
$CpsHome = Join-Path ([IO.Path]::GetTempPath()) ("Cps test " + [guid]::NewGuid().ToString('N'))
$CpsMarker = Join-Path $CpsHome '.managed'
$CpsSignal = 'ChatGPTProxySync.Test.' + [guid]::NewGuid().ToString('N')
$CpsCommand = 'mock-watch'
$test = @{Run=$null; Up=$false; Fail=$true; Env=@{}}
function Get-CpsStartup { $test.Run }
function Set-CpsStartup([bool] $Enable) { $test.Run = if ($Enable) { $CpsCommand } else { $null } }
function Start-CpsWatcher { if ($test.Fail) { throw 'Simulated failure' }; $test.Up = $true }
function Stop-CpsWatcher { $test.Up = $false }
function Test-CpsWatcher { $test.Up }
function Get-CpsConnectionSummary { [pscustomobject]@{AtUtc=$null} }
function Get-CpsUserValue([string] $Name) { $test.Env[$Name] }
function Get-CpsMachineValue([string] $Name) { return $null }
function Set-CpsUserValue([string] $Name, $Value) {
    if ($null -eq $Value) { $test.Env.Remove($Name) } else { $test.Env[$Name] = $Value }
}
function Get-CpsProxy { Resolve-CpsProxySettings -Settings @{ProxyEnable=1;ProxyServer='localhost:7897'} }
function Test-CpsPort { return $true }
function Send-CpsEnvironmentChange {}

$Action = 'Install'
$failed = $false
try { Invoke-CpsCommand } catch {
    if ($_.Exception.Message -ne 'Simulated failure') { throw }
    $failed = $true
}
if (-not $failed -or $test.Run -or $test.Env.Count -or (Test-Path -LiteralPath $CpsHome)) {
    throw 'Rollback did not clean up'
}
$test.Fail = $false
Invoke-CpsCommand 6>$null
Invoke-CpsCommand 6>$null
if (-not (Test-CpsInstalled) -or $test.Run -cne $CpsCommand -or -not $test.Up -or $test.Env.Count -ne 4) {
    throw 'Install or reinstall failed'
}
foreach ($file in $CpsFiles) {
    $source = Join-Path $PSScriptRoot "..\..\windows\src\$file"
    if ([IO.File]::ReadAllText((Join-Path $CpsHome $file)) -cne [IO.File]::ReadAllText($source)) {
        throw "Installed copy differs for $file"
    }
}
$test.Env.HTTPS_PROXY='http://localhost:9000'
$Action='Uninstall'
Invoke-CpsCommand 6>$null
Invoke-CpsCommand 6>$null
if ($test.Run -or $test.Up -or (Test-Path -LiteralPath $CpsHome) -or
    $test.Env.Count -ne 1 -or $test.Env.HTTPS_PROXY -ne 'http://localhost:9000') {
    throw 'Uninstall did not preserve the external value'
}
'Windows install, reinstall, rollback and uninstall tests passed.'
