#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
for script in *.sh *.command lib/*.sh tests/*.sh; do
    bash -n "$script"
done
bash tests/parser.sh
bash tests/sync.sh
bash tests/lifecycle.sh
bash tests/watch.sh
node tests/node-proxy.cjs
