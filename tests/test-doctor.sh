#!/usr/bin/env bash
# doctor.sh: one read-only page about runner, tools, cache, overrides and hooks, with a baseline for CI.
# It runs from a copy of the plugin in a small shop. Docker is a stub.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
command -v php >/dev/null 2>&1 || { echo "skip: php not on PATH"; exit 77; }

FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
export SHOP="$WORK/shop"
mkdir -p "$WORK/plugin" "$WORK/path" "$SHOP/bin" "$SHOP/app/etc" "$SHOP/vendor/bin"
cp -R skills hooks .claude-plugin "$WORK/plugin/"
DOCTOR="$WORK/plugin/skills/context/scripts/doctor.sh"
cat > "$WORK/path/docker" <<'STUB'
#!/usr/bin/env bash
[ -n "${BOX:-}" ] || exit 1
case "$1" in
    ps) echo "$BOX" ;;
    compose) [ -n "${SERVICE:-}" ] || exit 1
        case "$*" in *--services*) echo php ;; *'ps -q php'*) echo "id-$SERVICE" ;; *) shift 4; exec "$0" exec -i x "$@" ;; esac ;;
    inspect) case "$*" in *'{{.Id}}'*) echo "id-${!#}"; exit ;; esac; printf '{"Name":"/%s","Mounts":[{"Source":"%s"}]}\n' "$BOX" "$SHOP" ;;
    exec) shift 3; case "$1" in
        php) [ -n "${DEAD:-}" ] && exit 1; echo 8.3.1 ;;
        sh) case "$3" in 'for t in'*) printf 'php\nsemgrep\n' ;; *) exit 1 ;; esac
            case "$3" in *'"$@"'*) ;; esac ;;
        *) exit 1 ;;
    esac ;;
    *) exit 1 ;;
esac
STUB
# The browser probe would start npx.
printf '#!/usr/bin/env bash\nexit 1\n' > "$WORK/path/npx"
printf '#!/usr/bin/env bash\necho x\n' > "$SHOP/vendor/bin/phpcs"
cp "$SHOP/vendor/bin/phpcs" "$SHOP/bin/magento"
chmod +x "$WORK/path/"* "$SHOP/vendor/bin/phpcs" "$SHOP/bin/magento"
echo '{"require":{"magento/product-community-edition":"2.4.7"}}' > "$SHOP/composer.json"
echo '{"packages":[],"packages-dev":[{"name":"phpstan/phpstan"}]}' > "$SHOP/composer.lock"

run() { OUT="$(cd "$SHOP" && PATH="$WORK/path:$PATH" bash "$DOCTOR" "$@" 2>"$WORK/err")"; RC=$?; }
has() { case "$OUT" in *"$1"*) ;; *) fail "$2: the page lacks '$1':
$OUT" ;; esac; }
hasnt() { case "$OUT" in *"$1"*) fail "$2: the page has '$1'" ;; esac; }
rc() { [ "$RC" = "$1" ] || fail "$2: exit $RC, expected $1: $(cat "$WORK/err")"; }
state() { (cd "$WORK" && find shop plugin \( -type f -o -type d \) -exec ls -ld {} + | sort; find shop -type f -exec cksum {} + | sort); }

# --- the page, and nothing else: no file is written
BEFORE="$(state)"
run; rc 0 "plain run, with problems"
[ "$BEFORE" = "$(state)" ] || fail "doctor changed files: $(diff <(printf '%s\n' "$BEFORE") <(state) | head -5)"
has "magento2-tools $(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' .claude-plugin/plugin.json | head -1)" "version"
has "Magento 2.4.7 (open-source)" "project"
has "runner: php on the host (bare), because: bare php on PATH" "runner"
has "in vendor/bin of the project: phpcs" "found tool"
has "PROBLEM phpstan is missing: it is in composer.lock but not installed" "installed without dev packages"
has "PROBLEM phpunit is missing: the project does not require it" "not required"
has "require --dev phpunit/phpunit" "what to do"
has "there is none yet" "no cache"
has "guard-docs-path.sh works" "hooks"
has "context-budget.sh works" "hooks"
has "not that Claude Code has loaded them" "hooks"
[ "$(printf '%s\n' "$OUT" | wc -l)" -lt 70 ] || fail "more than one page: $(printf '%s\n' "$OUT" | wc -l) lines"

# --- containers
BOX=shop-php run; has "runner: docker exec -i shop-php (docker-exec), because: docker ps probe (shop-php)" "container"
if ! command -v semgrep >/dev/null 2>&1; then has "semgrep is missing: it is in the container, but" "only in the container"; fi
BOX=shop-php DEAD=1 run; has "PROBLEM this runner does not start PHP" "dead runner"
touch "$SHOP/compose.yaml"; run; has "PROBLEM compose.yaml is here, but no PHP service" "containers are down"; rm "$SHOP/compose.yaml"

# --- the cache: age, what changed, and a cache that is wrong without a changed input
(cd "$SHOP" && PATH="$WORK/path:$PATH" bash "$WORK/plugin/skills/context/scripts/resolve-context.sh" >/dev/null 2>&1)
run; has "0 min old, no input changed since" "fresh cache"
BOX=shop-php run; has 'PROBLEM skills still use old values: runner was "", is "docker exec -i shop-php"' "runner changed"
echo "# Shop" > "$SHOP/CLAUDE.md"; echo '{"execution_mode":"inline"}' > "$SHOP/.claude/m2.json"
run; has "Changed since: CLAUDE.md, .claude/m2.json." "changed inputs"; has ".claude/m2.json is valid" "settings"
rm "$SHOP/CLAUDE.md" "$SHOP/.claude/m2.json"; touch -t 202001010000 "$SHOP/.claude/.cache/context.json"
run; has "over its lifetime of 24 h" "old cache"
echo '{' > "$SHOP/.claude/.cache/context.json"; run; has "PROBLEM .claude/.cache/context.json is not readable" "broken cache"
rm "$SHOP/.claude/.cache/context.json"

# --- settings and overrides
echo '{"php_container":"gone-php","exection_mode":"agents","magento_root":"."}' > "$SHOP/.claude/m2.json"
run; has 'does not know the key "exection_mode"' "misspelled key"; has 'php_container "gone-php" is not running' "container"
echo '{"php_container":"shop-php"}' > "$SHOP/.claude/m2.json"
BOX=shop-php SERVICE=shop-php run; has "(docker-compose), because: docker compose ps probe (service: php, .claude/m2.json: shop-php)" "the named service"
hasnt 'php_container "shop-php"' "the named service is in use"
BOX=other SERVICE=other run; has 'PROBLEM .claude/m2.json: php_container "shop-php" is not running, so the runner is now: docker compose' "a stopped container beside Compose"
echo '{broken' > "$SHOP/.claude/m2.json"; run; has "PROBLEM .claude/m2.json is ignored, because it is not valid" "broken m2.json"
rm "$SHOP/.claude/m2.json"
M2="$SHOP/.claude/m2"; mkdir -p "$M2/templates/admin-form" "$M2/templates/nothing" "$M2/themes"
touch "$M2/templates/admin-form/acl.xml" "$M2/templates/admin-form/acll.xml" "$M2/templates/nothing/a.xml" "$M2/extra"
echo rules > "$M2/rules.md"; echo '{"jss":"x"}' > "$M2/themes/hyva.json"
FP="$(printf 'a%.0s' $(seq 64))"
printf 'waivers:\n  - fingerprint: "%s"\n    verdict: accepted-risk\n    reason: known\n    author: a.person\n    expires: 2020-01-01\n  - fingerprint: "b"\n    verdict: maybe\n' "$FP" > "$M2/waivers.yml"
printf 'bad\033[31m\nPROBLEM forged' > "$M2/$(printf 'x\nPROBLEM forged')"
run
has "templates/: 1 replaced" "template"; has "acll.xml is never used: admin-form has no template" "template name"
has '"nothing" is no skill' "template folder"; has "rules.md is there" "rules"; has 'unknown key "jss"' "theme"
has ".claude/m2/extra: the plugin does not read this" "unknown entry"
grep -q '^PROBLEM forged' <<< "$OUT" && fail "a file name forges a line of the page"
if (declare -gA x) 2>/dev/null; then
    has "1 of 2 entries have a wrong fingerprint or verdict" "waivers"; has "1 expired" "waivers"
fi
rm -r "$M2"

# --- a hook that no longer works is found by running it
cp "$WORK/plugin/hooks/guard-docs-path.sh" "$WORK/guard"
printf '#!/usr/bin/env bash\nexit 0\n' > "$WORK/plugin/hooks/guard-docs-path.sh"
run; has "PROBLEM guard-docs-path.sh does not work: with sample input it gave exit code 0 instead of 2" "dead hook"
rm "$WORK/plugin/hooks/guard-docs-path.sh"; run; has "PROBLEM guard-docs-path.sh is missing" "lost hook"
cp "$WORK/guard" "$WORK/plugin/hooks/guard-docs-path.sh"
MAGENTO2_TOOLS_CTX_WARN=0 run; has "context-budget.sh works" "switched off"; has "is switched off here" "switched off"

# --- JSON, baseline and check
run --json; printf '%s' "$OUT" | python3 -I -c '
import json, sys
d = json.load(sys.stdin)
assert d["complete"] and "tool.phpunit" in d["newProblems"] and len(d["sections"]) == 5, d' || fail "--json"
run --check; rc 1 "no baseline: every problem is new"; grep -q '^FAIL: doctor: new problems: .*tool.phpunit' "$WORK/err" || fail "--check names no problem"
run --baseline; rc 0 "--baseline"
[ "$(cd "$SHOP" && find .claude -type f | grep -v '\.cache')" = .claude/m2/doctor-baseline.json ] || fail "--baseline writes other files"
run --check; rc 0 "known problems"; has "known   phpunit is missing" "known problems stay on the page"
echo '{broken' > "$SHOP/.claude/m2.json"; run --check; rc 1 "a new problem"
grep -q 'new problems: m2.json.broken$' "$WORK/err" || fail "the new problem is not the only one named: $(cat "$WORK/err")"
rm "$SHOP/.claude/m2.json"
cp "$SHOP/vendor/bin/phpcs" "$SHOP/vendor/bin/phpunit"; run --check; rc 0 "a solved problem"; has "not seen now: tool.phpunit" "a solved problem"
echo '[]' > "$SHOP/.claude/m2/doctor-baseline.json"; run --check; rc 2 "broken baseline"
run --check --baseline; rc 2 "both modes"; run --fix; rc 2 "unknown option"
rm "$SHOP/.claude/m2/doctor-baseline.json"
# A project that could not be examined passes no check and gets no baseline.
printf '#!/usr/bin/env bash\nexit 1\n' > "$WORK/plugin/skills/context/scripts/resolve-context.sh"
run --check; rc 2 "no context"; run --baseline; rc 2 "no context"
[ ! -e "$SHOP/.claude/m2/doctor-baseline.json" ] || fail "a baseline was written without a result"

# --- without python3 the page says so itself
. tests/lib/no-python-path.sh
make_no_python_path "$WORK/nopy"
for c in --show --json --check --baseline; do
    [ "$c" = --show ] && set -- || set -- "$c"
    OUT="$(cd "$SHOP" && PATH="$WORK/nopy" bash "$DOCTOR" "$@" 2>/dev/null)"; RC=$?
    has "python3 is not on the PATH" "no python3 $c"
    case "$c" in --check|--baseline) rc 2 "no python3 $c" ;; *) rc 0 "no python3 $c" ;; esac
done

# --- the command runs this script and promises no more than it does
grep -qF '${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/doctor.sh' commands/doctor.md || fail "commands/doctor.md does not run doctor.sh"
for word in '--json' '--baseline' '--check' '.claude/m2/doctor-baseline.json' 'exit 1'; do
    grep -qiF -- "$word" skills/context/references/doctor.md || fail "doctor.md does not explain $word"
done

[ "$FAIL" -eq 0 ] && echo "PASS: doctor examines the setup, changes nothing and keeps a baseline"
exit "$FAIL"
