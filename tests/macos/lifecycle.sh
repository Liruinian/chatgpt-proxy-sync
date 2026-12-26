#!/bin/bash
# Run the real installer under an isolated HOME with fake launchd, network
# and system configuration. Never change the test machine's login session.
set -euo pipefail
cd "$(dirname "$0")/../../macos/src"
umask 077
repo=$PWD
box=$(mktemp -d "${TMPDIR:-/tmp}/proxy-lifecycle.XXXXXXXX")
trap 'rm -rf -- "$box"' EXIT
export HOME="$box/home & space"
mkdir -p "$HOME" "$box/env"
source ./proxy-sync.sh

if [[ $(command uname -s) != Darwin ]]; then
    plutil() {
        python -c 'import plistlib, sys
p = plistlib.load(sys.stdin.buffer)
assert p["RunAtLoad"] and p["StartInterval"] == 30
assert p["ProgramArguments"][0::2] == ["/bin/bash", "agent"]
assert "home & space/" in p["ProgramArguments"][1]' < "$2"
    }
fi
uname() { echo Darwin; }
nc() { return 0; }
scutil() {
    printf '<dictionary> {\n  HTTPEnable : 1\n  HTTPProxy : localhost\n  HTTPPort : %s\n}\n' "$port"
}
curl() {
    [[ " $* " == *" --proxy http://localhost:$port "* ]] || return 1
    printf '200 401'
}
launchctl() {
    local item="$box/env/upper.$2"
    case "$2" in http_proxy|https_proxy|no_proxy) item="$box/env/lower.$2" ;; esac
    case "$1" in
        print) [[ $2 == "$DOMAIN" || ( $2 == "$SERVICE" && -f "$box/loaded" ) ]] ;;
        bootstrap)
            [[ $2 == "$DOMAIN" && $3 == "$PLIST" && -f "$3" && ! -e "$box/loaded" ]] || return 1
            [[ ! -f "$box/deny" ]] || return 1
            touch "$box/loaded" ;;
        kickstart) [[ $2 == -k && $3 == "$SERVICE" && -f "$box/loaded" ]] && touch "$box/reloaded" ;;
        bootout) [[ $2 == "$SERVICE" ]] && rm "$box/loaded" ;;
        getenv) if [[ -f "$item" ]]; then cat "$item"; fi ;;
        setenv) printf '%s\n' "$3" > "$item" ;;
        unsetenv) rm -f "$item" ;;
        *) return 1 ;;
    esac
}

run() (
    cd "$1"
    # Reload the installed script in an isolated process. The outer test
    # keeps its original APP_DIR and PLIST for independent postconditions.
    # shellcheck source=/dev/null
    source ./proxy-sync.sh
    # Never start a persistent listener or use the real launchd in a fixture.
    build_watcher() {
        [[ -f "$box/compiler" ]] || return 1
        printf '%s\n' '#!/bin/bash' 'printf "%s\n" "$1" > "$HOME/watched"' > "$APP_DIR/.lock/watch-proxy"
        chmod +x "$APP_DIR/.lock/watch-proxy"
    }
    main "$2"
)

port=7897
mkdir -p "$APP_DIR"
if run "$repo" install 2>/dev/null; then echo 'Foreign directory accepted'; exit 1; fi
rmdir "$APP_DIR"
touch "$box/deny"
if run "$repo" install 2>/dev/null; then echo 'Failed bootstrap accepted'; exit 1; fi
[[ -z $(launchctl getenv NODE_USE_ENV_PROXY) ]]
rm "$box/deny"
run "$repo" install
[[ -f "$box/loaded" && -f "$PLIST" && ! -e "$APP_DIR/.lock" ]]
grep -Fq 'home &amp; space/' "$PLIST"
[[ $(launchctl getenv HTTPS_PROXY) == http://localhost:7897 ]]
[[ ! -e "$WATCHER" ]]
run "$APP_DIR" agent
touch "$box/compiler"
mkdir "$APP_DIR/.lock"   # A crash before the PID was written.
run "$repo" install
[[ -x "$WATCHER" && -f "$box/reloaded" ]]
run "$APP_DIR" agent
[[ $(<"$HOME/watched") == "$APP_DIR/proxy-sync.sh" ]]
run "$repo" status
run "$repo" probe
port=9999
# Simulate a stop during port rotation, both before and after setenv.
printf '%s\n' http://localhost:8888 > "$APP_DIR/owned.upper.HTTPS_PROXY.new"
printf '%s\n' http://localhost:8888 > "$APP_DIR/owned.lower.https_proxy.new"
launchctl setenv https_proxy http://localhost:8888
run "$APP_DIR" sync
[[ $(launchctl getenv https_proxy) == http://localhost:9999 ]]
run "$APP_DIR" status

# A local modification must not be erased by a reinstall.
cp "$PLIST" "$box/saved"
echo '<!-- manual edit -->' >> "$PLIST"
if run "$repo" install 2>/dev/null; then echo 'Modified plist overwritten'; exit 1; fi
grep -Fq 'manual edit' "$PLIST"
cp "$box/saved" "$PLIST"
launchctl setenv HTTP_PROXY 'http://localhost:1111'
touch "$APP_DIR/lib/environment.sh.new"
run "$repo" uninstall
[[ ! -e "$APP_DIR" && ! -e "$PLIST" && ! -e "$box/loaded" ]]
[[ $(launchctl getenv HTTP_PROXY) == http://localhost:1111 ]]
[[ -z $(launchctl getenv http_proxy) && -z $(launchctl getenv NODE_USE_ENV_PROXY) ]]
run "$repo" uninstall
echo 'Installer lifecycle tests passed.'
