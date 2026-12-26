# Only the four named values in the current user's Environment key are managed.
$CpsNames = @('HTTP_PROXY', 'HTTPS_PROXY', 'NO_PROXY', 'NODE_USE_ENV_PROXY')

function Get-CpsProxy {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    $settings = Get-ItemProperty -LiteralPath $key -ErrorAction Stop
    Resolve-CpsProxySettings -Settings $settings
}

function Test-CpsPort([string] $Url) {
    $uri = [Uri]$Url
    $hostName = $uri.DnsSafeHost
    if ($hostName -notin 'localhost', '127.0.0.1', '::1') { return $false }
    $client = if ($hostName -eq '::1') {
        [Net.Sockets.TcpClient]::new([Net.Sockets.AddressFamily]::InterNetworkV6)
    } else { [Net.Sockets.TcpClient]::new() }
    try {
        $task = $client.ConnectAsync($hostName, $uri.Port)
        return ($task.Wait(1500) -and $client.Connected)
    } catch { return $false } finally { $client.Dispose() }
}

function Get-CpsUserValue([string] $Name) {
    [Microsoft.Win32.Registry]::GetValue($CpsEnvKey, $Name, $null)
}

function Get-CpsMachineValue([string] $Name) {
    [Environment]::GetEnvironmentVariable($Name, 'Machine')
}

function Set-CpsUserValue([string] $Name, $Value) {
    if ($Name -notin $CpsNames) { throw '意外的环境变量名。' }
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($CpsEnvKey.Substring('HKEY_CURRENT_USER\'.Length))
    try {
        if ($null -eq $Value) { $key.DeleteValue($Name, $false) }
        else { $key.SetValue($Name, $Value, [Microsoft.Win32.RegistryValueKind]::String) }
    } finally { $key.Dispose() }
}

function Send-CpsEnvironmentChange {
    # Notify Explorer once per batch. Already-running applications keep their old environment.
    if (-not ('Cps.Native' -as [type])) {
        Add-Type -Namespace Cps -Name Native -MemberDefinition @"
[System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode, SetLastError = true)]
public static extern System.IntPtr SendMessageTimeout(System.IntPtr window, uint message, System.IntPtr wParam, string lParam, uint flags, uint timeout, out System.UIntPtr result);
"@
    }
    $result = [UIntPtr]::Zero
    $sent = [Cps.Native]::SendMessageTimeout([IntPtr]65535, 0x1A, [IntPtr]::Zero, 'Environment', 2, 2000, [ref]$result)
    if ($sent -eq [IntPtr]::Zero) { Write-Warning '部分窗口未响应。若重开仍无效，保存工作后注销并重新登录 Windows。' }
}

function Test-CpsOwnership([string] $Name, $Value) {
    if ([string]::IsNullOrEmpty($Value)) { return $false }
    foreach ($suffix in '.value', '.pending') {
        $file = Join-Path $CpsHome ($Name + $suffix)
        if ([IO.File]::Exists($file) -and [IO.File]::ReadAllText($file) -ceq $Value) { return $true }
    }
    return $false
}

function Get-CpsPlan {
    $proxy = Get-CpsProxy
    $mode = $proxy.Mode
    $wanted = @{}
    $conflicts = @()
    $externalBypass = $false
    if ($mode -eq 'active') {
        if (-not (Test-CpsPort $proxy.HttpsUrl) -or
            ($proxy.HttpUrl -ne $proxy.HttpsUrl -and -not (Test-CpsPort $proxy.HttpUrl))) {
            $mode = 'offline'
        } else {
            $wanted = @{ HTTP_PROXY=$proxy.HttpUrl; HTTPS_PROXY=$proxy.HttpsUrl
                         NO_PROXY=$proxy.NoProxy; NODE_USE_ENV_PROXY='1' }
            foreach ($name in $CpsNames) {
                $value = Get-CpsUserValue $name
                if (Test-CpsOwnership $name $value) { $value = $null }
                if ($null -eq $value) { $value = Get-CpsMachineValue $name }
                if ($null -eq $value) { continue }
                if ($name -eq 'NO_PROXY') { $externalBypass = $true }
                elseif ($value -cne $wanted[$name]) { $conflicts += $name }
                # Existing equal values belong to their original owner too.
                $wanted.Remove($name)
            }
            if ($conflicts.Count) { $mode = 'conflict'; $wanted = @{} }
        }
    }
    [pscustomobject]@{Mode=$mode; Proxy=$proxy; Desired=$wanted; Conflicts=$conflicts; ExternalBypass=$externalBypass}
}

function Set-CpsPlan([hashtable] $Desired) {
    $changed = $false
    try {
        foreach ($name in $CpsNames) {
            $value = Get-CpsUserValue $name
            $ours = Test-CpsOwnership $name $value
            $target = $Desired[$name]
            $record = Join-Path $CpsHome "$name.value"
            $pending = Join-Path $CpsHome "$name.pending"
            # During a port change, retain both old and pending ownership until verified.
            if ([IO.File]::Exists($pending)) {
                if ($ours -and [IO.File]::ReadAllText($pending) -ceq $value) {
                    [IO.File]::Copy($pending, $record, $true)
                }
                [IO.File]::Delete($pending)
            }
            if (-not $ours) {
                [IO.File]::Delete($record)
                if ($null -ne $value) {
                    if ($null -ne $target -and $value -cne $target) { throw "$name 已被其他程序修改。" }
                    continue
                }
            }
            if ($target -ceq $value) { continue }
            if ($null -ne $target) { [IO.File]::WriteAllText($pending, $target) }
            if ((Get-CpsUserValue $name) -cne $value) { throw "$name 已在同步期间改变。" }
            $changed = $true
            Set-CpsUserValue $name $target
            if ((Get-CpsUserValue $name) -cne $target) { throw "无法核对 $name。" }
            if ($null -ne $target) {
                [IO.File]::Copy($pending, $record, $true)
                [IO.File]::Delete($pending)
            } else { [IO.File]::Delete($record) }
        }
    } finally { if ($changed) { Send-CpsEnvironmentChange } }
}

function Sync-CpsEnvironment {
    $plan = Get-CpsPlan
    if ($plan.Mode -eq 'invalid') { return $plan }
    try { Set-CpsPlan $plan.Desired }
    catch {
        # Remove only our own values after partial writes. Leave records on cleanup failure.
        Set-CpsPlan @{}
        throw
    }
    return $plan
}
