#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../macos/src"
event='info [AppServerConnection] app_server_connection.state_changed hostId=durable transport=websocket'
stamp='2026-12-26T15:10:12.123Z'
later='2026-12-26T15:11:12.123Z'
success="$stamp $event next=connected initialized=true"
failure="$later $event initialized=false next=error"

check() {
    local expected=$1 result
    shift
    result=$(printf '%s\n' "$@" | LC_ALL=C awk -f lib/connection.awk)
    if [[ "$result" != "$expected" ]]; then
        echo "Expected $expected, got $result" >&2
        exit 1
    fi
}
check 'unknown - 0 0' "${success/durable/local}" "${success/websocket/stdio}" \
    "${success/12-26/02-31}" "${success/state_changed/other}" "arbitrary text"
check "connected $stamp 1 0" "$success"
check "error $later 1 1" "$failure" "$success"
check "connecting $later 1 0" "$success" "${failure/next=error/next=connecting}"
check "unknown $stamp 0 0" "${success/true/trueish}"
check "unknown $later 1 0" "$success" "${failure/next=error/next=connected}"
check "disconnected $later 1 0" "$success" "${failure/next=error/next=disconnected}"

if [[ $(uname -s) == Darwin ]]; then
    box=$(mktemp -d "${TMPDIR:-/tmp}/proxy-logs.XXXXXXXX")
    trap 'rm -rf -- "$box"' EXIT
    export HOME="$box/test home"
    source ./proxy-sync.sh
    logs="$HOME/Library/Logs/com.openai.codex/2026/12/26"
    mkdir -p "$logs"
    show_connection | grep '暂无可识别' >/dev/null
    printf '%s\n' "$success" > "$logs/codex-desktop-1.log"
    printf '%s\n' "$failure" > "$logs/other.log"
    ln -s other.log "$logs/codex-desktop-2.log"
    printf '%s\n' "$failure" > "$logs/codex-desktop-3.log"
    dd if=/dev/zero bs=1048576 count=1 2>/dev/null | tr '\000' 'x' >> "$logs/codex-desktop-3.log"
    result=$(show_connection)
    [[ "$result" == *"$stamp  connected"* ]] || { echo "Incorrect log tail or symlink handling"; exit 1; }
    printf '\n%s\n' "$failure" >> "$logs/codex-desktop-3.log"
    result=$(show_connection)
    [[ "$result" == *"$later  error"* ]] || { echo "Did not recognize newest complete event"; exit 1; }
fi
echo 'Connection history tests passed.'
