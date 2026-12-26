# Use a disposable ownership directory and in-memory doubles for every OS operation.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\windows\src\ProxyEnvironment.ps1')

$CpsHome = Join-Path ([IO.Path]::GetTempPath()) ('cps test ' + [guid]::NewGuid().ToString('N'))
$proxy = [pscustomobject]@{
    Mode = 'active'
    HttpUrl = 'http://127.0.0.1:7897'
    HttpsUrl = 'http://127.0.0.1:7897'
    NoProxy = 'localhost,127.0.0.1'
}
$fixture = @{
    User = @{}; Machine = @{}; Proxy = $proxy
    Offline = ''; FailOnce = ''; Writes = 0; Notifications = 0; Steps = 0
}
function Get-CpsProxy { return $fixture.Proxy }
function Test-CpsPort([string] $Url) { return $Url -cne $fixture.Offline }
function Get-CpsUserValue([string] $Name) { return $fixture.User[$Name] }
function Get-CpsMachineValue([string] $Name) { return $fixture.Machine[$Name] }
function Send-CpsEnvironmentChange { $fixture.Notifications++ }
function Set-CpsUserValue([string] $Name, $Value) {
    if ($Name -notin 'HTTP_PROXY', 'HTTPS_PROXY', 'NO_PROXY', 'NODE_USE_ENV_PROXY') {
        throw "Unexpected key $Name"
    }
    if ($fixture.FailOnce -eq $Name) {
        $fixture.FailOnce = ''
        throw 'Simulated registry write failure'
    }
    $fixture.Writes++
    if ($null -eq $Value) { $fixture.User.Remove($Name) }
    else { $fixture.User[$Name] = $Value }
}

function Assert-CpsEnvironmentTest([bool] $Condition, [string] $Description) {
    if (-not $Condition) { throw "Step $($fixture.Steps) failed: $Description" }
}
function Invoke-CpsEnvironmentTest([string] $Expected) {
    $fixture.Steps++
    $plan = Sync-CpsEnvironment
    Assert-CpsEnvironmentTest ($plan.Mode -ceq $Expected) "Expected $Expected, got $($plan.Mode)"
    return $plan
}
function Assert-CpsEmptyTest {
    Assert-CpsEnvironmentTest ($fixture.User.Count -eq 0) 'Unexpected remaining user values'
    Assert-CpsEnvironmentTest ([IO.Directory]::GetFiles($CpsHome).Length -eq 0) 'Ownership record left behind'
}

$null = New-Item -Path $CpsHome -ItemType Directory
try {
    $null = Invoke-CpsEnvironmentTest active
    Assert-CpsEnvironmentTest ($fixture.User.HTTP_PROXY -ceq $proxy.HttpUrl -and
        $fixture.User.HTTPS_PROXY -ceq $proxy.HttpsUrl -and $fixture.User.NODE_USE_ENV_PROXY -ceq '1' -and
        $fixture.User.NO_PROXY -ceq $proxy.NoProxy) 'Initial values differ'
    $null = Invoke-CpsEnvironmentTest active
    Assert-CpsEnvironmentTest ($fixture.Writes -eq 4 -and $fixture.Notifications -eq 1) 'Redundant update'

    $proxy.HttpUrl = 'http://localhost:7898'
    $proxy.HttpsUrl = 'http://localhost:7899'
    $null = Invoke-CpsEnvironmentTest active
    Assert-CpsEnvironmentTest ($fixture.User.HTTP_PROXY -ceq $proxy.HttpUrl -and
        $fixture.User.HTTPS_PROXY -ceq $proxy.HttpsUrl -and $fixture.Writes -eq 6 -and
        $fixture.Notifications -eq 2) 'Distinct HTTP and HTTPS ports'
    $proxy.Mode = 'invalid'
    $null = Invoke-CpsEnvironmentTest invalid
    Assert-CpsEnvironmentTest ($fixture.Writes -eq 6 -and $fixture.User.Count -eq 4) 'Invalid snapshot changed state'
    $proxy.Mode = 'off'
    $null = Invoke-CpsEnvironmentTest off
    Assert-CpsEmptyTest

    $proxy.Mode = 'active'
    foreach ($url in $proxy.HttpUrl, $proxy.HttpsUrl) {
        $fixture.Offline = ''
        $null = Invoke-CpsEnvironmentTest active
        $fixture.Offline = $url
        $null = Invoke-CpsEnvironmentTest offline
        Assert-CpsEmptyTest
    }
    $fixture.Offline = ''
    $null = Invoke-CpsEnvironmentTest active
    $proxy.Mode = 'unsupported'
    $null = Invoke-CpsEnvironmentTest unsupported
    Assert-CpsEmptyTest

    # Equal existing values must never become ours. User bypass wins over machine bypass.
    $proxy.Mode = 'active'
    $fixture.User.HTTP_PROXY = $proxy.HttpUrl
    $fixture.User.NO_PROXY = 'private.example'
    $fixture.Machine.NODE_USE_ENV_PROXY = '1'
    $fixture.Machine.NO_PROXY = 'machine.example'
    $plan = Invoke-CpsEnvironmentTest active
    Assert-CpsEnvironmentTest ($plan.ExternalBypass -and $plan.Desired.Count -eq 1 -and
        $fixture.User.NO_PROXY -ceq 'private.example' -and
        -not $fixture.User.ContainsKey('NODE_USE_ENV_PROXY')) 'Existing variables shadowed'
    Set-CpsPlan @{}
    Assert-CpsEnvironmentTest ($fixture.User.Count -eq 2 -and $fixture.User.HTTP_PROXY -ceq $proxy.HttpUrl -and
        $fixture.User.NO_PROXY -ceq 'private.example') 'External values removed'
    $fixture.User.Clear()
    $plan = Invoke-CpsEnvironmentTest active
    Assert-CpsEnvironmentTest ($plan.ExternalBypass -and -not $fixture.User.ContainsKey('NO_PROXY')) 'Machine bypass hidden'

    $fixture.Machine.HTTPS_PROXY = 'http://other.invalid:1234'
    $plan = Invoke-CpsEnvironmentTest conflict
    Assert-CpsEnvironmentTest ($plan.Conflicts -contains 'HTTPS_PROXY' -and
        $fixture.Machine.HTTPS_PROXY -ceq 'http://other.invalid:1234') 'Machine conflict ignored'
    Assert-CpsEmptyTest
    $fixture.Machine.Clear()
    $null = Invoke-CpsEnvironmentTest active
    $fixture.User.HTTPS_PROXY = 'http://localhost:8000'
    $plan = Invoke-CpsEnvironmentTest conflict
    Assert-CpsEnvironmentTest ($plan.Conflicts -contains 'HTTPS_PROXY' -and $fixture.User.Count -eq 1 -and
        $fixture.User.HTTPS_PROXY -ceq 'http://localhost:8000') 'Manual edit overwritten'
    $fixture.User.Clear()
    Assert-CpsEmptyTest

    # A failed second write must clean up both the first value and any pending records.
    $fixture.FailOnce = 'HTTPS_PROXY'
    $caught = $false
    try { $null = Invoke-CpsEnvironmentTest active }
    catch {
        if ($_.Exception.Message -cne 'Simulated registry write failure') { throw }
        $caught = $true
    }
    Assert-CpsEnvironmentTest $caught 'Write failure not reported'
    Assert-CpsEmptyTest

    # Stop before HTTP write and after HTTPS write, then change the port again.
    $null = Invoke-CpsEnvironmentTest active
    $interrupted = 'http://localhost:9100'
    foreach ($key in 'HTTP_PROXY', 'HTTPS_PROXY') {
        [IO.File]::WriteAllText((Join-Path $CpsHome "$key.pending"), $interrupted)
    }
    $fixture.User.HTTPS_PROXY = $interrupted
    $proxy.HttpUrl = $proxy.HttpsUrl = 'http://localhost:9200'
    $null = Invoke-CpsEnvironmentTest active
    Assert-CpsEnvironmentTest ($fixture.User.HTTP_PROXY -ceq $proxy.HttpUrl -and
        $fixture.User.HTTPS_PROXY -ceq $proxy.HttpsUrl -and
        [IO.Directory]::GetFiles($CpsHome, '*.pending').Length -eq 0) 'Interrupted update not recovered'
    $fixture.User.NODE_USE_ENV_PROXY = '0'
    Set-CpsPlan @{}
    Assert-CpsEnvironmentTest ($fixture.User.Count -eq 1 -and $fixture.User.NODE_USE_ENV_PROXY -ceq '0') 'Manual flag edit lost on uninstall'
    $fixture.User.Clear()
    Assert-CpsEmptyTest
    Write-Output "Windows environment passed $($fixture.Steps) steps in PowerShell $($PSVersionTable.PSVersion)."
} finally {
    foreach ($key in 'HTTP_PROXY', 'HTTPS_PROXY', 'NO_PROXY', 'NODE_USE_ENV_PROXY') {
        foreach ($suffix in '.value', '.pending') {
            [IO.File]::Delete((Join-Path $CpsHome ($key + $suffix)))
        }
    }
    [IO.Directory]::Delete($CpsHome, $false)
}
