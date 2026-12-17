#!/usr/bin/env bash
# context/scripts/lib/common.sh: log format, exit codes, --help, version and context lookup.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }

run() { # run <body> [args…] — a throwaway script that sources the lib
    local body="$1"; shift
    printf '#!/usr/bin/env bash\n# probe.sh — first line.\n#\n# Usage: probe.sh\n\nset -uo pipefail\nsource "%s/skills/context/scripts/lib/common.sh"\nm2_handle_help "$@"\n%s\n' \
        "$ROOT" "$body" > "$WORK/probe.sh"
    (cd "$WORK" && bash probe.sh "$@" >"$WORK/out" 2>"$WORK/err")
}

run 'm2_info a; m2_warn b c; m2_fail d; m2_skip e; echo data'; rc=$?
[ "$rc" -eq 0 ] || fail "logging changed the exit code to $rc"
[ "$(cat "$WORK/out")" = data ] || fail "log lines reached stdout: $(cat "$WORK/out")"
[ "$(cat "$WORK/err")" = "INFO: probe: a
WARN: probe: b c
FAIL: probe: d
SKIP: probe: e" ] || fail "unexpected log format: $(cat "$WORK/err")"

M2_RUN_ID=R1 run 'm2_info a'
[ "$(cat "$WORK/err")" = "INFO: [R1] probe: a" ] || fail "run id missing: $(cat "$WORK/err")"

run 'm2_die x; echo unreachable'; [ $? -eq 1 ] || fail "m2_die must exit 1"
[ -s "$WORK/out" ] && fail "m2_die did not stop the script"
run 'm2_usage_error x'; [ $? -eq 2 ] || fail "m2_usage_error must exit 2"

run 'm2_require NOPE "a path"'; [ $? -eq 2 ] || fail "m2_require must exit 2"
grep -qx 'FAIL: probe: NOPE is required (a path)' "$WORK/err" || fail "m2_require said: $(cat "$WORK/err")"
run 'V=x; m2_require V; echo ok'; [ "$(cat "$WORK/out")" = ok ] || fail "m2_require rejected a set variable"

run 'echo ran' --help; rc=$?
[ "$rc" -eq 0 ] || fail "--help exits $rc"
[ "$(cat "$WORK/out")" = "probe.sh — first line.

Usage: probe.sh" ] || fail "--help printed: $(cat "$WORK/out")"

want="$(awk '/^version:/{print $2; exit}' skills/review/SKILL.md)"
run 'm2_skill_version review'
[ "$(cat "$WORK/out")" = "$want" ] || fail "m2_skill_version review gave $(cat "$WORK/out"), not $want"
run 'm2_skill_version nope'; [ $? -eq 1 ] || fail "an unknown skill must fail"
[ -s "$WORK/out" ] && fail "an unknown skill printed a version"
run 'm2_skill_version'; [ $? -eq 1 ] || fail "a script outside a skill has no default skill"

want="$(python3 -c 'import json;print(json.load(open(".claude-plugin/plugin.json"))["version"])')"
run 'm2_plugin_version'
[ "$(cat "$WORK/out")" = "$want" ] || fail "m2_plugin_version gave $(cat "$WORK/out"), not $want"

echo '{"vendor":"Acme","theme":null,"tools":{"phpcs":"x"}}' > "$WORK/ctx.json"
export CONTEXT_FILE="$WORK/ctx.json"
run 'm2_context_get vendor'; [ "$(cat "$WORK/out")" = Acme ] || fail "vendor: $(cat "$WORK/out")"
run 'm2_context_get theme'; rc=$?
[ "$rc" -eq 0 ] && [ ! -s "$WORK/out" ] || fail "a null key must print nothing and succeed"
run 'm2_context_get tools'; [ "$(cat "$WORK/out")" = '{"phpcs": "x"}' ] || fail "tools: $(cat "$WORK/out")"

# m2_context_default: a value from outside wins; no context, no key and no value all leave it empty.
echo '{"vendor":"Acme","theme":null,"runner":"docker compose exec -T php"}' > "$WORK/ctx.json"
run 'm2_context_default RUNNER; echo "[$RUNNER]"'
[ "$(cat "$WORK/out")" = "[docker compose exec -T php]" ] || fail "default from the context: $(cat "$WORK/out")"
RUNNER=mine run 'm2_context_default RUNNER; echo "[$RUNNER]"'
[ "$(cat "$WORK/out")" = "[mine]" ] || fail "the context replaced a given value: $(cat "$WORK/out")"
run 'm2_context_default V vendor; m2_context_default THEME; echo "[$V][$THEME]"'
[ "$(cat "$WORK/out")" = "[Acme][]" ] || fail "named key or null key: $(cat "$WORK/out")"
CONTEXT_FILE="$WORK/none.json" run 'm2_context_default RUNNER; echo "[$RUNNER]"'; rc=$?
[ "$rc" -eq 0 ] && [ "$(cat "$WORK/out")" = "[]" ] && [ ! -s "$WORK/err" ] \
    || fail "no context must leave the variable empty and say nothing (rc=$rc): $(cat "$WORK/out" "$WORK/err")"

echo '{broken' > "$WORK/ctx.json"
run 'm2_context_default RUNNER; echo "[$RUNNER]"'
[ "$(cat "$WORK/out")" = "[]" ] && grep -q 'not readable JSON' "$WORK/err" || fail "a broken context must be reported"
run 'm2_context_get vendor'; [ $? -eq 1 ] || fail "broken JSON must fail"
CONTEXT_FILE="$WORK/none.json" run 'm2_context_get vendor'; [ $? -eq 1 ] || fail "a missing context must fail"
unset CONTEXT_FILE

# skill-version.sh
SV=skills/context/scripts/skill-version.sh
r="$(awk '/^version:/{print $2; exit}' skills/review/SKILL.md)"; c="$(awk '/^version:/{print $2; exit}' skills/context/SKILL.md)"
[ "$(bash $SV review context)" = "- review@$r
- context@$c
- magento2-tools@$(python3 -I -c 'import json; print(json.load(open(".claude-plugin/plugin.json"))["version"])')" ] || fail "skill-version list: $(bash $SV review context)"
[ "$(bash $SV --json review context)" = "[\"review@$r\",\"context@$c\"]" ] || fail "skill-version --json"
[ "$(bash $SV --bare review)" = "$r" ] || fail "skill-version --bare"
out="$(bash $SV review nope 2>/dev/null)"; rc=$?
[ "$rc" -eq 1 ] && [ -z "$out" ] || fail "an unknown skill must exit 1 and print no partial list (rc=$rc, '$out')"
bash $SV >/dev/null 2>&1; [ $? -eq 2 ] || fail "no arguments must be a usage error"

[ "$FAIL" -eq 0 ] && echo "PASS: common.sh and skill-version.sh"
exit "$FAIL"
