# All inputs are synthetic. No Pester module or registry access is required.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\windows\src\ProxySettings.ps1')

$script:caseCount = 0
function Assert-CpsProxyCase {
    param($InputSettings, $Mode, $Http = '', $Https = '', $Bypass = '')
    $script:caseCount++
    $actual = Resolve-CpsProxySettings -Settings $InputSettings
    if ($Mode -eq 'active') {
        if (-not $Https) { $Https = $Http }
        $Bypass = 'localhost,127.0.0.1,::1,[::1],.local,loopback' + $Bypass
    }
    if ($actual.Mode -cne $Mode -or $actual.HttpUrl -cne $Http -or
        $actual.HttpsUrl -cne $Https -or $actual.NoProxy -cne $Bypass) {
        throw "Parser case $script:caseCount expected $Mode / $Http / $Https / $Bypass. Got $actual"
    }
}

$localUrl = 'http://127.0.0.1:7897'
Assert-CpsProxyCase $null invalid
Assert-CpsProxyCase @{} off
Assert-CpsProxyCase @{ProxyEnable = 0; ProxyServer = '127.0.0.1:7890'} off
Assert-CpsProxyCase @{ProxyEnable = 0; AutoDetect = 1; AutoConfigURL = 'http://pac.invalid'} unsupported
Assert-CpsProxyCase @{ProxyEnable = 1; AutoConfigURL = 'http://pac.invalid'; ProxyServer = '127.0.0.1:7890'} unsupported
Assert-CpsProxyCase @{ProxyEnable = 'x'} invalid
Assert-CpsProxyCase @{ProxyEnable = 1} invalid
Assert-CpsProxyCase ([pscustomobject]@{ProxyEnable = 1; AutoDetect = 1; ProxyServer = '127.0.0.1:7897'}) active $localUrl
Assert-CpsProxyCase @{ProxyEnable = 1; ProxyServer = '  http://LOCALHOST:1/  '} active 'http://localhost:1'
Assert-CpsProxyCase @{ProxyEnable = '1'; ProxyServer = 'https = LOCALHOST:65535;'} active 'http://localhost:65535'
Assert-CpsProxyCase @{ProxyEnable = 1; ProxyServer = 'HTTP=127.0.0.1:7897; HTTPS=http://[::1]:8080;socks=localhost:1080'} active $localUrl 'http://[::1]:8080'
Assert-CpsProxyCase @{ProxyEnable = 1; ProxyServer = 'http = 127.0.0.1:7897 https=localhost:8080'} active $localUrl 'http://localhost:8080'
Assert-CpsProxyCase @{ProxyEnable = 1; ProxyServer = 'http=::1:7897;ftp=example.invalid:21'} active 'http://[::1]:7897'
Assert-CpsProxyCase @{ProxyEnable = 1; ProxyServer = 'http=127.0.0.1:7897'} active $localUrl
Assert-CpsProxyCase @{ProxyEnable = 1; ProxyServer = '127.0.0.1:07897'} active $localUrl
foreach ($bad in '', '127.0.0.1', '127.0.0.1:0', 'localhost:-1', 'localhost:999999', 'localhost:65536',
    'localhost:1e3', 'localhost:12x', 'http=', 'http=localhost:1;http=localhost:2', 'localhost:1;localhost:2',
    'http=localhost:1;bad', 'https=localhost:443;http=localhost:65536') {
    Assert-CpsProxyCase @{ProxyEnable = 1; ProxyServer = $bad} invalid
}
foreach ($unsupported in 'socks=localhost:1080', 'socks5://localhost:1080', 'https://localhost:7897',
    'http=localhost:8080;https=other.invalid:123', 'user:secret@localhost:8080', 'http://user:secret@localhost:80',
    'localhost.example:8080', '127.0.0.1.example:8080', '10.0.0.1:8080', '$(Get-Process):8080', '[::2]:80') {
    Assert-CpsProxyCase @{ProxyEnable = 1; ProxyServer = $unsupported} unsupported
}
foreach ($unsupported in '*', 'localhost;*;intranet.example', '<-loopback>') {
    Assert-CpsProxyCase @{ProxyEnable = 1; ProxyServer = $localUrl; ProxyOverride = $unsupported} unsupported
}
Assert-CpsProxyCase @{
    ProxyEnable = 1
    ProxyServer = $localUrl
    ProxyOverride = '<local>;localhost;*.Corp.test; .internal;db:8080;db:8080;DB:8080;192.0.2.1;10.*;bad:0;ab*:42;foo,bar;invalid:65536'
} active $localUrl $localUrl ',*.corp.test,.internal,db:8080,192.0.2.1'

Write-Output "Windows proxy parser passed $script:caseCount cases in PowerShell $($PSVersionTable.PSVersion)."
