# Isolated desktop event fixtures only. No user logs are read.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\..\windows\src\ConnectionLog.ps1')

$box = Join-Path ([IO.Path]::GetTempPath()) ('cps-log-' + [guid]::NewGuid().ToString('N'))
$day = Join-Path $box '2026\12\26'
$one = Join-Path $day 'codex-desktop-1.log'
$two = Join-Path $day 'codex-desktop-2.log'
$other = Join-Path $day 'other.log'
$eventText = '[AppServerConnection] app_server_connection.state_changed hostId=durable transport=websocket'
$success = "2026-12-26T15:10:12.123Z $eventText initialized=true next=connected"
$failure = "2026-12-26T15:10:13.111Z $eventText next=error initialized=false"
function Assert-CpsLogSummary {
    param($State, $Errors, $Successes, $Time = '')
    $result = Get-CpsConnectionSummary -LogRoot $box
    if ($result.State -ne $State -or $result.Errors -ne $Errors -or $result.Successes -ne $Successes) {
        throw "Expected $State / $Errors / $Successes. Got $result"
    }
    if ($Time) {
        if ($result.AtUtc.Kind -ne 'Utc' -or $result.AtUtc.ToString('HH:mm:ss.fff') -ne $Time) {
            throw "Wrong UTC timestamp. Got $result"
        }
    } elseif ($null -ne $result.AtUtc) { throw 'Unexpected timestamp' }
}
try {
    Assert-CpsLogSummary unknown 0 0
    [void][IO.Directory]::CreateDirectory($day)
    [IO.File]::WriteAllText($other, $success)
    [IO.File]::WriteAllLines($one, [string[]]@(
        $success.Replace('hostId=durable', 'hostId=local')
        $success.Replace('transport=websocket', 'transport=stdio')
        $success.Replace('app_server_connection.state_changed', 'Transport start success')
        $success.Replace('2026-12-26', '2026-02-31')
        $success.Replace('initialized=true', 'initialized=trueish')
    ))
    Assert-CpsLogSummary unknown 0 0
    [IO.File]::AppendAllText($one, "$success`n")
    Assert-CpsLogSummary connected 0 1 '15:10:12.123'
    [IO.File]::WriteAllText($two, "[$failure]`n")
    [IO.File]::SetLastWriteTimeUtc($two, [datetime]::UtcNow.AddHours(-1))
    $writer = [IO.File]::Open($two, 'Open', 'Write', 'ReadWrite')
    try { Assert-CpsLogSummary error 1 1 '15:10:13.111' } finally { $writer.Dispose() }
    [IO.File]::WriteAllText($two, $success.Replace('true','false').Replace('12.123','14.123'))
    Assert-CpsLogSummary unknown 0 1 '15:10:14.123'
    [IO.File]::WriteAllText($one, "$success`n" + ('x' * 1MB) + "`n$failure`n")
    [IO.File]::WriteAllText($two, $failure.Replace('error','connecting').Replace('13.111','15.111'))
    Assert-CpsLogSummary connecting 1 0 '15:10:15.111'
    [IO.File]::AppendAllText($two, "`n" + $failure.Replace('error','disconnected').Replace('13.111','16.111'))
    Assert-CpsLogSummary disconnected 1 0 '15:10:16.111'
    Write-Output 'Connection log tests passed.'
} finally {
    foreach ($file in @($one, $two, $other)) { [IO.File]::Delete($file) }
    foreach ($path in @($day, (Join-Path $box '2026\12'), (Join-Path $box '2026'), $box)) {
        if ([IO.Directory]::Exists($path)) { [IO.Directory]::Delete($path) }
    }
}
