# 开发与打包

## 目录

| 目录 | 内容 |
| --- | --- |
| [macos/](../macos/) | Finder 入口、用户说明和 `src/` 下的 Bash、awk、C 源码 |
| [windows/](../windows/) | Windows 入口、用户说明和 `src/` 下的 PowerShell 源码 |
| [tests/macos/](../tests/macos/) | 系统代理解析、环境变量、安装卸载、连接记录、原生监听和 Node 代理测试 |
| [tests/windows/](../tests/windows/) | PowerShell 模拟测试 |
| [tools/](../tools/) | 打包脚本和可选的联网诊断 |

请从仓库根目录运行下列命令。两个平台的安装入口只依赖各自的 `src/`。调整源码目录时，请同步检查入口、测试和发布清单。不要更换已安装副本的路径或登录项名称，否则老版本可能无法原地升级。

## 测试

macOS 测试需要 Bash 和支持环境代理的 Node.js，建议使用 Node.js 24.5 或更高版本。安装卸载测试使用临时用户目录和模拟登录环境。Node 测试只连接本机回环端口。已有命令行工具时，测试还会编译原生监听器。

```bash
/bin/bash tests/macos/run.sh
```

在 Windows PowerShell 中执行以下命令。测试用临时目录和模拟对象代替注册表、用户环境和后台进程。也可以在装有 PowerShell 7 的其他系统运行这些测试。发布前应在目标机器上另行检查登录项和桌面入口。

```powershell
$ErrorActionPreference = 'Stop'
Get-ChildItem .\tests\windows\*.ps1 | ForEach-Object { & $_.FullName }
```

**可选的联网诊断**需要一个新启动的终端、Node.js 24.5 或更高版本，以及指向 `127.0.0.1` 的代理环境。它会向 `codex-cloud-backend.chatgpt.com` 发送一次不带登录凭据的 HTTPS HEAD 请求，检查代理路径和 TLS。客户端登录状态仍需在应用内验证。

```bash
node tools/CheckLiveProxy.cjs
```

## 发布

在目标提交上使用 Python 3.9 或更高版本和 Git 打包。下面以 `v1.0.0` 为例。

```bash
python3 tools/package.py v1.0.0 --ref HEAD
python3 tests/archives.py dist
```

打包脚本只从指定提交读取清单内的文件，忽略工作区修改和未跟踪文件。请先提交要发布的内容。复现已发布的版本时，先获取相应标签，再把 `--ref HEAD` 改为 `--ref v1.0.0`。

`dist/` 中包括两个可单独分发的 ZIP 和一份 `SHA256SUMS.txt`。ZIP 文件名固定，方便 README 直接链接到最新版本。解压目录名带版本号。每个包只包含对应系统的入口、说明、源码和 MIT 许可证。Windows 批处理使用 CRLF，PowerShell 文件保留 UTF-8 BOM，Mac 入口保留执行权限。

发布前请从 ZIP 解压到新目录，检查三个入口及源码路径。将 GitHub Release 指向同一提交，上传上面三个文件。发布后匿名下载并复核校验值。

## 参考

- [OpenAI Codex #49829 的 macOS 反馈](https://github.com/openai/codex/issues/49829#issuecomment-7526289485)、[Windows 实测记录](https://github.com/openai/codex/issues/49829#issuecomment-7546911802)和 [Linux 对照测试](https://github.com/openai/codex/issues/49829#issuecomment-8063326166)记录了不同系统的连接表现。
- [Node.js 内置代理文档](https://nodejs.org/api/http.html#built-in-proxy-support)介绍了如何使用代理环境变量。
- 相关社区项目有 [dot-codex-connection-fix](https://github.com/harcuelee/dot-codex-connection-fix) 和 [mac-proxy-porter](https://github.com/Lego1997/mac-proxy-porter)。
