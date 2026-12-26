#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../macos/src"

count=0
check() {
    local expected="$1" actual
    count=$((count + 1))
    actual=$(LC_ALL=C awk -f lib/proxy.awk)
    if [[ $actual != "$expected" ]]; then
        printf 'parser case %d: expected <%s>, got <%s>\n' "$count" "$expected" "$actual" >&2
        exit 1
    fi
}

snapshot() {
    local expected="$1"
    shift
    check "$expected" < <(printf '%s\n' '<dictionary> {' "$@" '}')
}

local_url=http://127.0.0.1:7897
local_both="active $local_url $local_url"
http=('HTTPEnable : 1' 'HTTPProxy : 127.0.0.1' 'HTTPPort : 7897')

# A mixed-port HTTP/SOCKS proxy, plus unrelated per-interface settings.
check "$local_both" <<'PROXY'
<dictionary> {
  ExceptionsList : <array> {
    0 : *.local
    1 : ::1/128
  }
  FTPPassive : 1
  HTTPEnable : 1
  HTTPPort : 7897
  HTTPProxy : 127.0.0.1
  HTTPSEnable : 1
  HTTPSPort : 7897
  HTTPSProxy : 127.0.0.1
  SOCKSEnable : 1
  SOCKSPort : 7897
  SOCKSProxy : 127.0.0.1
  __SCOPED__ : <dictionary> {
    en0 : <dictionary> {
      HTTPEnable : 1
      HTTPPort : 9000
      HTTPProxy : remote.example
      ProxyAutoConfigEnable : 1
    }
  }
}
PROXY

snapshot "$local_both" "${http[@]}" 'HTTPSEnable : 0' 'HTTPSPort : 0' 'ProxyAutoConfigEnable : 0'
snapshot "$local_both" 'HTTPSEnable : 1' 'HTTPSProxy : 127.0.0.1' 'HTTPSPort : 7897'
snapshot "active $local_url http://localhost:65535" "${http[@]}" \
    'HTTPSEnable : 1' 'HTTPSProxy : LOCALHOST' 'HTTPSPort : 65535'
for host in '::1' '[::1]'; do
    snapshot 'active http://[::1]:1 http://[::1]:1' 'HTTPEnable:1' "HTTPProxy: $host" 'HTTPPort : 1'
done

# Only exceptions from the global array apply. Preserve the wildcard boundary
# and emit explicit IPv4 ranges for Node in addition to CIDRs for curl.
exceptions='ExceptionsList : <array> {'
snapshot "$local_both *.internal.test,printer,192.168.1.12" "${http[@]}" "$exceptions" \
    '0 : *.INTERNAL.test' '1 : *.internal.test' '2 : printer' '3 : 192.168.1.12' \
    '4 : localhost' '5 : <local>' '6 : *.local' '}' \
    '__SCOPED__ : <dictionary> {' "$exceptions" '0 : scoped.invalid' '}' '}'
snapshot "$local_both 10.0.0.0/8,10.0.0.0-10.255.255.255,172.16.0.0/12,172.16.0.0-172.31.255.255" \
    "${http[@]}" "$exceptions" '0 : 10.0.0.0/8' '1 : 172.17.1.2/12' '}'
snapshot "$local_both 192.168.0.9/32,192.168.0.9" "${http[@]}" "$exceptions" '0 : 192.168.0.9/32' '}'
snapshot unsupported "${http[@]}" "$exceptions" '0 : *' '}'
snapshot "$local_both" "${http[@]}" "$exceptions" '0 : 999.0.0.1' '1 : 10.0.0.0/33' \
    '2 : example.org,*' '3 : bad name' '4 : https://bad' '5 : $(echo hello)' '6 : ::1/128' '}'
snapshot "$local_both" "${http[@]}" 'Ignored : <array> {' '0 : *' '}'

check off <<< '<dictionary> {}'
snapshot off 'HTTPEnable : 0' 'HTTPProxy : remote.example' 'SOCKSEnable : 0'
snapshot off '__SUPPLEMENTAL__ : <array> {' '0 : <dictionary> {' "${http[@]}" '}' '}'
snapshot unsupported 'SOCKSEnable : 1' 'SOCKSProxy : localhost' 'SOCKSPort : 1080'
for flag in ProxyAutoConfigEnable ProxyAutoDiscoveryEnable HTTPRequiresPassword HTTPProxyRequiresPassword; do
    snapshot unsupported "${http[@]}" "$flag : 1"
done
snapshot unsupported "${http[@]}" 'HTTPUser : example'
snapshot unsupported "${http[@]}" 'HTTPSEnable : 1' 'HTTPSProxy : localhost' \
    'HTTPSPort : 7897' 'HTTPSUser : example'
# Pass literal shell syntax as untrusted data.
# shellcheck disable=SC2016
for host in '192.168.1.1' '127.0.0.1.example' 'user:pass@127.0.0.1' '$(echo localhost)' 'http://localhost'; do
    snapshot unsupported 'HTTPEnable : 1' "HTTPProxy : $host" 'HTTPPort : 7897'
done

check invalid <<< ''
check invalid <<< 'No such key'
check invalid <<< '<dictionary> {'
snapshot invalid 'HTTPEnable : true'
snapshot invalid 'HTTPEnable : 1' 'HTTPProxy : localhost'
snapshot invalid 'HTTPEnable : 1' 'HTTPPort : 7897'
snapshot invalid "${http[@]}" 'HTTPPort : 9999'
snapshot invalid "${http[@]}" 'HTTPSEnable : 1'
for port in '0' '-1' '65536' '3.14' '1e3' '8080 extra' '8080; echo bad'; do
    snapshot invalid 'HTTPEnable : 1' 'HTTPProxy : localhost' "HTTPPort : $port"
done
printf 'Parser tests passed (%d cases).\n' "$count"
