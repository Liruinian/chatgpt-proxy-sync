# Parse a WinINet snapshot without reading or writing the registry.
function Resolve-CpsProxySettings {
    param([Parameter(Mandatory)][AllowNull()][object] $Settings)

    $result = [pscustomobject]@{ Mode = 'invalid'; HttpUrl = ''; HttpsUrl = ''; NoProxy = '' }
    if ($null -eq $Settings) { return $result }

    # Registry properties may be absent, even when strict mode is enabled.
    if ($Settings -is [System.Collections.IDictionary]) {
        $Settings = [pscustomobject]$Settings
    }
    $values = @{ ProxyEnable = '0'; ProxyServer = ''; AutoConfigURL = ''; ProxyOverride = '' }
    foreach ($name in 'ProxyEnable', 'ProxyServer', 'AutoConfigURL', 'ProxyOverride') {
        $property = $Settings.PSObject.Properties[$name]
        if ($null -ne $property) { $values[$name] = [string]$property.Value }
    }

    if (-not [string]::IsNullOrWhiteSpace($values.AutoConfigURL)) {
        $result.Mode = 'unsupported'
        return $result
    }
    # Windows can enable auto-detection alongside a manual proxy. Use only
    # explicit HTTP settings, without trying to resolve WPAD or evaluate PAC.
    if ($values.ProxyEnable -eq '0') {
        $result.Mode = 'off'
        return $result
    }
    if ($values.ProxyEnable -ne '1' -or [string]::IsNullOrWhiteSpace($values.ProxyServer)) {
        return $result
    }

    $urls = @{}
    $server = $values.ProxyServer.Trim().ToLowerInvariant()
    # WinINet protocol lists can use semicolons or whitespace between keys.
    foreach ($raw in ($server -csplit ';\s*|\s+(?=(?:http|https|socks5?|ftp)\s*=)')) {
        $entry = $raw.Trim()
        if (-not $entry) { continue }
        if ($entry -cmatch '^(http|https|socks|socks5|ftp)\s*=\s*(.*)$') {
            $scheme = $Matches[1]
            $endpoint = $Matches[2]
            if ($scheme -notin 'http', 'https') { continue }
        } elseif ($server.Contains('=')) {
            return $result
        } else {
            $scheme = 'http'
            $endpoint = $entry
        }
        if ($urls.ContainsKey($scheme)) { return $result }
        if ($endpoint -cnotmatch '^(?:http://)?(localhost|127\.0\.0\.1|\[::1\]|::1):([0-9]{1,5})/?$') {
            if ($endpoint -cnotmatch '^(?:http://)?(?:localhost|127\.0\.0\.1|\[::1\]|::1)(?::[^/]*)?/?$' -and $endpoint) {
                $result.Mode = 'unsupported'
            }
            return $result
        }
        $address = $Matches[1]
        $port = [int]$Matches[2]
        if ($port -lt 1 -or $port -gt 65535) { return $result }
        if ($address -eq '::1') { $address = '[::1]' }
        $urls[$scheme] = 'http://{0}:{1}' -f $address, $port
    }

    if (-not $urls.Count) {
        $result.Mode = 'unsupported'
        return $result
    }
    if (-not $urls.ContainsKey('http')) { $urls.http = $urls.https }
    if (-not $urls.ContainsKey('https')) { $urls.https = $urls.http }

    # WinINet's <local> and arbitrary wildcard patterns have no portable
    # NO_PROXY equivalent. Copy only plain hosts, suffixes and host:port.
    $bypass = [System.Collections.Generic.List[string]]::new()
    $bypass.AddRange([string[]]@('localhost', '127.0.0.1', '::1', '[::1]', '.local', 'loopback'))
    foreach ($raw in ([string]$values.ProxyOverride -split ';')) {
        $rule = $raw.Trim().ToLowerInvariant()
        if ($rule -in '*', '<-loopback>') {
            $result.Mode = 'unsupported'
            return $result
        }
        if ($rule -cnotmatch '^(?:\*?\.)?[a-z0-9_-]+(?:\.[a-z0-9_-]+)*(?::([0-9]{1,5}))?$') {
            continue
        }
        if ($Matches[1] -and ([int]$Matches[1] -lt 1 -or [int]$Matches[1] -gt 65535)) { continue }
        if (-not $bypass.Contains($rule)) { $bypass.Add($rule) }
    }

    $result.Mode = 'active'
    $result.HttpUrl = $urls.http
    $result.HttpsUrl = $urls.https
    $result.NoProxy = $bypass -join ','
    return $result
}
