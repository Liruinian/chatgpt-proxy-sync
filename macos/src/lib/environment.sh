# Sourced by proxy-sync.sh. Compatible with the system Bash 3.2 on macOS.
# Keep uppercase and lowercase records distinct on case-insensitive APFS.
KEYS=(HTTP_PROXY http_proxy HTTPS_PROXY https_proxy NO_PROXY no_proxy NODE_USE_ENV_PROXY)
BASE_BYPASS='localhost,127.0.0.1,::1,[::1],.local'

read_proxy() {
    local result extra
    if ! result=$(scutil --proxy | LC_ALL=C awk -f "$ROOT/lib/proxy.awk"); then
        result=invalid
    fi
    read -r mode http_url https_url extra <<< "$result"
    bypass_list="$BASE_BYPASS${extra:+,$extra}"
    case "$mode" in
        active) printf '本机代理  HTTP %s   HTTPS %s\n' "$http_url" "$https_url" ;;
        off) echo '系统 HTTP 和 HTTPS 代理已关闭。' ;;
        unsupported) echo '仅支持免认证的本机 HTTP 或混合代理端口。请检查 PAC、自动发现、代理地址和类型。' ;;
        *) mode=invalid; echo '暂时无法读取完整的系统代理，保留原状。' >&2 ;;
    esac
}

listening() {
    local endpoint=${1#http://} host
    host=${endpoint%:*}
    host=${host#\[}
    host=${host%\]}
    nc -z -G 2 -w 2 "$host" "${endpoint##*:}" </dev/null >/dev/null 2>&1
}

ports_ready() {
    if ! listening "$https_url" || { [[ "$http_url" != "$https_url" ]] && ! listening "$http_url"; }; then
        echo '本机端口未就绪。请先开启代理软件，检查 HTTP 或混合端口。'
        return 1
    fi
}

get_value() {
    local code
    # launchctl may report an absent variable with no output and status 1.
    if current=$(launchctl getenv "$1"); then
        return 0
    else
        code=$?
        if [[ $code == 1 && -z "$current" ]]; then return 0; fi
        printf '无法读取 %s，请检查登录会话。\n' "$1" >&2
        return 1
    fi
}

read_entry() {
    local key=$1 pending
    case "$key" in
        http_proxy|https_proxy|no_proxy) record="$APP_DIR/owned.lower.$key" ;;
        *)      record="$APP_DIR/owned.upper.$key" ;;
    esac
    owned=''
    [[ ! -f "$record" ]] || IFS= read -r owned < "$record" || return 1
    get_value "$key" || return 1
    # A previous run may have stopped between setenv and the final rename.
    if [[ -f "$record.new" ]] && IFS= read -r pending < "$record.new" &&
       [[ -n "$pending" && "$current" == "$pending" ]]; then
        owned=$pending
    fi
}

clear_owned() {
    local key failed=0
    for key in "${KEYS[@]}"; do
        read_entry "$key" || { failed=1; continue; }
        [[ -f "$record" || -f "$record.new" ]] || continue
        if [[ -n "$owned" && "$current" == "$owned" ]]; then
            if ! launchctl unsetenv "$key" || ! get_value "$key" || [[ -n "$current" ]]; then
                printf '无法清理 %s，保留记录以便重试。\n' "$key" >&2
                failed=1
                continue
            fi
        fi
        rm -f "$record" "$record.new" || failed=1
    done
    return "$failed"
}

# Do not shadow an existing lowercase proxy with an uppercase one or vice versa.
# Only manage bypass lists if neither spelling has an external value.
prepare_values() {
    local i key conflict=0
    external_bypass=0
    desired=("$http_url" "$http_url" "$https_url" "$https_url" "$bypass_list" "$bypass_list" 1)
    for i in "${!KEYS[@]}"; do
        key=${KEYS[i]}
        read_entry "$key" || return 1
        [[ -n "$current" && "$current" != "$owned" ]] || continue
        if [[ "$key" == NO_PROXY || "$key" == no_proxy ]]; then
            external_bypass=1
        elif [[ "$current" != "${desired[i]}" ]]; then
            printf '已保留外部设置 %s。请先检查其他代理同步工具。\n' "$key"
            conflict=1
        fi
    done
    if [[ $external_bypass == 1 ]]; then
        echo '已沿用现有的代理例外。请确认其中没有需要通过代理访问的域名。'
    fi
    return "$conflict"
}

write_value() {
    local key=$1 target=$2
    read_entry "$key" || return 1
    if [[ -f "$record.new" ]]; then
        if [[ -n "$owned" && "$current" == "$owned" && "$current" == "$(<"$record.new")" ]]; then
            mv -f "$record.new" "$record" || return 1
        else
            rm -f "$record.new" || return 1
        fi
    fi
    if [[ -n "$current" && "$current" != "$owned" ]]; then
        # An equal, preexisting value is not ours to remove on uninstall.
        [[ -z "$owned" ]] || rm -f "$record" || return 1
        [[ "$current" == "$target" || -z "$target" ]]
        return
    fi
    [[ "$current" != "$target" ]] || return 0
    if [[ -z "$target" ]]; then
        launchctl unsetenv "$key" && get_value "$key" && [[ -z "$current" ]] || return 1
        rm -f "$record" || return 1
    else
        # Keep both our previous and pending values until setenv is verified.
        printf '%s\n' "$target" > "$record.new" || return 1
        if ! launchctl setenv "$key" "$target" || ! get_value "$key" || [[ "$current" != "$target" ]]; then
            return 1
        fi
        mv -f "$record.new" "$record" || return 1
    fi
}

sync_proxy() {
    local i key target
    read_proxy
    if [[ "$mode" == invalid ]]; then return 1; fi
    if [[ "$mode" != active ]] || ! ports_ready; then
        clear_owned || return 1
        echo '同步已暂停。只清理本工具设置的变量，等待下次检查。'
        return 0
    fi
    if ! prepare_values; then
        clear_owned || return 1
        echo '本次未启用同步。'
        return 1
    fi
    for i in "${!KEYS[@]}"; do
        key=${KEYS[i]}
        target=${desired[i]}
        if [[ $external_bypass == 1 && ( "$key" == NO_PROXY || "$key" == no_proxy ) ]]; then
            target=''
        fi
        if ! write_value "$key" "$target"; then
            printf '写入或核对 %s 失败，撤回本工具的代理设置。\n' "$key" >&2
            clear_owned || return 1
            return 1
        fi
    done
    echo '代理变量已核对，NODE_USE_ENV_PROXY=1。请用 ⌘Q 完全退出目标应用，再从原图标打开。'
}
