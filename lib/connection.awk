# Summarize only durable WebSocket state transitions. Never echo a log line,
# an arbitrary field value or an identifier. Timestamps are normalized UTC.
function valid_time(ts,   y,m,d,maxday) {
    if (ts !~ /^20[0-9][0-9]-[01][0-9]-[0-3][0-9]T[0-2][0-9]:[0-5][0-9]:[0-5][0-9][.][0-9][0-9][0-9]Z$/) return 0
    y = substr(ts, 1, 4) + 0
    m = substr(ts, 6, 2) + 0
    d = substr(ts, 9, 2) + 0
    maxday = (m == 2 ? 28 + (y % 4 == 0) : (m == 4 || m == 6 || m == 9 || m == 11 ? 30 : 31))
    return m >= 1 && m <= 12 && d >= 1 && d <= maxday && substr(ts, 12, 2) + 0 < 24
}

/\[AppServerConnection\] app_server_connection[.]state_changed / {
    if (!valid_time($1)) next
    durable = websocket = initialized = 0
    state = "unknown"
    for (i = 2; i <= NF; i++) {
        if ($i == "hostId=durable") durable = 1
        if ($i == "transport=websocket") websocket = 1
        if ($i == "initialized=true") initialized = 1
        if ($i ~ /^next=(connecting|connected|error|disconnected)$/) state = substr($i, 6)
    }
    if (!durable || !websocket) next
    if (state == "connected" && !initialized) state = "unknown"
    if (state == "error") errors++
    if (state == "connected") successes++
    if ($1 >= latest) {
        latest = $1
        result = state
    }
}
END { print (result ? result : "unknown"), (latest ? latest : "-"), successes + 0, errors + 0 }
