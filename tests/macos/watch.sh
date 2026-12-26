#!/bin/bash
# Exercise the actual watcher with a harmless stand-in for the sync script.
# No launchctl calls and no edits to the machine's network configuration.
set -euo pipefail
cd "$(dirname "$0")/../../macos/src"
if [[ $(uname -s) != Darwin || ! -x /usr/bin/xcode-select || ! -d "$(/usr/bin/xcode-select -p 2>/dev/null)" ]]; then
    echo 'Skipping native macOS watcher test (no macOS SDK).'
    exit 0
fi
box=$(mktemp -d "${TMPDIR:-/tmp}/proxy-watch.XXXXXXXX")
cleanup() {
    if [[ -n ${pid:-} ]]; then
        kill "$pid" 2>/dev/null || :
        wait "$pid" 2>/dev/null || :
    fi
    rm -rf -- "$box"
}
trap cleanup EXIT
/usr/bin/clang -Wall -Wextra -Werror -framework CoreFoundation -framework SystemConfiguration \
    lib/watch-proxy.c -o "$box/watch"
cat > "$box/fake sync.sh" <<'SCRIPT'
[[ $# == 1 && $1 == sync ]] || exit 2
echo "$1" >> "$(dirname "$0")/calls"
SCRIPT
"$box/watch" "$box/fake sync.sh" &
pid=$!
for ((i=0; i<50; i++)); do
    if [[ -s "$box/calls" ]]; then break; fi
    sleep 0.1
done
[[ -s "$box/calls" && $(head -1 "$box/calls") == sync ]]
# Restricted test environments can deny access to configd. In that case
# the helper must still sync once and hand control back to launchd.
if kill -0 "$pid" 2>/dev/null; then
    echo 'Native watcher started and dispatched its initial sync.'
else
    wait "$pid"
    pid=''
    echo 'Verified native watcher fallback with unavailable configd.'
fi
