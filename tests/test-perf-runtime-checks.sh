#!/usr/bin/env bash
# perf-audit/scripts/runtime-checks.sh reads the Magento CLI from the caller's CONTEXT_FILE.
#
# It overwrote CONTEXT_FILE with the default path, so a caller with the context elsewhere got no
# indexer, cache or queue probe at all.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

SCRIPT="$PWD/skills/perf-audit/scripts/runtime-checks.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0

mkdir -p "$WORK/cwd/.claude/.cache" "$WORK/it's here"
printf '#!/usr/bin/env bash\necho "probe $1 from $0"\n' > "$WORK/cli-a"
cp "$WORK/cli-a" "$WORK/cli-b"
chmod +x "$WORK/cli-a" "$WORK/cli-b"
printf '{"magento_cli": "%s"}\n' "$WORK/cli-a" > "$WORK/cwd/.claude/.cache/context.json"
# The quote in the path: the old code pasted the path into Python source.
printf '{"magento_cli": "%s"}\n' "$WORK/cli-b" > "$WORK/it's here/context.json"

# check <expected cli> [VAR=value…]
check() {
    local want="$1"; shift
    (cd "$WORK/cwd" && env -u MAGENTO_CLI -u CONTEXT_FILE REDIS_CLI=no-such-redis "$@" bash "$SCRIPT") \
        > "$WORK/out" 2> "$WORK/err"
    grep -q "probe indexer:status from $want" "$WORK/out" || {
        echo "FAIL: $*: the indexer probe did not use $want"; sed 's/^/    /' "$WORK/err"; FAIL=1; }
}
check "$WORK/cli-a"
check "$WORK/cli-b" CONTEXT_FILE="$WORK/it's here/context.json"
check "$WORK/cli-b" MAGENTO_CLI="$WORK/cli-b"

[ "$FAIL" = "0" ] || exit 1
echo "PASS: runtime-checks.sh honours CONTEXT_FILE"
