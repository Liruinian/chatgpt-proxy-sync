# ChatGPT Proxy Sync for macOS

让从 Dock 或 Finder 启动的 ChatGPT / Codex 桌面端也能读取本机代理。适用于浏览器可用，但桌面端打开云端对话时卡住、提示 `Codex app-server is not available` 或反复出现 `open_timeout` 的情况。

**[下载 ZIP](https://github.com/Liruinian/chatgpt-proxy-sync/archive/refs/heads/main.zip)** · [检查连接](#检查连接) · [卸载](#卸载)

> 这是一个非官方工具。它会影响当前用户此后启动、且读取代理环境变量的其他应用及其子进程。只在信任本机代理并了解影响时安装。若已有其他代理同步服务，请先用原工具停用它，避免两个服务争用同一组变量。

## 在 Mac 上使用

1. 在代理软件中开启**系统代理**，选择支持 HTTP CONNECT 的本机 HTTP 或混合端口。例如 `127.0.0.1:7897`。工具会自动读端口。
2. 解压整个 ZIP，双击 **`Install.command`**。看到「代理变量已核对」后再继续。无需 `sudo`、Homebrew 或额外安装 Node.js。
3. 保存正在进行的工作，按 **⌘Q** 完全退出 ChatGPT 或 Codex，再从原图标打开。重试刚才失败的云端对话。无需重启 Mac。

若双击时提示没有执行权限，先检查脚本内容。确认来源可信后，在解压目录中打开终端，运行 `/bin/bash Install.command`。安装后可以移动下载目录，建议保留三个入口以便日后检查或卸载。

| 双击入口 | 作用 |
| --- | --- |
| [Install.command](Install.command) | 安装或更新当前用户的登录启动项，立即同步一次，此后约每 30 秒检查一次 |
| [Status.command](Status.command) | 检查启动项、系统代理、本机监听端口和登录会话环境变量，不访问外网 |
| [Uninstall.command](Uninstall.command) | 停止同步，移除工具文件，清理本工具设置且仍未被外部更改的变量 |

## 检查连接

双击 `Status.command`，根据输出处理。

| 看到的结果 | 下一步 |
| --- | --- |
| 代理环境已就绪 | 确认应用已完全退出并重新启动，打开之前失败的云端对话，检查能否加载历史并正常收发 |
| 代理已关闭或端口未就绪 | 确认代理软件正在运行，系统 HTTP 或 HTTPS 代理指向其本机 HTTP 或混合端口。等约 30 秒再检查 |
| 已保留外部设置 | 其他工具可能已经在管理相同变量。检查原同步服务和登录项，排除冲突后再试 |
| 启动项未加载 | 重新安装，在系统设置的「通用 → 登录项与扩展」中检查后台运行权限 |
| 只能在浏览器中使用 | 确认代理允许 TCP 443 和 WebSocket Upgrade，检查绕过列表、客户端版本和 [OpenAI 的网络建议](https://help.openai.com/en/articles/9247338-network-recommendations-for-chatgpt-errors-on-web-and-apps) |

**可选的 HTTPS 连通性检查**需要在解压目录中手动运行。它通过检测到的代理向 `codex-cloud-backend.chatgpt.com` 发送一次无登录凭据的 HTTPS HEAD 请求，保持 TLS 证书验证开启。

```bash
/bin/bash proxy-sync.sh probe
```

代理 `CONNECT 200` 和目标返回 `401` 或 `403` 只说明这次请求建立了隧道并收到了 HTTPS 响应。登录状态和实际 WebSocket 是否可用，仍需要在客户端验证。部分客户端版本或网络路径可能忽略这些变量。

## 适用范围与行为

- 使用 macOS 自带的 Bash、awk、`scutil`、`nc` 和 `launchctl`。读取系统代理顶层的 HTTP/HTTPS 配置。仅接受 `127.0.0.1`、`localhost` 和 `::1` 上的免认证 HTTP 代理。仅启用一项时，两种流量共用这个端口。即使目标是 HTTPS，本机 HTTP CONNECT 代理的地址也使用 `http://`。
- 暂不支持 PAC、自动发现、仅 SOCKS、远端代理、需要账号密码的代理及仅通过虚拟网卡转发的配置。检测到不支持的配置、系统关闭代理或端口不可连接时，暂停同步并撤回自有变量。系统配置临时读取失败时保留上次结果。
- 用户级 [LaunchAgent](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingLaunchdJobs.html) 登录后运行，每次检查完成即退出。进程列表中可能看不到常驻进程。应用启动时取得环境变量，切换端口、启停代理或卸载后，**已经运行的应用需要重开**。若应用随登录启动，可能早于第一次同步。
- 管理 `HTTP_PROXY`、`HTTPS_PROXY`、对应的小写变量及 `NODE_USE_ENV_PROXY=1`。已有非空值会保留，遇到冲突暂停同步。未配置 `NO_PROXY` 和 `no_proxy` 时，为两者设置 `localhost,127.0.0.1,::1,[::1],.local`。已有任一绕过列表时沿用原值。**不会自动转换 macOS 系统代理的全部例外规则**，依赖公司内网或自定义绕过规则的用户应先核对。
- 工具不改系统网络设置、应用包、证书、`.zshrc` 或 `.zshenv`，不读取聊天记录和登录令牌。常规同步只探测本机端口。磁盘记录限于本工具写入的变量及安装文件。

## 卸载

双击 `Uninstall.command`，再完全退出并重开受影响的应用。即使原下载目录已删除，也可以在终端运行已安装的副本。

```bash
/bin/bash "$HOME/Library/Application Support/ChatGPTProxySync/proxy-sync.sh" uninstall
```

安装文件位于 `~/Library/Application Support/ChatGPTProxySync/`，启动项位于 `~/Library/LaunchAgents/io.github.liruinian.chatgpt-proxy-sync.plist`。若启动项文件被手工修改，工具会停止覆盖和删除操作，提示检查。

## 测试及参考

开发测试在仓库根目录运行 `bash tests/run.sh`。需要 Bash 和支持环境代理的 Node.js（建议 24.5+）。macOS 使用系统 `plutil`，其他平台的模拟测试使用 Python 3 验证 plist。测试在临时用户目录中模拟系统代理、端口和 launchd，另有独立 Node.js 进程对本地测试代理发起真实的 CONNECT 请求。测试不连接真实账号。

此方案参考了 [OpenAI Codex #49829 中的 macOS 反馈](https://github.com/openai/codex/issues/49829#issuecomment-7526289485)、[Linux 对照测试](https://github.com/openai/codex/issues/49829#issuecomment-8063326166) 和 [Node.js 内置代理文档](https://nodejs.org/api/http.html#built-in-proxy-support)。这些反馈针对特定版本的云端 WebSocket。初版在 Windows 的 Git Bash 中完成模拟测试，仍待真实 Mac 和登录会话验证。

相关社区项目包括采用单独启动器的 [dot-codex-connection-fix](https://github.com/harcuelee/dot-codex-connection-fix) 和同步终端与 GUI 代理的 [mac-proxy-porter](https://github.com/Lego1997/mac-proxy-porter)。
