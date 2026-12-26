#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../macos/src"

fixture=$(mktemp -d "${TMPDIR:-/tmp}/proxy-sync.XXXXXXXX")
trap 'rm -rf -- "$fixture"' EXIT
export HOME="$fixture/test home"
mkdir -p "$HOME" "$fixture/upper" "$fixture/lower"
source ./proxy-sync.sh

# Emulate launchd independently of both the process environment and the
# installer's ownership records. APFS often ignores case in filenames.
launchctl() {
    [[ $1 != print ]] || return 0
    local file="$fixture/upper/$2"
    case "$2" in http_proxy|https_proxy|no_proxy) file="$fixture/lower/$2" ;; esac
    case "$1" in
        getenv)
            [[ -f $file ]] || return 1
            printf '%s\n' "$(<"$file")" ;;
        setenv)
            echo "set $2" >> "$fixture/writes"
            [[ $2 != "$fail_key" ]] || return 2
            printf '%s\n' "$3" > "$file" ;;
        unsetenv)
            echo "unset $2" >> "$fixture/writes"
            rm -f "$file" ;;
        *) return 2 ;;
    esac
}

scutil() {
    [[ $1 == --proxy ]] || return 2
    case "$snapshot" in
        off) echo '<dictionary> {}' ;;
        partial) echo '<dictionary> {' ;;
        failed) return 2 ;;
        active)
            printf '%s\n' '<dictionary> {' '  HTTPEnable : 1' \
                '  HTTPProxy : 127.0.0.1' "  HTTPPort : $proxy_port"
            if [[ -n ${exception:-} ]]; then
                printf '%s\n' '  ExceptionsList : <array> {' "    0 : $exception" '  }'
            fi
            echo '}' ;;
    esac
}

nc() {
    while (( $# > 2 )); do shift; done
    [[ $1 == 127.0.0.1 && $2 == "$proxy_port" && $reachable == yes ]]
}

fail_test() {
    printf 'Sync test failed at step %d: %s\n' "$step" "$*" >&2
    cat "$fixture/output" >&2
    exit 1
}

run_sync() {
    local status=0
    step=$((step + 1))
    ( sync_proxy ) > "$fixture/output" 2>&1 || status=$?
    [[ $status == "${1:-0}" ]] || fail_test "unexpected exit $status"
}

expect_value() {
    local actual
    actual=$(launchctl getenv "$1") || fail_test "$1 absent"
    [[ $actual == "$2" ]] || fail_test "$1 expected <$2>, got <$actual>"
}

expect_absent() {
    local name
    for name in "$@"; do
        if launchctl getenv "$name" >/dev/null; then fail_test "$name still set"; fi
    done
}

expect_enabled() {
    local name
    for name in "${proxies[@]}"; do expect_value "$name" "http://127.0.0.1:$proxy_port"; done
    expect_value NODE_USE_ENV_PROXY 1
}

mkdir -p "$APP_DIR"
proxies=(HTTP_PROXY http_proxy HTTPS_PROXY https_proxy)
managed=("${proxies[@]}" NODE_USE_ENV_PROXY NO_PROXY no_proxy)
step=0 snapshot=active proxy_port=7897 reachable=yes fail_key=''
run_sync
expect_enabled
bypass=$(launchctl getenv NO_PROXY)
[[ $bypass == *localhost* && $bypass == *127.0.0.1* ]] || fail_test 'missing loopback bypass'
expect_value no_proxy "$bypass"

: > "$fixture/writes"
run_sync
[[ ! -s $fixture/writes ]] || fail_test 'redundant write'
exception='*.internal.test'
run_sync
expect_value NO_PROXY "$bypass,$exception"
expect_value no_proxy "$bypass,$exception"
exception=''
run_sync
expect_value NO_PROXY "$bypass"
expect_value no_proxy "$bypass"
proxy_port=7898
run_sync
expect_enabled

: > "$fixture/writes"
for snapshot in partial failed; do
    run_sync 1
    expect_enabled
    [[ ! -s $fixture/writes ]] || fail_test 'changed environment after a read failure'
done
snapshot=off
run_sync
expect_absent "${managed[@]}"

snapshot=active
run_sync
expect_enabled
reachable=no
run_sync
expect_absent "${managed[@]}"

# An externally supplied bypass list must not gain a competing lowercase key.
reachable=yes
launchctl setenv NO_PROXY 'corp.test,localhost'
run_sync
expect_enabled
expect_value NO_PROXY 'corp.test,localhost'
expect_absent no_proxy
launchctl setenv https_proxy 'http://localhost:8100'
run_sync 1
expect_value https_proxy 'http://localhost:8100'
expect_value NO_PROXY 'corp.test,localhost'
expect_absent HTTP_PROXY http_proxy HTTPS_PROXY NODE_USE_ENV_PROXY no_proxy

# Uninstall preserves both a preexisting equal value and a later external edit.
launchctl unsetenv https_proxy
launchctl unsetenv NO_PROXY
launchctl setenv HTTP_PROXY "http://127.0.0.1:$proxy_port"
run_sync
expect_enabled
launchctl setenv NODE_USE_ENV_PROXY 0
( clear_owned )
expect_value HTTP_PROXY "http://127.0.0.1:$proxy_port"
expect_value NODE_USE_ENV_PROXY 0
expect_absent http_proxy HTTPS_PROXY https_proxy NO_PROXY no_proxy

# A partial write must not leave any newly installed settings behind.
launchctl unsetenv HTTP_PROXY
launchctl unsetenv NODE_USE_ENV_PROXY
fail_key=HTTPS_PROXY
run_sync 1
expect_absent "${managed[@]}"
printf 'Sync tests passed (%d steps).\n' "$step"
