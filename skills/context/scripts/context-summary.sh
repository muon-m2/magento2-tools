#!/usr/bin/env bash
# context-summary.sh — resolve the project context and print its values in about 15 lines.
#
# Usage: context-summary.sh [--no-cache]
#
#   --no-cache  resolve again even when the cache is still valid
#
# Run it from the project root. The first line names the project and the time; a value that could not be
# resolved is null, with the reason when there is one. Tools are listed as found or null. A recognised
# development stack adds its profile and one line about what the container shares with the host.
# The full document is saved to .claude/.cache/context.json by resolve-context.sh, which this script calls.
# Without python3 it prints that whole document.
#
# Inputs (env vars, optional): M2_MAGENTO_ROOT, M2_PHP_CONTAINER, M2_CACHE_TTL, see resolve-context.sh.
# Exits: 0 ok, also with null values; 1 the context could not be resolved; 2 usage error.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

case "$#:${1:-}" in
    0:|1:--no-cache) ;;
    *) m2_usage_error "unknown arguments: $*" ;;
esac

DOC="$(bash "${SCRIPT_DIR}/resolve-context.sh" "$@")" || m2_die "resolve-context.sh failed: the context is not resolved"

if ! command -v python3 >/dev/null 2>&1; then
    m2_warn "python3 not found, printing the whole document"
    printf '%s\n' "$DOC"
    exit 0
fi

python3 -I -c '
import json, os, sys
try:
    c = json.load(sys.stdin)
    tools, why = c["tools"], c["resolution_source"]
except (ValueError, KeyError, TypeError):
    sys.exit("FAIL: context-summary: the resolver printed no context document: the context is not resolved")

def get(key):
    value = c
    for part in key.split("."):
        value = (value or {}).get(part)
    return value

def show(key):
    return key + "=" + json.dumps(get(key), ensure_ascii=False)

print("Context resolved", c["resolvedAt"], "for", os.getcwd(), "- full JSON: .claude/.cache/context.json")
for line in ("vendor vendor_lower magento_root module_dir docs_root execution_mode",
             "edition magento_version distribution_version b2b_version",
             "php_version php_constraint framework_constraint", "runner runner_kind magento_cli composer"):
    print(*map(show, line.split()))
profile = get("stack_profile")
if isinstance(profile, dict):
    names = ["stack_profile." + k for k in profile]
    print(show("stack"), *map(show, names[:5]))
    print(*map(show, names[5:]))
    synced, start = profile.get("synced_paths"), profile.get("start") or "the containers"
    if c.get("runner_kind") is None:
        pass   # the reason of the null runner, printed below, says how to start it
    elif synced is None:
        print("stack: the mounts of the PHP service were not read, is it running? Start it with", start)
    elif synced != ["."]:
        print("stack: only synced_paths are shared with the container. Every other file of magento_root may be only there")
else:
    print(show("stack"))
print(show("theme.frontend"), "(%s)" % (get("theme.frontend_source") or "no source"), show("theme.adminhtml"))
breeze = get("theme.breeze") or {}
print("theme.breeze:", json.dumps({k: v for k, v in breeze.items() if k in ("installed", "active", "parent")}))
print("tools:", *(k + "=" + v for k, v in tools.items() if v))
print("tools null:", ", ".join(k for k, v in tools.items() if not v) or "none")
for key, reason in why.items():
    if key == "theme.vendor":   # not a field: where the themes of vendor/ were read, when not on the host
        print("themes in vendor/:", reason)
    elif reason and get(key) is None:
        print(key, "is null:", reason)
' <<< "$DOC"
