# Parse one scutil --proxy snapshot. Only the root dictionary applies globally.
# Active rows have two validated URLs and an optional comma-delimited
# extension to the fixed local bypass list. Never emit raw scutil text.
BEGIN {
    split("localhost 127.0.0.1 ::1 [::1] .local *.local ::1/128", defaults, " ")
    for (i in defaults) seen[defaults[i]] = 1
}

function append_rule(rule) {
    if (rule in seen) return
    seen[rule] = 1
    extra = extra (extra ? "," : "") rule
    # Leave headroom for launchctl and other environment variables.
    if (length(extra) > 8192) bad = 1
}

function dotted(n) {
    return sprintf("%d.%d.%d.%d", int(n / 16777216), int(n / 65536) % 256, int(n / 256) % 256, n % 256)
}

function add_exception(rule,    parts, octets, n, i, ip, size, first, name) {
    rule = tolower(rule)
    if (rule in seen || rule == "<local>") return
    if (rule == "*") { unsupported = 1; return }
    if (rule ~ /^[0-9.]+(\/[0-9]+)?$/) {
        n = split(rule, parts, "/")
        if (split(parts[1], octets, ".") != 4) return
        ip = 0
        for (i = 1; i <= 4; i++) {
            if (octets[i] !~ /^(0|[1-9][0-9]?[0-9]?)$/ || octets[i] > 255) return
            ip = ip * 256 + octets[i]
        }
        if (n == 1) { append_rule(rule); return }
        if (parts[2] !~ /^([1-9]|[12][0-9]|3[0-2])$/) return
        # Node 24 understands address ranges, curl understands CIDRs.
        size = 2 ^ (32 - parts[2])
        first = int(ip / size) * size
        append_rule(dotted(first) "/" parts[2])
        if (size == 1) append_rule(dotted(first))
        else append_rule(dotted(first) "-" dotted(first + size - 1))
        return
    }
    name = rule
    sub(/^\*\./, "", name)
    if (length(name) > 253 || name !~ /^[a-z0-9_][a-z0-9_.-]*$/ || name ~ /[.][.]|[.-]$/) return
    append_rule(rule)
}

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
        if (depth == 2) in_exceptions = 0
        depth--
        next
    }
    if ($0 ~ /:[[:space:]]*<(array|dictionary)>[[:space:]]*[{]$/) {
        if (depth == 1 && $0 ~ /^ExceptionsList[[:space:]]*:[[:space:]]*<array>/) in_exceptions = 1
        depth++
        next
    }
    if (depth == 2 && in_exceptions && sub(/^[0-9]+[[:space:]]*:[[:space:]]*/, "")) {
        add_exception($0)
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
    else if (http || https) print "active", (http ? http : https), (https ? https : http) (extra ? " " extra : "")
    else if (props["SOCKSEnable"] == 1) print "unsupported"
    else print "off"
}
