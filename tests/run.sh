#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
for script in *.sh *.command lib/*.sh tests/*.sh; do
    "$BASH" -n "$script"
done
"$BASH" tests/parser.sh
"$BASH" tests/connection.sh
"$BASH" tests/sync.sh
"$BASH" tests/lifecycle.sh
"$BASH" tests/watch.sh
node tests/node-proxy.cjs
