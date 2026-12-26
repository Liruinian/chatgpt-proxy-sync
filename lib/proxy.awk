# Parse one scutil --proxy snapshot. Only the root dictionary applies globally.
# Output is a fixed state, optionally followed by two validated HTTP URLs.
{
    sub(/^[[:space:]]+/, "")
    sub(/[[:space:]]+$/, "")
    if ($0 == "") next

    if (!depth) {
        if (started || $0 !~ /^<dictionary>[[:space:]]*[{][[:space:]]*[}]?$/) bad = 1
        started = 1
        depth = ($0 !~ /[}]$/)
        next
    }
    if ($0 == "}") {
        depth--
        next
    }
    if ($0 ~ /:[[:space:]]*<(array|dictionary)>[[:space:]]*[{]$/) {
        depth++
        next
    }
    if (depth != 1) next

    # Split only at the first colon to preserve IPv6 literals.
    colon = index($0, ":")
    if (colon < 2) {
        bad = 1
        next
    }
    key = substr($0, 1, colon - 1)
    sub(/[[:space:]]+$/, "", key)
    value = substr($0, colon + 1)
    sub(/^[[:space:]]+/, "", value)
    if (key in props) bad = 1
    if (key ~ /^(HTTP|HTTPS|SOCKS|ProxyAutoConfig|ProxyAutoDiscovery)Enable$/ && value !~ /^[01]$/) bad = 1
    props[key] = value
}

function endpoint(proto,    host, port) {
    if (props[proto "Enable"] != 1) return ""
    host = tolower(props[proto "Proxy"])
    port = props[proto "Port"]
    if (host == "" || port !~ /^[0-9]+$/ || length(port) > 5 || port + 0 < 1 || port + 0 > 65535) {
        bad = 1
        return ""
    }
    if (host == "::1") host = "[::1]"
    if ((host != "localhost" && host != "127.0.0.1" && host != "[::1]") ||
        props[proto "User"] != "" || props[proto "Password"] != "" ||
        props[proto "RequiresPassword"] == 1 || props[proto "ProxyRequiresPassword"] == 1) {
        unsupported = 1
        return ""
    }
    return sprintf("http://%s:%d", host, port)
}

END {
    http = endpoint("HTTP")
    https = endpoint("HTTPS")
    if (!started || depth || bad) print "invalid"
    else if (unsupported || props["ProxyAutoConfigEnable"] == 1 || props["ProxyAutoDiscoveryEnable"] == 1) print "unsupported"
    else if (http || https) print "active", (http ? http : https), (https ? https : http)
    else if (props["SOCKSEnable"] == 1) print "unsupported"
    else print "off"
}
