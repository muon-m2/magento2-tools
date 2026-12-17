#!/usr/bin/env bash
# resolve-dep-constraint.sh — resolve a BOUNDED composer version constraint for a dependency, never `*`.
#
# Usage: ./resolve-dep-constraint.sh <vendor/package> [project_root]
#
# Resolution order (first hit wins):
#   1. `composer show <package>` — the installed version. Composer is the context's `composer`
#      ($CONTEXT_FILE, default .claude/.cache/context.json), which runs where vendor/ is: behind the
#      runner on a Docker project. Without a context: the host's composer, else a running Compose
#      service `php`.
#   2. composer.lock in <project_root>, then in the context's Magento root, then in src/.
#   3. composer.json in the same places, Magento root first — its `require` value is reused
#      verbatim when it is already a bounded constraint.
#
# From a resolved X.Y.Z it prints `>=X.Y.0` (a stable, bounded floor; EQP rejects
# only `*` / `dev-` / `@dev`). Mirror the operator style of the store's own
# composer.json where it differs.
#
# Prints the constraint to stdout and exits 0 on success. On failure prints nothing
# and exits 1 — callers must ask the user, never fall back to `*`.
#
# Set NO_COMPOSER=1 to skip the composer probe (used by the test harness).

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

pkg="${1:-}"
root="${2:-.}"

if [[ -z "$pkg" ]]; then
    m2_usage_error "usage: resolve-dep-constraint.sh <vendor/package> [project_root]"
fi

# floor: vX.Y.Z | X.Y.Z(.anything) -> >=X.Y.0  (empty if not a recognisable version)
floor_from_version() {
    local v="${1#v}"
    if [[ "$v" =~ ^([0-9]+)\.([0-9]+)\. ]]; then
        printf '>=%s.%s.0' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    elif [[ "$v" =~ ^([0-9]+)\.([0-9]+)$ ]]; then
        printf '>=%s.%s.0' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    fi
}

# --- 1. composer show (installed version) ---
if [[ "${NO_COMPOSER:-0}" != "1" ]]; then
    COMPOSER_CMD=""
    if [[ -f "${CONTEXT_FILE:-.claude/.cache/context.json}" ]] && command -v python3 >/dev/null 2>&1; then
        m2_context_default COMPOSER_CMD composer
    elif command -v composer >/dev/null 2>&1; then
        COMPOSER_CMD="composer"
    elif command -v docker >/dev/null 2>&1 && grep -q running <<< "$(docker compose ps php 2>/dev/null)"; then
        COMPOSER_CMD="docker compose exec -T -u magento php composer"
    fi
    if [[ -n "$COMPOSER_CMD" ]]; then
        # </dev/null: a container runner reads stdin, and a caller may feed a package list on it.
        ver="$($COMPOSER_CMD show "$pkg" 2>/dev/null </dev/null \
            | grep -E '^versions' | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true)"
        f="$(floor_from_version "${ver:-}")"
        if [[ -n "$f" ]]; then printf '%s\n' "$f"; exit 0; fi
    fi
fi

# --- 2. composer.lock (locked version) ---
parse_lock_version() { # <lockfile> <package>
    local lock="$1" p="$2"
    [[ -f "$lock" ]] || return 1
    if command -v python3 >/dev/null 2>&1; then
        python3 -I - "$lock" "$p" <<'PY' || return 1
import json, sys
lock, pkg = sys.argv[1], sys.argv[2]
try:
    data = json.load(open(lock, encoding="utf-8"))
except Exception:
    sys.exit(1)
for key in ("packages", "packages-dev"):
    for entry in data.get(key, []):
        if entry.get("name") == pkg and entry.get("version"):
            print(entry["version"]); sys.exit(0)
sys.exit(1)
PY
    else
        # best-effort grep fallback: version within ~20 lines after the name
        grep -A20 "\"name\": \"$p\"" "$lock" 2>/dev/null \
            | grep -m1 '"version":' \
            | sed -E 's/.*"version": *"([^"]+)".*/\1/'
    fi
}

# The Magento root of the context, when it is neither the project root nor src/.
magento_root=""
m2_context_default magento_root
case "$magento_root" in ""|.|src|/*) magento_root="" ;; esac

for lock in "$root/composer.lock" ${magento_root:+"$root/$magento_root/composer.lock"} "$root/src/composer.lock"; do
    ver="$(parse_lock_version "$lock" "$pkg" || true)"
    f="$(floor_from_version "${ver:-}")"
    if [[ -n "$f" ]]; then printf '%s\n' "$f"; exit 0; fi
done

# --- 3. existing require constraint in the project's composer.json ---
for cj in ${magento_root:+"$root/$magento_root/composer.json"} "$root/src/composer.json" "$root/composer.json"; do
    [[ -f "$cj" ]] || continue
    if command -v python3 >/dev/null 2>&1; then
        existing="$(python3 -I - "$cj" "$pkg" <<'PY' || true
import json, sys
cj, pkg = sys.argv[1], sys.argv[2]
try:
    data = json.load(open(cj, encoding="utf-8"))
except Exception:
    sys.exit(0)
val = (data.get("require", {}).get(pkg) or data.get("require-dev", {}).get(pkg) or "").strip()
# Reuse only a genuinely bounded constraint. EQP rejects wildcard and dev refs, so a
# verbatim "*", "dev-master", "1.0.x-dev", or "...@dev" must NOT be reused — fall through
# to the caller, which asks the user rather than re-emitting a disallowed constraint.
if val and "*" not in val and "@dev" not in val \
        and not val.startswith("dev-") and not val.endswith("-dev"):
    print(val)
PY
)"
        if [[ -n "${existing:-}" ]]; then printf '%s\n' "$existing"; exit 0; fi
    fi
done

exit 1
