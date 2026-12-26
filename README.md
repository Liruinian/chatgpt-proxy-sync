# ChatGPT Proxy Sync

当浏览器能正常打开 ChatGPT，桌面端却一直显示“正在连接”或 `request timed out`，可以试试这个工具。它把本机系统代理同步到当前用户的环境变量，供从开始菜单、Dock 或 Finder 启动的 ChatGPT 和 Codex 读取。

## 下载

| 系统 | 下载最新稳定版 | 解压后双击 | 检查连接 | 卸载 |
| --- | --- | --- | --- | --- |
| Windows | [下载 Windows ZIP](https://github.com/Liruinian/chatgpt-proxy-sync/releases/latest/download/ChatGPT-Proxy-Sync-Windows.zip) | `Install-Windows.cmd` | `Status-Windows.cmd` | `Uninstall-Windows.cmd` |
| macOS | [下载 macOS ZIP](https://github.com/Liruinian/chatgpt-proxy-sync/releases/latest/download/ChatGPT-Proxy-Sync-macOS.zip) | `Install.command` | `Status.command` | `Uninstall.command` |

[版本说明](https://github.com/Liruinian/chatgpt-proxy-sync/releases/latest) · [SHA-256 校验值](https://github.com/Liruinian/chatgpt-proxy-sync/releases/latest/download/SHA256SUMS.txt) · [让 Agent 安装](#agent-install) · [使用指南](docs/usage.md)

> **安装前请确认代理来源可信。** 这是非官方工具。它会为当前用户添加登录启动项。其他读取代理环境变量的新应用和子进程也可能使用这个代理。

## 安装和验证

1. 在代理软件里开启系统代理。请使用免认证的本机 HTTP 或混合端口，例如 `127.0.0.1:7897`。工具会自动读取端口。
2. 下载对应系统的 ZIP，**完整解压**，保留 `src` 文件夹。双击上表中的安装文件。无需管理员权限。
3. 看到代理环境已就绪后，保存工作。Windows 用户从系统托盘退出客户端，Mac 用户按 ⌘Q。再从原图标打开，无需重启电脑。
4. 重试之前失败的云端对话，双击检查文件。核对最近记录的时间是否晚于重开时间。看到 `connected` 且对话能加载，才说明本次连接成功。

代理端口变化后，工具会更新登录环境。已运行的应用需要重新打开才能取得新值。只切换代理节点且端口不变时，通常无需重开。

仅使用 PAC、SOCKS 或虚拟网卡的配置不适用。若系统拦截未签名的脚本，请先核实来源并查看[平台说明](docs/usage.md)。不要同时运行多个代理同步工具。

<a name="agent-install"></a>

## 让 Agent 安装

如需让本机的 Agent 操作，可以复制下面这段话。手动安装和 Agent 安装任选其一。

```text
请为当前用户安装 ChatGPT Proxy Sync，启用登录同步并检查状态。保留当前 ChatGPT 和 Codex 会话，不要重启客户端。
如果当前目录没有完整源码，请在新目录中克隆 https://github.com/Liruinian/chatgpt-proxy-sync.git 并进入仓库。
先阅读 README 和对应平台的脚本，根据本机系统选一组命令，在仓库根目录执行。

Windows PowerShell
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\windows\src\ProxySync.ps1 -Action Install
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\windows\src\ProxySync.ps1 -Action Status

macOS
/bin/bash ./macos/src/proxy-sync.sh install
/bin/bash ./macos/src/proxy-sync.sh status

请保留现有的外部设置，不要写死端口或提权。报告登录项、端口和环境的状态。
若代理环境就绪，请提醒我保存工作、完全退出并重新打开客户端。重开前把云端连接标为待验证。
```

## 项目结构

[windows/](windows/) 和 [macos/](macos/) 分别放各自的启动入口、使用说明和源码。[tests/](tests/) 按平台分组。[tools/](tools/) 包含打包和诊断脚本。

[开发与打包](docs/development.md) · [问题反馈](https://github.com/Liruinian/chatgpt-proxy-sync/issues) · [MIT 许可证](LICENSE)
