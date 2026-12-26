[CmdletBinding()]
param([ValidateSet('Install','Status','Uninstall','Watch')][string] $Action = 'Status')

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
$CpsFiles = @('ProxySync.ps1','ProxySettings.ps1','ProxyEnvironment.ps1','ConnectionLog.ps1')
$CpsIdentity = 'ChatGPTProxySync.Windows.v1'
. "$PSScriptRoot\ProxySettings.ps1"
. "$PSScriptRoot\ProxyEnvironment.ps1"
. "$PSScriptRoot\ConnectionLog.ps1"

function Get-CpsStartup {
    [Microsoft.Win32.Registry]::GetValue("HKEY_CURRENT_USER\$CpsRunPath", $CpsRunName, $null)
}

function Set-CpsStartup([bool] $Enable) {
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($CpsRunPath)
    try {
        $existing = $key.GetValue($CpsRunName)
        if ($null -ne $existing -and $existing -cne $CpsCommand) { throw '同名登录项已被修改。为避免覆盖，操作已停止。' }
        if ($Enable) { $key.SetValue($CpsRunName, $CpsCommand, [Microsoft.Win32.RegistryValueKind]::String) }
        else { $key.DeleteValue($CpsRunName, $false) }
    } finally { $key.Dispose() }
}

function Test-CpsInstalled {
    return ([IO.File]::Exists($CpsMarker) -and [IO.File]::ReadAllText($CpsMarker) -ceq $CpsIdentity)
}

function Assert-CpsPaths {
    if (Test-Path -LiteralPath $CpsHome) {
        $dir = Get-Item -LiteralPath $CpsHome -Force
        if (($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) -or -not (Test-CpsInstalled)) {
            throw "无法确认目录归属，已保留 $CpsHome"
        }
        foreach ($entry in Get-ChildItem -Force -LiteralPath $CpsHome) {
            if ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw '安装目录内有符号链接，已停止操作。' }
        }
    }
    $startup = Get-CpsStartup
    if ($null -ne $startup -and ($startup -cne $CpsCommand -or -not (Test-CpsInstalled))) {
        throw '另一个程序已使用同名登录项，已保留其设置。'
    }
}

function Test-CpsWatcher {
    $event = $null
    if ([Threading.EventWaitHandle]::TryOpenExisting($CpsSignal, [ref]$event)) {
        $event.Dispose()
        return $true
    }
    return $false
}

function Stop-CpsWatcher {
    $event = $null
    if ([Threading.EventWaitHandle]::TryOpenExisting($CpsSignal, [ref]$event)) {
        try { [void]$event.Set() } finally { $event.Dispose() }
        for ($i = 0; $i -lt 100; $i++) {
            if (-not (Test-CpsWatcher)) { return }
            Start-Sleep -Milliseconds 150
        }
        throw '同步进程尚未退出，请稍后重试。'
    }
}

function Start-CpsWatcher {
    $process = Start-Process -FilePath $CpsHostExe -ArgumentList $CpsArgs -WindowStyle Hidden -WorkingDirectory $CpsHome -PassThru
    for ($i = 0; $i -lt 50; $i++) {
        if (Test-CpsWatcher) { return }
        if ($process.HasExited) { break }
        Start-Sleep -Milliseconds 200
    }
    throw '后台同步启动失败。请检查 Windows PowerShell 执行策略和登录项权限。'
}

function Watch-CpsProxy {
    if ($PSScriptRoot -ne $CpsHome -or -not (Test-CpsInstalled)) { throw '请先使用 Install-Windows.cmd 安装。' }
    $created = $false
    $stopEvent = [Threading.EventWaitHandle]::new($false, [Threading.EventResetMode]::ManualReset, $CpsSignal, [ref]$created)
    try {
        if (-not $created) { return }
        do {
            if (-not (Test-CpsInstalled) -or (Get-CpsStartup) -cne $CpsCommand) { break }
            try { $null = Sync-CpsEnvironment }
            catch { Write-Warning '读取或写入失败，将于下一轮重试。' }
        } while (-not $stopEvent.WaitOne(30000))
    } finally { $stopEvent.Dispose() }
}

function Remove-CpsFiles {
    foreach ($file in $CpsFiles) {
        [IO.File]::Delete((Join-Path $CpsHome $file))
        [IO.File]::Delete((Join-Path $CpsHome "$file.new"))
    }
    [IO.File]::Delete($CpsMarker)
    if (-not (Get-ChildItem -LiteralPath $CpsHome -Force)) { [IO.Directory]::Delete($CpsHome, $false) }
}

function Install-CpsProxy {
    Assert-CpsPaths
    if ($CpsCommand.Length -gt 260) { throw '登录启动命令超过 Windows 的 260 字符限制。' }
    $fresh = -not (Test-CpsInstalled)
    if ($fresh) {
        $null = [IO.Directory]::CreateDirectory($CpsHome)
        [IO.File]::WriteAllText($CpsMarker, $CpsIdentity)
    }
    Stop-CpsWatcher
    try {
        foreach ($file in $CpsFiles) {
            $destination = Join-Path $CpsHome $file
            [IO.File]::Copy((Join-Path $PSScriptRoot $file), "$destination.new", $true)
        }
        foreach ($file in $CpsFiles) {
            $destination = Join-Path $CpsHome $file
            Move-Item -LiteralPath "$destination.new" -Destination $destination -Force
        }
        Set-CpsStartup $true
        $null = Sync-CpsEnvironment
        Start-CpsWatcher
    } catch {
        if ($fresh) {
            Stop-CpsWatcher
            Set-CpsStartup $false
            Set-CpsPlan @{}
            Remove-CpsFiles
        }
        throw
    }
    Write-Host '已安装当前用户登录启动项，每 30 秒检查一次。其他新启动的应用也可能使用这些代理变量。'
    Show-CpsStatus
    Write-Host '请先保存工作。准备好后从托盘完全退出 ChatGPT 或 Codex，再从开始菜单打开。'
}

function Uninstall-CpsProxy {
    Assert-CpsPaths
    if (-not (Test-CpsInstalled)) { Write-Host '当前用户未安装。'; return }
    Set-CpsStartup $false
    Stop-CpsWatcher
    Set-CpsPlan @{}
    Remove-CpsFiles
    Write-Host '已卸载。保留了其他程序的设置。请重开受影响的应用。'
}

function Show-CpsStatus {
    $watching = Test-CpsWatcher
    $startup = (Get-CpsStartup) -ceq $CpsCommand
    Write-Host "登录启动项已登记  $startup    同步进程运行中  $watching"
    $plan = Get-CpsPlan
    switch ($plan.Mode) {
        'active' {
            Write-Host "本机代理端口可连接  HTTP $($plan.Proxy.HttpUrl)    HTTPS $($plan.Proxy.HttpsUrl)"
            $different = @($plan.Desired.Keys | Where-Object { (Get-CpsUserValue $_) -cne $plan.Desired[$_] })
            if ($different.Count) { Write-Host "等待同步  $($different -join ', ')" }
            else { Write-Host '用户环境已就绪，NODE_USE_ENV_PROXY=1。已打开的程序可能保留旧环境。' }
            if ($plan.ExternalBypass) { Write-Host '已沿用原有 NO_PROXY，请检查其是否排除了目标域名。' }
        }
        'conflict' { Write-Host "已保留其他程序的配置，同步暂停。冲突项  $($plan.Conflicts -join ', ')" }
        'off' { Write-Host '未开启 Windows 手动代理。请在代理软件中开启系统代理。' }
        'unsupported' { Write-Host '仅支持免认证的本机 HTTP 或混合端口，不支持 PAC、仅 SOCKS 或远程地址。' }
        'offline' { Write-Host '本机代理端口未就绪，请检查代理软件。' }
        default { Write-Host '暂时无法解析系统代理，保留原状。' }
    }
    $log = Get-CpsConnectionSummary
    if ($null -ne $log.AtUtc) {
        $localTime = $log.AtUtc.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss')
        Write-Host "客户端最近一条云端连接状态  $localTime  $($log.State)"
        Write-Host "日志样本内  初始化成功 $($log.Successes) 次，错误状态 $($log.Errors) 次。这些记录可能早于本次设置。"
    } else { Write-Host '未找到近期云端连接记录。请在客户端重开原先失败的云端对话进行验证。' }
}

function Invoke-CpsCommand {
    if ($Action -eq 'Watch') { Watch-CpsProxy; return }
    if ($Action -eq 'Status') { Show-CpsStatus; return }
    $created = $false
    $gate = [Threading.Mutex]::new($true, "$CpsSignal.Setup", [ref]$created)
    try {
        if (-not $created) { throw '另一个安装或卸载正在运行，请稍后重试。' }
        if ($Action -eq 'Install') { Install-CpsProxy } else { Uninstall-CpsProxy }
    } finally {
        if ($created) { $gate.ReleaseMutex() }
        $gate.Dispose()
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    # Keep imports side-effect free so tests can supply an isolated home,
    # startup command and process signal without Windows account access.
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
        throw '请在 Windows 中运行。'
    }
    $CpsHome = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'ChatGPTProxySync'
    $CpsHostExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $CpsRunPath = 'Software\Microsoft\Windows\CurrentVersion\Run'
    $CpsEnvKey = 'HKEY_CURRENT_USER\Environment'
    $CpsRunName = 'ChatGPTProxySync'
    $CpsMarker = Join-Path $CpsHome '.managed'
    $CpsSignal = 'Local\ChatGPTProxySync.' + [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $CpsArgs = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "' +
        (Join-Path $CpsHome 'ProxySync.ps1') + '" -Action Watch'
    $CpsCommand = '"' + $CpsHostExe + '" ' + $CpsArgs
    try { Invoke-CpsCommand }
    catch { Write-Host "操作未完成。$($_.Exception.Message)" -ForegroundColor Red; exit 1 }
}
