#!/usr/bin/env bash
# No script writes to a fixed name in /tmp.
#
# Two runs at once overwrote each other's file, and on a shared host another user can own the name or
# point it elsewhere with a symlink. Scripts use mktemp.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

hits="$(find skills hooks scripts -type f \( -name '*.sh' -o -name '*.py' -o -name '*.mjs' \) \
    -exec grep -nE '(^|[^A-Za-z0-9_./}-])/tmp/[A-Za-z0-9_]' /dev/null {} + \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*(#|//)')"
if [ -n "$hits" ]; then
    echo "FAIL: fixed path in /tmp, use mktemp and a cleanup trap:"
    printf '%s\n' "$hits" | sed 's/^/    /'
    exit 1
fi
echo "PASS: no fixed paths in /tmp"
