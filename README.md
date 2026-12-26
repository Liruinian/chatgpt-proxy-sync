# ChatGPT Proxy Sync · Windows / macOS

从开始菜单、Dock 或 Finder 启动 ChatGPT / Codex 桌面端时，让支持环境代理的版本自动读取本机代理。适用于浏览器可用，但桌面端打开云端对话时卡住、提示 `Codex app-server is not available` 或反复出现 `open_timeout` 的情况。

**[Agent 一键安装](#agent-install)** · [下载 ZIP](https://github.com/Liruinian/chatgpt-proxy-sync/archive/refs/heads/main.zip) · [Windows](#在-windows-上使用) · [macOS](#在-mac-上使用) · [检查连接](#检查连接) · [MIT 许可证](LICENSE)

> 这是一个非官方工具。它会影响当前用户此后启动、且读取代理环境变量的其他应用及其子进程。只在信任本机代理并了解影响时安装。若已有其他代理同步服务，请先用原工具停用它，避免两个服务争用同一组变量。

<a name="agent-install"></a>

## Agent 一键安装

先在代理软件中开启「系统代理」，再复制下面整段，发给能在本机执行终端命令的 Agent。若仓库为私有，请确保本机 Git 有权访问，或让 Agent 在已解压的项目目录中运行。

```text
请用本机终端为当前用户安装 ChatGPT Proxy Sync，启用登录自动同步并检查结果。
请保留当前 ChatGPT / Codex 会话，不要自动退出或重启客户端。

如果当前目录已有该项目，请直接使用。否则请在新目录中克隆仓库。
git clone https://github.com/Liruinian/chatgpt-proxy-sync.git

进入项目根目录，先阅读 README 和安装脚本，只执行下方对应本机系统的两条命令。
若无法获取项目或系统不受支持，请停止并说明原因。

Windows（PowerShell）
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\windows\ProxySync.ps1 -Action Install
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\windows\ProxySync.ps1 -Action Status

macOS（当前用户的桌面会话）
/bin/bash ./proxy-sync.sh install
/bin/bash ./proxy-sync.sh status

让脚本自动读取系统代理，不要写死端口、提权或覆盖已有的冲突设置。
根据输出报告登录启动项、本机代理端口和代理环境是否就绪。若同步暂停，请说明原因和下一步。
就绪后提醒我保存工作、完全退出并重开客户端，再试一次云端对话。重开前请将云端连接标为待验证。
```

## 在 Windows 上使用

1. 在代理软件中启用「系统代理」。请确认 Windows 的手动代理指向本机 HTTP 或混合端口，例如 `127.0.0.1:7890`。端口会自动读取。
2. 解压整个 ZIP，双击 **[Install-Windows.cmd](Install-Windows.cmd)**。看到「用户环境已就绪」后保存工作。
3. 从系统托盘完全退出 ChatGPT 或 Codex，再从开始菜单打开。只关窗口可能仍在后台运行。重试之前失败的云端对话，然后双击 **[Status-Windows.cmd](Status-Windows.cmd)**。

| Windows 入口 | 功能 |
| --- | --- |
| `Install-Windows.cmd` | 安装或更新，立即同步，之后每 30 秒检查一次，登录时自动启动 |
| `Status-Windows.cmd` | 检查启动项、同步进程、本机端口、用户环境和云端连接记录 |
| [Uninstall-Windows.cmd](Uninstall-Windows.cmd) | 停止同步，删除本工具的登录项和安装文件，清理仍由本工具管理的环境变量 |

**如何判断已经恢复**：先看「用户环境已就绪」，再核对最近一条云端连接状态的时间。重开后出现 `connected` 且原对话确实能加载，才说明本次连接成功。只有 `next=connected` 且 `initialized=true` 才计为成功。旧日志中的成功或错误不会因为安装而清零。`connecting` 表示还在尝试，`error` 表示上一次尝试失败。日志格式因版本而异，未找到记录时以客户端为准。

**安装范围**。工具使用系统自带的 Windows PowerShell 5.1，无需管理员权限。脚本保存在 `%LOCALAPPDATA%\ChatGPTProxySync`，后台进程由当前用户的 [Run 登录项](https://learn.microsoft.com/en-us/windows/win32/setupapi/run-and-runonce-registry-keys) 启动。可以在任务管理器中检查登录项是否被禁用。关闭工具请用卸载入口，单独禁用登录项不会清除已经写入的环境变量。

工具读取 Windows 手动代理设置，按需更新当前用户的 `HTTP_PROXY`、`HTTPS_PROXY`、`NO_PROXY` 和 `NODE_USE_ENV_PROXY=1`，批量变更后[通知资源管理器](https://learn.microsoft.com/en-us/windows/win32/winmsg/wm-settingchange)。已有用户或系统代理值冲突时暂停同步，已有 `NO_PROXY` 会保留。支持 `localhost`、`127.0.0.1` 和 `::1` 上的免认证 HTTP 代理。仅启用 HTTP 或 HTTPS 一项时共用同一端口。PAC、仅 SOCKS、远程代理以及仅虚拟网卡模式不适用。系统例外中可转换的主机名和域名会加入绕过列表，`<local>` 和 IP 通配规则等无法完整转换。

系统代理关闭、切换到不支持的配置或本机端口无法连接时，工具撤回自有变量。临时读取错误时保留原状。重开应用才能取得新的环境变量。登录时 Windows 可能延迟启动后台进程，建议先确认状态再打开客户端。

安装和检查时，仅在本机读取最近最多 12 份桌面日志，每份最多 1 MiB，显示状态、时间与计数。后台同步不扫描日志。工具不修改客户端、证书、系统代理或机器级环境变量。入口使用进程级 `RemoteSigned`，不会更改永久执行策略。网络下载的未签名脚本可能被系统拦截，请先核实来源、审阅内容并遵循本机的 [PowerShell 策略](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_execution_policies)。

## 在 Mac 上使用

1. 在代理软件中开启**系统代理**，选择支持 HTTP CONNECT 的本机 HTTP 或混合端口。例如 `127.0.0.1:7897`。工具会自动读端口。
2. 解压整个 ZIP，双击 **`Install.command`**。看到「代理变量已核对」后再继续。无需 `sudo`、Homebrew 或额外安装 Node.js。
3. 保存正在进行的工作，按 **⌘Q** 完全退出 ChatGPT 或 Codex，再从原图标打开。重试刚才失败的云端对话。无需重启 Mac。

若双击时提示没有执行权限，先检查脚本内容。确认来源可信后，在解压目录中打开终端，运行 `/bin/bash Install.command`。安装后可以移动下载目录，建议保留三个入口以便日后检查或卸载。

| 双击入口 | 作用 |
| --- | --- |
| [Install.command](Install.command) | 安装或更新当前用户的登录启动项，立即同步并每 30 秒检查一次。有编译工具时还会监听系统代理变化 |
| [Status.command](Status.command) | 检查启动项、系统代理、本机端口、登录环境和最近的云端连接记录，不访问外网 |
| [Uninstall.command](Uninstall.command) | 停止同步，移除工具文件，清理本工具设置且仍未被外部更改的变量 |

**Mac 上怎样确认修复生效？** 「代理环境已就绪」说明新启动的应用能取得代理变量。重开客户端后，再运行 `Status.command`，核对云端记录的 UTC 时间是否晚于重开时间。只有 `next=connected` 且 `initialized=true` 才计入成功次数。请再打开原对话确认内容能加载。旧进程留下的错误不会自动清零。

状态检查只在本机查看最近 12 份桌面日志，每份最多读取末尾 1 MiB，仅展示状态、时间和次数。没有可识别记录时，以客户端实际表现为准。后台同步不读取日志。

## 检查连接

Windows 双击 `Status-Windows.cmd`，Mac 双击 `Status.command`，根据输出处理。

| 看到的结果 | 下一步 |
| --- | --- |
| 代理环境已就绪 | 确认应用已完全退出并重新启动，打开之前失败的云端对话，检查能否加载历史并正常收发 |
| 代理已关闭或端口未就绪 | 确认代理软件正在运行，系统 HTTP 或 HTTPS 代理指向其本机 HTTP 或混合端口。等约 30 秒再检查 |
| 已保留外部设置 | 其他工具可能已经在管理相同变量。检查原同步服务和登录项，排除冲突后再试 |
| 启动项未加载 | 检查 Windows 任务管理器的启动应用，或 macOS「通用 → 登录项与扩展」中的后台运行权限 |
| 只能在浏览器中使用 | 确认代理允许 TCP 443 和 WebSocket Upgrade，检查绕过列表、客户端版本和 [OpenAI 的网络建议](https://help.openai.com/en/articles/9247338-network-recommendations-for-chatgpt-errors-on-web-and-apps) |

**可选的 macOS HTTPS 连通性检查**需要在解压目录中手动运行。它通过检测到的代理向 `codex-cloud-backend.chatgpt.com` 发送一次无登录凭据的 HTTPS HEAD 请求，保持 TLS 证书验证开启。

```bash
/bin/bash proxy-sync.sh probe
```

代理 `CONNECT 200` 和目标返回 `401` 或 `403` 只说明这次请求建立了隧道并收到了 HTTPS 响应。登录状态和实际 WebSocket 是否可用，仍需要在客户端验证。部分客户端版本或网络路径可能忽略这些变量。

## macOS 的适用范围与行为

- 使用 macOS 自带的 Bash、awk、`scutil`、`nc` 和 `launchctl`。读取系统代理顶层的 HTTP/HTTPS 配置。仅接受 `127.0.0.1`、`localhost` 和 `::1` 上的免认证 HTTP 代理。仅启用一项时，两种流量共用这个端口。即使目标是 HTTPS，本机 HTTP CONNECT 代理的地址也使用 `http://`。
- 暂不支持 PAC、自动发现、仅 SOCKS、远端代理、需要账号密码的代理及仅通过虚拟网卡转发的配置。检测到不支持的配置、系统关闭代理或端口不可连接时，暂停同步并撤回自有变量。系统配置临时读取失败时保留上次结果。
- 用户级 [LaunchAgent](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingLaunchdJobs.html) 登录后运行。如果已安装 Xcode 或命令行工具，安装程序会在本机编译 [监听器](lib/watch-proxy.c)，通过 SystemConfiguration 接收代理变化通知。没有编译器或监听不可用时，保留每 30 秒一次的定期检查。应用启动时取得环境变量，切换端口、启停代理或卸载后，**已经运行的应用需要重开**。若应用随登录启动，可能早于第一次同步。
- 管理 `HTTP_PROXY`、`HTTPS_PROXY`、对应的小写变量及 `NODE_USE_ENV_PROXY=1`。已有非空值会保留，遇到冲突暂停同步。已有 `NO_PROXY` 或 `no_proxy` 时沿用原值。两者都没有时，在本机回环地址和 `.local` 基础上同步系统全局例外中的主机名、`*.example.com` 形式的域名、IPv4 地址和 IPv4 网段。网段同时写入 CIDR 和起止地址范围，方便不同客户端识别。
- `<local>`、一般 IPv6 网段、任意位置的通配符及按接口设置的例外无法完整转换。全局例外含单独的 `*` 时会暂停同步。不同程序对例外规则的解释可能有差异，使用内网时请先确认。
- 工具不改系统网络设置、应用包、证书、`.zshrc` 或 `.zshenv`，不读取聊天记录和登录令牌。常规同步只探测本机端口。磁盘记录限于本工具写入的变量及安装文件。

## 在 Mac 上卸载

双击 `Uninstall.command`，再完全退出并重开受影响的应用。即使原下载目录已删除，也可以在终端运行已安装的副本。

```bash
/bin/bash "$HOME/Library/Application Support/ChatGPTProxySync/proxy-sync.sh" uninstall
```

安装文件位于 `~/Library/Application Support/ChatGPTProxySync/`，启动项位于 `~/Library/LaunchAgents/io.github.liruinian.chatgpt-proxy-sync.plist`。若启动项文件被手工修改，工具会停止覆盖和删除操作，提示检查。

## 测试及参考

Windows 开发测试使用模拟数据，不修改真实代理、环境变量或登录项。在仓库根目录运行以下 PowerShell 命令。

```powershell
Get-ChildItem .\tests\Windows*.ps1 | ForEach-Object { & $_.FullName }
```

如需验证新启动的 Node.js 进程是否实际使用 IPv4 本机代理，请从开始菜单重新打开终端，再运行 `node tests/CheckLiveProxy.cjs`。需要 Node.js 24.5+ 和 `127.0.0.1` 形式的 HTTP 代理。此项会发送一次不带登录凭据的 HTTPS HEAD 请求，观察是否连接代理及 TLS 是否通过，不能验证客户端的登录态。参考 [Windows 桌面端用户的实测记录](https://github.com/openai/codex/issues/49829#issuecomment-7546911802)。

Mac 版开发测试在仓库根目录运行 `bash tests/run.sh`。需要 Bash 和支持环境代理的 Node.js（建议 24.5+）。macOS 使用系统 `plutil`，其他平台的模拟测试使用 Python 3 验证 plist。测试在临时用户目录中模拟系统代理、端口和 launchd，另有独立 Node.js 进程对本地测试代理发起真实的 CONNECT 请求。测试不连接真实账号。

此方案参考了 [OpenAI Codex #49829 中的 macOS 反馈](https://github.com/openai/codex/issues/49829#issuecomment-7526289485)、[Linux 对照测试](https://github.com/openai/codex/issues/49829#issuecomment-8063326166) 和 [Node.js 内置代理文档](https://nodejs.org/api/http.html#built-in-proxy-support)。这些反馈针对特定版本的云端 WebSocket。在 Mac 上，测试脚本还会检查日志解析、原生监听器启动和本地代理分流。它们无法替代真实账号的登录验证。

相关社区项目包括采用单独启动器的 [dot-codex-connection-fix](https://github.com/harcuelee/dot-codex-connection-fix) 和同步终端与 GUI 代理的 [mac-proxy-porter](https://github.com/Lego1997/mac-proxy-porter)。
