#!/usr/bin/env bash
# test-skill-body-positional-args.sh — Claude Code substitutes $0, $1, $2 ... in a skill or command
# body with the invocation's arguments, inside code spans too. An `awk '{print $2}'` there works
# with few arguments and turns into broken shell with more. Use sed/cut, or move it into a script.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

if hits="$(grep -nE '\$[0-9]' skills/*/SKILL.md commands/*.md)"; then
    echo "FAIL: positional \$N in a skill or command body is replaced by the caller's arguments:"
    printf '%s\n' "$hits" | sed 's/^/  /'
    exit 1
fi
echo "no positional \$N in skill or command bodies"
