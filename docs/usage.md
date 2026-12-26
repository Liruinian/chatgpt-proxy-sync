# 使用指南

[返回下载页](../README.md) · [Windows](#windows) · [macOS](#macos) · [检查连接](#检查连接) · [卸载](#卸载)

## Windows

在代理软件中开启系统代理，确认 Windows 手动代理指向本机 HTTP 或混合端口。右键点击 ZIP，选择“全部解压”。双击 `Install-Windows.cmd`。不要在压缩包内直接运行。

工具使用 Windows PowerShell 5.1。它把脚本安装到 `%LOCALAPPDATA%\ChatGPTProxySync`，通过当前用户的 [Run 登录项](https://learn.microsoft.com/en-us/windows/win32/setupapi/run-and-runonce-registry-keys) 启动。每 30 秒检查一次。登录后，系统可能延迟启动后台进程，建议先运行 `Status-Windows.cmd`。

工具更新当前用户的 `HTTP_PROXY`、`HTTPS_PROXY`、`NO_PROXY` 和 `NODE_USE_ENV_PROXY`，然后[通知资源管理器](https://learn.microsoft.com/en-us/windows/win32/winmsg/wm-settingchange)。如果已有用户或系统代理值冲突，工具暂停同步。已有的 `NO_PROXY` 会保留。系统例外中的主机名、域名和部分带端口的地址会加入绕过列表。`<local>` 和 IP 通配规则无法完整转换。

启动入口使用进程级 `RemoteSigned`，不会永久更改执行策略。Windows 可能拦截从网络下载的未签名脚本。请先核对来源、[校验下载文件](#校验下载文件)并遵循本机的 [PowerShell 执行策略](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_execution_policies)。受管理设备请联系管理员。

## macOS

在代理软件中开启系统代理。完整解压后双击 `Install.command`。无需 `sudo`、Homebrew 或 Node.js。脚本未经 Apple 公证。如遇系统安全提示，请先检查文件来源、校验值和本机策略。如果只是文件丢失执行权限，在确认脚本内容后，可以在解压目录运行 `/bin/bash Install.command`。

工具把文件安装到 `~/Library/Application Support/ChatGPTProxySync/`。当前用户的 [LaunchAgent](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingLaunchdJobs.html) 位于 `~/Library/LaunchAgents/io.github.liruinian.chatgpt-proxy-sync.plist`。已有 Xcode 或命令行工具时，安装程序会编译[监听器](../macos/src/lib/watch-proxy.c)，接收系统代理变更通知。没有编译工具时，每 30 秒检查一次。

工具同步 `HTTP_PROXY`、`HTTPS_PROXY`、`NO_PROXY`、对应的小写变量和 `NODE_USE_ENV_PROXY=1`。已有外部代理配置冲突时，工具暂停同步。已有任一绕过列表时，沿用原值。否则，工具会同步全局例外中的主机名、形如 `*.example.com` 的域名以及 IPv4 地址和网段。IPv4 网段同时写成 CIDR 和起止地址范围。

`<local>`、一般 IPv6 网段、任意位置的通配符和按接口设置的例外无法完整转换。全局例外含单独的 `*` 时会暂停同步。使用内网时，请核对客户端实际使用的规则。

## 检查连接

Windows 双击 `Status-Windows.cmd`，Mac 双击 `Status.command`。确认登录项正常、本机代理端口可用、代理环境已就绪。保存工作，完全退出客户端，再从原图标打开。仅关闭窗口时，进程可能仍在后台运行。

| 结果 | 下一步 |
| --- | --- |
| `connected` | 对照重开时间，重试原对话。只有 `initialized=true` 且 `next=connected` 才计为初始化成功。 |
| `connecting` 或 `error` | 查端口和绕过列表。如果只有网页能用，请确认代理支持 TCP 443 和 WebSocket Upgrade，参阅 [OpenAI 网络建议](https://help.openai.com/en/articles/9247338-network-recommendations-for-chatgpt-errors-on-web-and-apps)。 |
| 系统代理关闭或端口未就绪 | 在代理软件中检查系统代理开关，确认使用本机 HTTP 或混合端口。等约 30 秒再查。 |
| 已保留外部设置 | 检查是否已有其他同步工具。先确认原设置的用途，避免同时管理同一组变量。 |
| 启动项未加载 | 检查 Windows 任务管理器的启动应用，或 macOS “通用 → 登录项与扩展”中的后台运行权限。 |
| 暂无连接记录 | 日志格式可能随版本变化。请在客户端打开已登录的云端对话确认。 |

Windows 显示本地时间，Mac 显示 UTC 时间。统计可能包含旧进程的错误。状态检查只在本机查看最近 12 份桌面日志，每份最多读取末尾 1 MiB，只展示时间、状态和计数。Windows 在安装完成后也会检查状态。后台同步不扫描日志。

**可选的 macOS 连通性测试**会通过代理向 `codex-cloud-backend.chatgpt.com` 发送一次不带登录凭据的 HTTPS HEAD 请求。在解压目录运行下面的命令。

```bash
/bin/bash src/proxy-sync.sh probe
```

代理返回 `CONNECT 200` 且目标返回 `401` 或 `403`，说明工具建立了隧道并收到了 HTTPS 响应。仍需在客户端验证登录和 WebSocket 连接。

## 支持范围

只支持本机 `127.0.0.1`、`localhost` 或 `::1` 上免认证且支持 HTTP CONNECT 的代理。只设置 HTTP 或 HTTPS 一项时，两种流量共用这个端口。HTTPS 目标通过本机 HTTP 代理时，代理地址仍使用 `http://`。

不要依赖本工具处理 PAC、远端代理、仅 SOCKS 或仅虚拟网卡。关闭代理、端口不可连接或检测到不支持的配置时，工具会撤回自己设置的变量。临时读取失败时保留上次结果。已运行的应用需要重开才能取得新环境。

工具不修改系统代理、客户端程序、证书、机器级环境变量或终端配置文件。常规同步只探测本机端口，不需要提供账号令牌。

## 校验下载文件

从[同一版本的发布页](https://github.com/Liruinian/chatgpt-proxy-sync/releases)下载 `SHA256SUMS.txt`。在下载文件夹运行对应命令，对照文件名和完整的 SHA-256 值。

Windows PowerShell

```powershell
Get-FileHash .\ChatGPT-Proxy-Sync-Windows.zip -Algorithm SHA256
```

macOS 终端

```bash
shasum -a 256 ChatGPT-Proxy-Sync-macOS.zip
```

## 卸载

双击 `Uninstall-Windows.cmd` 或 `Uninstall.command`，然后重开受影响的应用。工具只清理自己写入且仍未被其他程序更改的变量。单独禁用登录项不会清除已写入的变量。

若下载目录已删除，可以重新下载对应系统的 ZIP 并解压。也可以直接运行已安装的脚本。

Windows PowerShell

```powershell
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "$env:LOCALAPPDATA\ChatGPTProxySync\ProxySync.ps1" -Action Uninstall
```

macOS 终端

```bash
/bin/bash "$HOME/Library/Application Support/ChatGPTProxySync/proxy-sync.sh" uninstall
```
