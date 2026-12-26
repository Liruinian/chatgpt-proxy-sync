#!/bin/bash
# ChatGPT Proxy Sync · macOS
# A single copy of this entry point serves both Finder and the LaunchAgent.
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P) || exit 1
APP_DIR="$HOME/Library/Application Support/ChatGPTProxySync"
LABEL=io.github.liruinian.chatgpt-proxy-sync
WATCHER="$APP_DIR/lib/watch-proxy"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$UID"
SERVICE="$DOMAIN/$LABEL"
# shellcheck source=lib/environment.sh
source "$ROOT/lib/environment.sh" || exit 1

fail() { echo "$*" >&2; exit 1; }
is_loaded() { launchctl print "$SERVICE" >/dev/null 2>&1; }

# Serialize all writers, including the first RunAtLoad during installation.
lock_changes() {
    local lock="$APP_DIR/.lock" pid
    if ! mkdir "$lock" 2>/dev/null; then
        if [[ ! -s "$lock/pid" ]]; then sleep 1; fi
        if [[ -f "$lock/pid" ]] && read -r pid < "$lock/pid" &&
           [[ "$pid" =~ ^[0-9]+$ ]] && ! kill -0 "$pid" 2>/dev/null; then
            rm -f "$lock/pid" "$lock/agent.plist" "$lock/watch-proxy"
            if ! rmdir "$lock" || ! mkdir "$lock"; then fail '无法获取同步锁，请稍后重试。'; fi
        elif [[ ! -s "$lock/pid" ]]; then
            rm -f "$lock/pid"
            rmdir "$lock" 2>/dev/null || :
            mkdir "$lock" 2>/dev/null || fail '无法获取同步锁，请稍后重试。'
        elif [[ "$action" == agent ]]; then
            exit 0
        else
            fail '另一个同步进程正在运行，请稍后重试。'
        fi
    fi
    trap 'release_lock' EXIT
    trap 'exit 1' HUP INT TERM
    printf '%s\n' "$$" > "$lock/pid"
}

release_lock() {
    rm -f "$APP_DIR/.lock/pid" "$APP_DIR/.lock/agent.plist" "$APP_DIR/.lock/watch-proxy"
    rmdir "$APP_DIR/.lock" 2>/dev/null || :
    if [[ "$action" == uninstall ]]; then
        rmdir "$APP_DIR/lib" "$APP_DIR" 2>/dev/null || :
    fi
}

render_plist() {
    local script
    script=$(printf '%s' "$APP_DIR/proxy-sync.sh" | sed 's/&/\&amp;/g;s/</\&lt;/g;s/>/\&gt;/g')
    cat <<PLIST_XML
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$script</string>
    <string>agent</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>StartInterval</key><integer>30</integer>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
PLIST_XML
}

check_paths() {
    local path
    for path in "$APP_DIR" "$APP_DIR/lib" "$APP_DIR/.lock" "$PLIST"; do
        [[ ! -L "$path" ]] || fail "为避免覆盖其他文件，已停止操作。请检查符号链接 $path"
    done
    if [[ -e "$APP_DIR" ]] && ! is_managed; then
        fail "发现同名的非本工具目录，已保留 $APP_DIR"
    fi
    if [[ -e "$PLIST" ]]; then
        if ! is_managed || ! render_plist | cmp -s - "$PLIST"; then
            fail "发现同名或已被修改的启动项，已保留 $PLIST"
        fi
    elif is_loaded && ! is_managed; then
        fail "同名服务已在运行，未做改动。"
    fi
}

is_managed() {
    [[ -f "$APP_DIR/.managed" && ! -L "$APP_DIR/.managed" && "$(<"$APP_DIR/.managed")" == "$LABEL" ]]
}

# Use an optional native listener without prompting for developer tools.
# StartInterval remains in the original plist for machines without a compiler.
build_watcher() {
    [[ -x /usr/bin/xcode-select && -d "$(/usr/bin/xcode-select -p 2>/dev/null)" ]] || return 1
    /usr/bin/clang -Os -framework CoreFoundation -framework SystemConfiguration \
        "$APP_DIR/lib/watch-proxy.c" -o "$APP_DIR/.lock/watch-proxy"
}

install_agent() {
    local file
    echo '将为当前用户安装登录启动项。其他新启动的应用也可能使用这些代理变量。'
    check_paths
    mkdir -p "$HOME/Library/LaunchAgents"
    if [[ ! -d "$APP_DIR" ]]; then
        mkdir -p "$APP_DIR"
        printf '%s\n' "$LABEL" > "$APP_DIR/.managed"
    fi
    lock_changes
    render_plist > "$APP_DIR/.lock/agent.plist"
    plutil -lint "$APP_DIR/.lock/agent.plist" >/dev/null || fail '启动项格式检查失败。'
    mkdir -p "$APP_DIR/lib"
    for file in proxy-sync.sh lib/environment.sh lib/proxy.awk lib/connection.awk lib/watch-proxy.c; do
        cp "$ROOT/$file" "$APP_DIR/$file.new"
        mv -f "$APP_DIR/$file.new" "$APP_DIR/$file"
    done
    if build_watcher; then
        mv -f "$APP_DIR/.lock/watch-proxy" "$WATCHER"
        echo '已启用 macOS 代理变化监听。'
    else
        rm -f "$WATCHER"
        echo '没有可用的原生监听器，采用定期检查。'
    fi
    if [[ ! -e "$PLIST" ]]; then
        mv "$APP_DIR/.lock/agent.plist" "$PLIST"
    fi
    if is_loaded; then
        # Reload an old listener only while holding the writer lock.
        launchctl kickstart -k "$SERVICE" || fail '无法重新载入代理同步服务。'
    else
        if ! launchctl bootstrap "$DOMAIN" "$PLIST" || ! is_loaded; then
            fail '启动项未能加载。请检查「系统设置 → 通用 → 登录项与扩展」后重试，或双击 Uninstall.command 清理。'
        fi
    fi
    echo '登录启动项已加载，每 30 秒检查一次。'
    sync_proxy
}

uninstall_agent() {
    check_paths
    if [[ ! -e "$APP_DIR/.managed" ]]; then echo '当前用户未安装本工具。'; return; fi
    lock_changes
    if is_loaded; then
        launchctl bootout "$SERVICE" || fail '未能停止服务，暂时保留文件，请稍后重试。'
    fi
    clear_owned || fail '部分设置清理失败，请再次运行卸载。'
    rm -f "$PLIST" "$APP_DIR/proxy-sync.sh" "$APP_DIR/lib/environment.sh" "$APP_DIR/lib/proxy.awk"
    rm -f "$APP_DIR/proxy-sync.sh.new" "$APP_DIR/lib/environment.sh.new" "$APP_DIR/lib/proxy.awk.new"
    rm -f "$APP_DIR/lib/connection.awk" "$APP_DIR/lib/connection.awk.new"
    rm -f "$WATCHER" "$WATCHER.c" "$WATCHER.c.new"
    rm -f "$APP_DIR/.managed"
    echo '已卸载。已打开的应用可能保留旧环境，请用 ⌘Q 退出后重开。'
}

# Limit inspection to a small tail of recent desktop logs. Work from relative
# paths with the app's filename shape, even if HOME has spaces or punctuation.
recent_events() (
    local file stamp
    export LC_ALL=C
    cd "$HOME/Library/Logs/com.openai.codex" 2>/dev/null || return 0
    find . -type f -name 'codex-desktop-*.log' -exec stat -f '%m %N' {} + 2>/dev/null |
        sort -nr | sed -n '1,12p' |
        while read -r stamp file; do
            [[ "$file" =~ ^[.]/20[0-9][0-9]/[0-9][0-9]/[0-9][0-9]/codex-desktop-[a-zA-Z0-9_-]+[.]log$ ]] || continue
            [[ -f "$file" && ! -L "$file" ]] || continue
            tail -c 1048576 "$file" 2>/dev/null || :
            printf '\n'
        done
)

show_connection() {
    local summary state stamp successes errors
    if ! summary=$(recent_events | LC_ALL=C awk -f "$ROOT/lib/connection.awk"); then
        echo '无法读取云端连接记录，请在客户端确认。'
        return 0
    fi
    read -r state stamp successes errors <<< "$summary"
    if [[ "$stamp" == - ]]; then
        echo '暂无可识别的云端连接记录。'
    else
        printf '最近的云端连接记录（UTC） %s  %s，日志样本中已初始化 %s 次、出错 %s 次。\n' \
            "$stamp" "$state" "$successes" "$errors"
    fi
    echo '历史记录可能来自旧进程。重开客户端后，请核对时间、connected 状态和原对话能否加载。'
}

show_status() {
    local i key failed=0
    if is_loaded; then
        echo '登录启动项已加载。'
        if [[ -x "$WATCHER" ]]; then
            echo '已安装 macOS 代理变化监听器，另有 30 秒定期检查。'
        else
            echo '每 30 秒检查一次系统代理。'
        fi
    else
        echo '登录启动项未加载。需要自动同步时，请双击 Install.command。'
        failed=1
    fi
    read_proxy
    [[ "$mode" == active ]] || return 1
    if ports_ready; then echo '本机代理端口可连接。'; else failed=1; fi
    prepare_values || return 1
    for i in "${!KEYS[@]}"; do
        key=${KEYS[i]}
        if [[ $external_bypass == 1 && ( "$key" == NO_PROXY || "$key" == no_proxy ) ]]; then
            continue
        fi
        read_entry "$key" || return 1
        if [[ "$current" != "${desired[i]}" ]]; then
            printf '%s 尚未同步。\n' "$key"
            failed=1
        fi
    done
    if [[ "$failed" == 0 ]]; then
        echo '当前登录会话的 HTTP、HTTPS 和 Node 代理环境已就绪。'
        echo '请在完全重开应用后，重试原先失败的云端对话。此检查无法验证登录或 WebSocket 握手。'
    else
        echo '请等待 30 秒后再检查，或重新运行安装。'
    fi
    return "$failed"
}

probe_https() {
    local result
    read_proxy
    [[ "$mode" == active ]] && ports_ready || return 1
    echo '通过本机代理检查 codex-cloud-backend.chatgpt.com，不发送登录凭据。'
    result=$(curl -q --proxy "$https_url" --noproxy '' --connect-timeout 5 --max-time 12 \
        --silent --show-error --head --output /dev/null --write-out '%{http_connect} %{http_code}' \
        https://codex-cloud-backend.chatgpt.com/) || return 1
    printf '代理 CONNECT %s，目标 HTTPS %s。此结果仅用于判断传输层连通性。\n' "${result% *}" "${result#* }"
    [[ "$result" == '200 '* && "${result#* }" != 000 ]]
}

main() {
    action=${1:-help}
    case "$action" in
        install|agent|sync|status|uninstall|probe) ;;
        *) echo '用法  /bin/bash proxy-sync.sh {install|status|probe|uninstall}'; return 2 ;;
    esac
    [[ "$(uname -s)" == Darwin ]] || fail '本工具仅适用于 macOS。'
    [[ $EUID != 0 && "$HOME" == /* && "$HOME" != / ]] || fail '请在已登录的普通用户下运行，无需 sudo。'
    launchctl print "$DOMAIN" >/dev/null 2>&1 || fail '请在 Mac 当前用户的桌面会话中运行。'
    case "$action" in
        install) install_agent ;;
        agent|sync)
            is_managed && [[ -f "$PLIST" ]] || return 0
            if [[ "$action" == agent && -x "$WATCHER" ]]; then
                exec "$WATCHER" "$APP_DIR/proxy-sync.sh"
            fi
            action=agent
            lock_changes
            sync_proxy ;;
        uninstall) uninstall_agent ;;
        status)
            local result=0
            show_status || result=$?
            show_connection
            return "$result" ;;
        probe) probe_https ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    set -euo pipefail
    umask 077
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin
    main "$@"
fi
