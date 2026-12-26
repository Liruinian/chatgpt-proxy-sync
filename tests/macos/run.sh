#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
for script in macos/*.command macos/src/*.sh macos/src/lib/*.sh tests/macos/*.sh; do
    "$BASH" -n "$script"
done
for test in parser connection sync lifecycle watch; do
    "$BASH" "tests/macos/$test.sh"
done
node tests/macos/node-proxy.cjs
