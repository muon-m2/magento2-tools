#!/usr/bin/env bash
# test-routing-generated.sh — the README command table is generated from commands/*.md
# and must be fresh; the editorial skill tables must reference only existing
# skills/agents and cover every skill. All enforced by gen-routing.sh --check.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

bash skills/context/scripts/gen-routing.sh --check || exit 1

# Only the trailing "(<skill>)" attribution is stripped; any other parenthetical is prose.
if ! grep -qF '| Deploy Magento 2 module(s) — pre-flight, ordered deploy, rollback |' README.md; then
    echo 'FAIL: the deploy row lost "(s)" from its description:'
    grep -F '/magento2-tools:deploy` |' README.md
    exit 1
fi
