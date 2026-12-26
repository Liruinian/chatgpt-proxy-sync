# Read a bounded sample of desktop logs. Never return source lines or file names.
function Get-CpsConnectionSummary {
    param([string[]]$LogRoot = @(
        "$env:LOCALAPPDATA\Packages\OpenAI.Codex_2p2nqsd0c76g0\LocalCache\Local\Codex\Logs"
        "$env:LOCALAPPDATA\Codex\Logs"
    ))

    $summary = [pscustomobject]@{ State = 'unknown'; AtUtc = $null; Errors = 0; Successes = 0 }
    $files = Get-ChildItem -LiteralPath $LogRoot -File -Filter 'codex-desktop-*.log' -Recurse -ErrorAction SilentlyContinue |
        Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
        Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 12
    $buffer = New-Object byte[] (1MB)
    $sharing = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    foreach ($file in $files) {
        $stream = $null
        try {
            $stream = [IO.File]::Open($file.FullName, 'Open', 'Read', $sharing)
            $offset = [Math]::Max([long]0, $stream.Length - $buffer.Length)
            $stream.Position = $offset
            $count = $stream.Read($buffer, 0, $buffer.Length)
        } catch [IO.IOException] { continue }
          catch [UnauthorizedAccessException] { continue }
        finally { if ($stream) { $stream.Dispose() } }

        $text = [Text.Encoding]::UTF8.GetString($buffer, 0, $count)
        if ($offset -gt 0) {
            $start = $text.IndexOf([char]10)
            if ($start -lt 0) { continue }
            $text = $text.Substring($start + 1)
        }
        foreach ($line in $text.Split([char]10)) {
            if (-not $line.Contains('app_server_connection.state_changed') -or
                $line -cnotmatch '\bapp_server_connection\.state_changed\b' -or
                $line -cnotmatch '\bhostId=durable\b' -or $line -cnotmatch '\btransport=websocket\b' -or
                $line -cnotmatch '^[^\d]{0,24}(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,7})?Z)\b') { continue }
            $at = [datetime]::MinValue
            if (-not [datetime]::TryParse($Matches[1], [Globalization.CultureInfo]::InvariantCulture,
                    [Globalization.DateTimeStyles]::AdjustToUniversal, [ref]$at)) { continue }
            if ($line -cnotmatch '\binitialized=(true|false)\b') { continue }
            $initialized = $Matches[1] -eq 'true'
            if ($line -cnotmatch '\bnext=(connecting|connected|disconnected|error)\b') { continue }
            $state = $Matches[1]
            if ($state -eq 'error') { $summary.Errors++ }
            if ($state -eq 'connected') {
                if ($initialized) { $summary.Successes++ } else { $state = 'unknown' }
            }
            if ($null -eq $summary.AtUtc -or $at -ge $summary.AtUtc) {
                $summary.AtUtc = $at
                $summary.State = $state
            }
        }
    }
    return $summary
}
