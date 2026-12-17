#!/usr/bin/env bash
# The context skill prints a short summary, not the whole document, and says when skills reuse it.
# The command in SKILL.md is run here as written, with the resolver and with a stand-in that prints a fixed document.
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
grep -q 'scripts/context-summary\.sh' "$WORK/cmd.sh" || { echo "FAIL: $SKILL Workflow does not run context-summary.sh"; exit 1; }
[ "$(wc -l < "$WORK/cmd.sh")" -le 2 ] || fail "the command in $SKILL should be the script call, nothing else"

# A fixed document, through the same filter: a bare runner is "" and a missing CLI is null.
mkdir -p "$WORK/stub/scripts" "$WORK/shop"
cat > "$WORK/doc.json" <<'JSON'
{"schemaVersion":"1.0","resolvedAt":"2026-01-02T03:04:05Z","cacheKey":"lock:abc","vendor":"Acme","vendor_lower":"acme",
 "project_root":".","magento_root":"src","module_dir":"src/app/code","docs_root":".docs","execution_mode":null,
 "edition":"commerce","magento_version":"2.4.7-p1","distribution_version":"2.4.7-p1","b2b_version":null,
 "php_version":"8.2.15","php_constraint":"~8.2.0","framework_constraint":"103.0.7","runner":"","runner_kind":"bare",
 "magento_cli":null,"composer":"composer","stack":"docker-magento",
 "stack_profile":{"php_service":"phpfpm","xdebug_service":"phpfpm-xdebug","db_service":"db","host_root":"src",
  "container_root":"/var/www/html","synced_paths":["app/code","var"],"sync_to":"bin/copytocontainer",
  "sync_from":"bin/copyfromcontainer","start":"bin/start","xdebug_runner":"bin/docker-compose exec -T phpfpm-xdebug"},
 "theme":{"frontend":"hyva","frontend_source":"src/composer.json (active-theme unverified)","adminhtml":null,"adminhtml_source":null,
  "breeze":{"installed":true,"active":false,"parent":null,"packages":["swissup/breeze-x"],"source":"composer"}},
 "tools":{"phpcs":"vendor/bin/phpcs","curl":"curl","phpstan":null,"headless_browser":null},
 "resolution_source":{"vendor":"CLAUDE.md","execution_mode":"unsupported value 'fast' in .claude/m2.json","magento_cli":null,
  "theme.vendor":"runner: vendor/*/*/registration.php (the container does not share vendor/ with the host)"}}
JSON
cp -R skills/context/scripts/lib skills/context/scripts/context-summary.sh "$WORK/stub/scripts/"
printf '#!/usr/bin/env bash\necho "$@" > "%s/args"\ncat "%s"\n' "$WORK" "$WORK/doc.json" > "$WORK/stub/scripts/resolve-context.sh"
OUT="$(cd "$WORK/shop" && CLAUDE_SKILL_DIR="$WORK/stub" bash "$WORK/cmd.sh")" || fail "the summary command failed"
has() { grep -qF -- "$1" <<< "$OUT" || fail "summary lacks: $1"; }
has "$WORK/shop"
has '.claude/.cache/context.json'
for field in 'vendor="Acme"' 'magento_root="src"' 'module_dir="src/app/code"' 'docs_root=".docs"' 'execution_mode=null' \
    'edition="commerce"' 'magento_version="2.4.7-p1"' 'distribution_version="2.4.7-p1"' 'b2b_version=null' \
    'php_version="8.2.15"' 'php_constraint="~8.2.0"' 'framework_constraint="103.0.7"' 'runner=""' 'runner_kind="bare"' \
    'magento_cli=null' 'composer="composer"' 'theme.frontend="hyva"' 'active-theme unverified' 'theme.adminhtml=null' \
    '"installed": true' '"active": false' 'phpcs=vendor/bin/phpcs' 'curl=curl' 'stack="docker-magento"' \
    'stack_profile.php_service="phpfpm"' 'stack_profile.synced_paths=["app/code", "var"]' \
    'stack_profile.xdebug_runner="bin/docker-compose exec -T phpfpm-xdebug"' 'only synced_paths are shared'; do has "$field"; done
# Honest gaps: what is missing is named, with the reason when there is one.
grep -qF headless_browser <<< "$(grep -E '^tools null:' <<< "$OUT" | grep -F phpstan)" || fail "missing tools are not listed"
has "unsupported value 'fast'"
has 'themes in vendor/: runner: vendor/*/*/registration.php'
grep -qF 'theme.vendor is null' <<< "$OUT" && fail "the source of the vendor themes is shown as a missing value"

# --no-cache reaches the resolver; a word it does not know is refused, not ignored.
SUMMARY="$WORK/stub/scripts/context-summary.sh"
(cd "$WORK/shop" && bash "$SUMMARY" --no-cache >/dev/null) && grep -qx -- '--no-cache' "$WORK/args" || fail "--no-cache does not reach the resolver"
(cd "$WORK/shop" && bash "$SUMMARY" --nocache >/dev/null 2>&1); [ $? = 2 ] || fail "an unknown option is not refused"
# Without python3 the whole document is printed, with a warning.
mkdir "$WORK/nopy"; for c in bash basename dirname cat awk grep sed; do ln -s "$(command -v "$c")" "$WORK/nopy/$c"; done
(cd "$WORK/shop" && PATH="$WORK/nopy" bash "$SUMMARY" 2>"$WORK/err") | cmp -s - "$WORK/doc.json" || fail "no document without python3"
grep -q 'WARN: context-summary: .*python3' "$WORK/err" || fail "no warning without python3"

# Every {ctx.*} field that a skill names is in the summary, or is a tool.
while IFS= read -r ref; do
    key="${ref#ctx.}"
    case "$key" in tools*|resolution_source*|theme|theme.breeze*) continue ;; esac
    grep -qE "(^| )${key//./\\.}=" <<< "$OUT" || fail "skills use {$ref}, the summary does not show it"
done < <(grep -rohE '\{ctx\.[a-z0-9_.]+\}' skills commands agents | tr -d '{}' | sort -u)

# A resolver that fails or prints no JSON must not look like a resolved context.
printf '#!/usr/bin/env bash\nexit 1\n' > "$WORK/stub/scripts/resolve-context.sh"
(cd "$WORK/shop" && CLAUDE_SKILL_DIR="$WORK/stub" bash "$WORK/cmd.sh") >"$WORK/bad.out" 2>/dev/null && fail "a failed resolver gives exit 0"
grep -q 'Context resolved' "$WORK/bad.out" && fail "a failed resolver still prints a summary"
printf '#!/usr/bin/env bash\necho "[]"\n' > "$WORK/stub/scripts/resolve-context.sh"
(cd "$WORK/shop" && bash "$SUMMARY" >/dev/null 2>"$WORK/err"); [ $? = 1 ] || fail "a document that is no object is accepted"
grep -q '^FAIL: context-summary: ' "$WORK/err" || fail "no message for a resolver without a document"
grep -q Traceback "$WORK/err" && fail "a traceback instead of a message"

# The real resolver: short, and its own stdout stays one JSON document.
if command -v php >/dev/null 2>&1; then
    REAL="$(cd "$WORK/shop" && CLAUDE_SKILL_DIR="$ROOT/skills/context" bash "$WORK/cmd.sh" 2>/dev/null)"
    [ -f "$WORK/shop/.claude/.cache/context.json" ] || fail "the document was not saved"
    (cd "$WORK/shop" && bash "$ROOT/skills/context/scripts/resolve-context.sh" 2>/dev/null) | python3 -I -c 'import json,sys; json.load(sys.stdin)' \
        || fail "the resolver no longer prints JSON"
    full="$(wc -c < "$WORK/shop/.claude/.cache/context.json")"
    grep -qE '(^| )stack=null$' <<< "$REAL" || fail "a project without a stack does not say stack=null"
    [ "${#REAL}" -gt 300 ] && [ "${#REAL}" -lt $((full * 2 / 3)) ] || fail "summary is ${#REAL} characters, document $full"
fi

# The reuse rule, under the name that the other skills point to, with everything that ends it.
RULE="$(awk '/^## Reusing the context/{f=1;next} /^## /{f=0} f' "$SKILL")"
for word in 'composer.lock' 'composer.json' 'CLAUDE.md' '.claude/m2.json' 'another project' 'M2_MAGENTO_ROOT' 'compaction' 'subagent' '24'; do
    grep -qF -- "$word" <<<"$RULE" || fail "\"Reusing the context\" does not mention: $word"
done

[ "$FAIL" -eq 0 ] && echo "PASS: context summary and reuse rule"
exit "$FAIL"
