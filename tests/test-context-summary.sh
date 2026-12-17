#!/usr/bin/env bash
# The context skill prints a short summary, not the whole document, and says when skills reuse it.
# The command in SKILL.md is run here as written, against the resolver and against a fixed document.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$PWD"
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }
FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }
SKILL=skills/context/SKILL.md
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

# The first bash block of the Workflow section.
awk '/^## Workflow/{w=1;next} w&&/^## /{exit} w&&/^```bash/{b=1;next} b&&/^```/{exit} b' "$SKILL" > "$WORK/cmd.sh"
grep -q 'resolve-context\.sh' "$WORK/cmd.sh" || { echo "FAIL: $SKILL Workflow has no command that resolves and summarises"; exit 1; }

# A fixed document, through the same filter: a bare runner is "" and a missing CLI is null.
mkdir -p "$WORK/stub/scripts" "$WORK/shop"
cat > "$WORK/doc.json" <<'JSON'
{"schemaVersion":"1.0","resolvedAt":"2026-01-02T03:04:05Z","cacheKey":"lock:abc","vendor":"Acme","vendor_lower":"acme",
 "project_root":".","magento_root":"src","module_dir":"src/app/code","docs_root":".docs","execution_mode":null,
 "edition":"commerce","magento_version":"2.4.7-p1","distribution_version":"2.4.7-p1","b2b_version":null,
 "php_version":"8.2.15","php_constraint":"~8.2.0","framework_constraint":"103.0.7","runner":"","runner_kind":"bare",
 "magento_cli":null,"composer":"composer",
 "theme":{"frontend":"hyva","frontend_source":"src/composer.json (active-theme unverified)","adminhtml":null,"adminhtml_source":null,
  "breeze":{"installed":true,"active":false,"parent":null,"packages":["swissup/breeze-x"],"source":"composer"}},
 "tools":{"phpcs":"vendor/bin/phpcs","curl":"curl","phpstan":null,"headless_browser":null},
 "resolution_source":{"vendor":"CLAUDE.md","execution_mode":"unsupported value 'fast' in .claude/m2.json","magento_cli":null}}
JSON
printf '#!/usr/bin/env bash\ncat "%s"\n' "$WORK/doc.json" > "$WORK/stub/scripts/resolve-context.sh"
OUT="$(cd "$WORK/shop" && CLAUDE_SKILL_DIR="$WORK/stub" bash "$WORK/cmd.sh")" || fail "the summary command failed"
has() { printf '%s\n' "$OUT" | grep -qF -- "$1" || fail "summary lacks: $1"; }
has "$WORK/shop"
has '.claude/.cache/context.json'
for field in 'vendor="Acme"' 'magento_root="src"' 'module_dir="src/app/code"' 'docs_root=".docs"' 'execution_mode=null' \
    'edition="commerce"' 'magento_version="2.4.7-p1"' 'distribution_version="2.4.7-p1"' 'b2b_version=null' \
    'php_version="8.2.15"' 'php_constraint="~8.2.0"' 'framework_constraint="103.0.7"' 'runner=""' 'runner_kind="bare"' \
    'magento_cli=null' 'composer="composer"' 'theme.frontend="hyva"' 'active-theme unverified' 'theme.adminhtml=null' \
    '"installed": true' '"active": false' 'phpcs=vendor/bin/phpcs' 'curl=curl'; do has "$field"; done
# Honest gaps: what is missing is named, with the reason when there is one.
printf '%s\n' "$OUT" | grep -E '^tools null:' | grep -F phpstan | grep -qF headless_browser || fail "missing tools are not listed"
has "unsupported value 'fast'"

# Every {ctx.*} field that a skill names is in the summary, or is a tool.
while IFS= read -r ref; do
    key="${ref#ctx.}"
    case "$key" in tools*|resolution_source*|theme|theme.breeze*) continue ;; esac
    printf '%s\n' "$OUT" | grep -qE "(^| )${key//./\\.}=" || fail "skills use {$ref}, the summary does not show it"
done < <(grep -rohE '\{ctx\.[a-z0-9_.]+\}' skills commands agents | tr -d '{}' | sort -u)

# A resolver that fails or prints no JSON must not look like a resolved context.
printf '#!/usr/bin/env bash\nexit 1\n' > "$WORK/stub/scripts/resolve-context.sh"
(cd "$WORK/shop" && CLAUDE_SKILL_DIR="$WORK/stub" bash "$WORK/cmd.sh") >"$WORK/bad.out" 2>/dev/null && fail "a failed resolver gives exit 0"
grep -q 'Context resolved' "$WORK/bad.out" && fail "a failed resolver still prints a summary"

# The real resolver: short, and its own stdout stays one JSON document.
if command -v php >/dev/null 2>&1; then
    REAL="$(cd "$WORK/shop" && CLAUDE_SKILL_DIR="$ROOT/skills/context" bash "$WORK/cmd.sh" 2>/dev/null)"
    [ -f "$WORK/shop/.claude/.cache/context.json" ] || fail "the document was not saved"
    (cd "$WORK/shop" && bash "$ROOT/skills/context/scripts/resolve-context.sh" 2>/dev/null) | python3 -I -c 'import json,sys; json.load(sys.stdin)' \
        || fail "the resolver no longer prints JSON"
    full="$(wc -c < "$WORK/shop/.claude/.cache/context.json")"
    [ "${#REAL}" -gt 300 ] && [ "${#REAL}" -lt $((full * 2 / 3)) ] || fail "summary is ${#REAL} characters, document $full"
fi

# The reuse rule, under the name that the other skills point to, with everything that ends it.
RULE="$(awk '/^## Reusing the context/{f=1;next} /^## /{f=0} f' "$SKILL")"
for word in 'composer.lock' 'composer.json' 'CLAUDE.md' '.claude/m2.json' 'another project' 'M2_MAGENTO_ROOT' 'compaction' 'subagent' '24'; do
    grep -qF -- "$word" <<<"$RULE" || fail "\"Reusing the context\" does not mention: $word"
done

[ "$FAIL" -eq 0 ] && echo "PASS: context summary and reuse rule"
exit "$FAIL"
