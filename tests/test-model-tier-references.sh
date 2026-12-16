#!/usr/bin/env bash
# test-model-tier-references.sh — shipped guidance names model TIERS (opus/sonnet/haiku), never
# dated model ids, and sends analysis to the plugin's own agents
# (context/references/execution-modes.md, "Subagent dispatch").
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

FAIL=0
if hits="$(grep -rnE 'claude-(opus|sonnet|haiku|fable)-[0-9]' skills agents commands hooks)"; then
    echo "FAIL: hard-coded model id (use the tier alias):"; printf '%s\n' "$hits" | sed 's/^/  /'; FAIL=1
fi
if hits="$(grep -nE '`Explore` subagent|subagent_type: .Explore' -r skills/review)"; then
    echo "FAIL: review dispatches the built-in Explore agent (use explorer):"
    printf '%s\n' "$hits" | sed 's/^/  /'; FAIL=1
fi
# Module generation fills templates: helper-agent work, which execution-modes.md puts on sonnet.
if hits="$(grep -nE '^\|.*\| *Opus *\|' skills/module-create/references/parallel-create.md)"; then
    echo "FAIL: parallel-create puts template filling on Opus:"; printf '%s\n' "$hits" | sed 's/^/  /'; FAIL=1
fi
[ "$FAIL" -eq 0 ] && echo "model tiers and agent dispatch OK"
exit "$FAIL"
