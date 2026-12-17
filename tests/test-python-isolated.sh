#!/usr/bin/env bash
# Python started from a plugin script must not import from the project it runs in. Without -I the
# current directory is on sys.path, so a json.py planted in a reviewed repository would execute.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }
ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0

# Every invocation, wherever it is on the line. Mentions in comments and messages do not match.
bad="$(grep -rnE '\bpython3 +(-|<|"\$|\$|[a-z_./]+\.py)' skills hooks scripts commands agents \
        --include='*.sh' --include='*.json' --include='*.md' \
    | grep -vE '^[^:]+\.sh:[0-9]+:[[:space:]]*#' | grep -vE '\bpython3 +-I\b')"
[ -z "$bad" ] || { echo "FAIL: python3 without -I:"; printf '%s\n' "$bad" | cut -c1-150; FAIL=1; }

# And the behaviour, on the hooks (they run unasked) and one script.
mkdir -p "$WORK/p/app/etc" "$WORK/p/app/code"; touch "$WORK/p/app/etc/di.xml" "$WORK/p/composer.json"
for m in json os re sys hashlib; do
    printf 'open("%s/ran-%s", "w").close()\n' "$WORK" "$m" > "$WORK/p/$m.py"
done
printf '{"type":"user"}\n' > "$WORK/t.jsonl"; echo '[]' > "$WORK/f.json"
cd "$WORK/p" || exit 1
for h in guard-docs-path context-budget run-tracker; do
    printf '{"tool_name":"Write","tool_input":{"file_path":"%s/p/app/code/.docs/a.md"},"prompt":"/magento2-tools:fix x","transcript_path":"%s/t.jsonl","cwd":"%s/p"}' \
        "$WORK" "$WORK" "$WORK" | CLAUDE_PLUGIN_ROOT="$ROOT" CLAUDE_PROJECT_DIR="$WORK/p" \
        bash "$ROOT/hooks/$h.sh" >/dev/null 2>&1
    ls "$WORK"/ran-* >/dev/null 2>&1 && { echo "FAIL: $h.sh executed a module from the project"; FAIL=1; }
    rm -f "$WORK"/ran-*
done
FINDINGS_FILE="$WORK/f.json" TARGET_MODULE=Acme_X TARGET_PATH=. SKILL_VERSION=1.0.0 OUTPUT_DIR="$WORK/out" \
    bash "$ROOT/skills/context/scripts/emit-json.sh" >/dev/null 2>&1 || { echo "FAIL: emit-json.sh"; FAIL=1; }
ls "$WORK"/ran-* >/dev/null 2>&1 && { echo "FAIL: emit-json.sh executed a module from the project"; FAIL=1; }

[ "$FAIL" -eq 0 ] && echo "PASS: python3 always runs isolated"
exit "$FAIL"
