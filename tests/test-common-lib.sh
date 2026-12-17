#!/usr/bin/env bash
# context/scripts/lib/common.sh: log format, exit codes, --help, version and context lookup, runner paths and
# stack sync.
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

# --- runner paths and stack sync
# m2_runner_path gives the path that a command behind the runner sees, m2_stack_shared says whether the container
# shares a path with the host, and m2_stack_push and m2_stack_pull copy only what is not shared, with the tool of
# the stack, without reading the caller's stdin.
LIB="$ROOT/skills/context/scripts/lib/common.sh"
WORK="$(cd "$WORK" && pwd -P)"
mkdir -p "$WORK/shop/src" "$WORK/shop/bin" "$WORK/shop/.claude/.cache"
cd "$WORK/shop" || exit 1
CONTEXT=".claude/.cache/context.json"
export LOG="$WORK/log"

# lib <env assignments…> -- <function> <argument…>: one call in a new shell. Prints "<stdout>|<exit code>".
lib() {
    local env=()
    while [ "$1" != -- ]; do env+=("$1"); shift; done
    shift
    env -u RUNNER_KIND -u MAGENTO_ROOT -u CONTEXT_FILE ${env[@]+"${env[@]}"} \
        bash -c 'source "$0"; out="$("$@" 2>>"$LOG.err")"; printf "%s|%s" "$out" "$?"' "$LIB" "$@"
}
is() { # is <label> <expected> <lib arguments…>
    local label="$1" want="$2" got; shift 2
    got="$(lib "$@")"
    [ "$got" = "$want" ] || fail "${label}: got '${got}', expected '${want}'"
}
context() { printf '%s\n' "$1" > "$CONTEXT"; }

# --- m2_runner_path: the root prefix goes for a container runner
C="RUNNER_KIND=docker-compose MAGENTO_ROOT=src"
# shellcheck disable=SC2086  # two assignments
{
is "module below the root"      'app/code/A/B|0'   $C -- m2_runner_path src/app/code/A/B
is "the root itself"            '.|0'              $C -- m2_runner_path src
is "the root with a slash"      '.|0'              $C -- m2_runner_path src/
is "./ before the path"         'app/etc|0'        $C -- m2_runner_path ./src/app/etc
is "absolute path below \$PWD"  'app/x.php|0'      $C -- m2_runner_path "$PWD/src/app/x.php"
is "absolute root"              '.|0'              $C -- m2_runner_path "$PWD/src"
is "outside the root"           '.docs/x|0'        $C -- m2_runner_path .docs/x
is "absolute, outside"          '/etc/hosts|0'     $C -- m2_runner_path /etc/hosts
is "a name that starts alike"   'srcx/a|0'         $C -- m2_runner_path srcx/a
}
is "root with ./ and a slash"   'app|0'            RUNNER_KIND=docker-exec MAGENTO_ROOT=./src/ -- m2_runner_path src/app
is "custom runner"              'app|0'            RUNNER_KIND=custom MAGENTO_ROOT=src -- m2_runner_path src/app
is "root ."                     'app/code/A|0'     RUNNER_KIND=docker-compose MAGENTO_ROOT=. -- m2_runner_path app/code/A
is "root ., ./ before the path" 'app|0'            RUNNER_KIND=docker-compose MAGENTO_ROOT=. -- m2_runner_path ./app
is "root ., absolute"           'app|0'            RUNNER_KIND=docker-compose MAGENTO_ROOT=. -- m2_runner_path "$PWD/app"
is "root ., outside"            '/etc/hosts|0'     RUNNER_KIND=docker-compose MAGENTO_ROOT=. -- m2_runner_path /etc/hosts
is "bare PHP"                   'src/app|0'        RUNNER_KIND=bare MAGENTO_ROOT=src -- m2_runner_path src/app
is "no runner"                  'src/app|0'        RUNNER_KIND=null MAGENTO_ROOT=src -- m2_runner_path src/app
rm -f "$CONTEXT"
is "no context at all"          'src/app|0'        -- m2_runner_path src/app
context '{"runner_kind": "docker-compose", "magento_root": "src"}'
is "from the context"           'app|0'            -- m2_runner_path src/app
is "the environment wins"       'src/app|0'        RUNNER_KIND=bare -- m2_runner_path src/app
is "the root of the environment" 'www/app|0'       MAGENTO_ROOT=other -- m2_runner_path www/app
context '{"runner_kind": null, "magento_root": "src"}'
is "context without a runner"   'src/app|0'        -- m2_runner_path src/app
context '{"runner_kind": "docker-compose", "magento_root": "src"}'
cp "$CONTEXT" "$WORK/other.json"; rm "$CONTEXT"
is "CONTEXT_FILE"               'app|0'            "CONTEXT_FILE=$WORK/other.json" -- m2_runner_path src/app

# --- m2_stack_shared
profile() { context "{\"runner_kind\": \"docker-compose\", \"magento_root\": \"src\", \"stack_profile\": $1}"; }
rm -f "$CONTEXT"
is "no context: shared"         '|0' -- m2_stack_shared vendor/acme
context '{"magento_root": "src", "stack_profile": null}'
is "no profile: shared"         '|0' -- m2_stack_shared vendor/acme
echo 'not json' > "$CONTEXT"
is "unreadable context: shared" '|0' -- m2_stack_shared vendor/acme
profile '{"synced_paths": ["."]}'
is "whole root"                 '|0' -- m2_stack_shared vendor/acme
profile '{"synced_paths": null}'
is "mounts unknown: not shared" '|1' -- m2_stack_shared app/code/A
profile '{"synced_paths": []}'
is "nothing shared"             '|1' -- m2_stack_shared app/code/A
profile '{"synced_paths": ["app/code", "var", "composer.json"]}'
is "the entry itself"           '|0' -- m2_stack_shared app/code
is "below an entry"             '|0' -- m2_stack_shared app/code/Acme/Foo/etc/module.xml
is "with the root prefix"       '|0' -- m2_stack_shared src/app/code/Acme
is "absolute"                   '|0' -- m2_stack_shared "$PWD/src/var/log"
is "a shared file"              '|0' -- m2_stack_shared composer.json
is "whole components only"      '|1' -- m2_stack_shared app/codex
is "whole components, a file"   '|1' -- m2_stack_shared composer.json.bak
is "the parent of an entry"     '|1' -- m2_stack_shared app
is "not in the list"            '|1' -- m2_stack_shared vendor/acme/pkg
is "the root itself"            '|1' -- m2_stack_shared src

# --- m2_stack_push and m2_stack_pull
tool() { # tool <name>: a copy tool that logs its argument and whether it could read the caller's stdin
    cat > "bin/$1" <<'TOOL'
#!/usr/bin/env bash
printf '%s %s\n' "$(basename "$0")" "$*" >> "$LOG"
if IFS= read -r line; then echo "READ STDIN: $line" >> "$LOG"; fi
[ "${1:-}" != vendor/broken ]
TOOL
    chmod +x "bin/$1"
}
tool copytocontainer; tool copyfromcontainer
profile '{"synced_paths": ["app/code"], "sync_to": "bin/copytocontainer", "sync_from": "bin/copyfromcontainer"}'
calls() { cat "$LOG" 2>/dev/null; }
: > "$LOG"
is "push: a shared path"        '|0' -- m2_stack_push src/app/code/Acme/Foo
[ -z "$(calls)" ] || fail "push copied a shared path: $(calls)"
is "push: not shared"           '|0' -- m2_stack_push src/vendor/acme/pkg phpstan.neon app/code/Acme "$PWD/src/pub/x.js"
[ "$(calls)" = "copytocontainer vendor/acme/pkg
copytocontainer phpstan.neon
copytocontainer pub/x.js" ] || fail "push calls: $(calls)"
: > "$LOG"
is "pull"                       '|0' -- m2_stack_pull src/vendor/acme/pkg src/app/code/Acme
[ "$(calls)" = "copyfromcontainer vendor/acme/pkg" ] || fail "pull calls: $(calls)"

# The caller reads a list from stdin and copies each entry: the tool must not take the rest of the list.
: > "$LOG"
GOT="$(printf 'vendor/a\nvendor/b\nvendor/c\n' | bash -c 'source "$0"; while IFS= read -r p; do m2_stack_push "$p" 2>/dev/null; echo "seen $p"; done' "$LIB")"
[ "$GOT" = "seen vendor/a
seen vendor/b
seen vendor/c" ] || fail "the copy tool drained the caller's stdin: $GOT"
grep -q 'READ STDIN' "$LOG" && fail "the copy tool could read stdin: $(calls)"
[ "$(grep -c . "$LOG")" = 3 ] || fail "three paths, calls: $(calls)"

: > "$LOG"; : > "$LOG.err"
is "a failed copy"              '|1' -- m2_stack_push vendor/broken vendor/fine
[ "$(calls)" = "copytocontainer vendor/broken
copytocontainer vendor/fine" ] || fail "a failed copy stops the rest: $(calls)"
grep -q '^WARN: .*sync_to failed for vendor/broken' "$LOG.err" || fail "no warning for a failed copy: $(cat "$LOG.err")"
: > "$LOG"; : > "$LOG.err"
is "absolute, outside the root" '|1' -- m2_stack_push /etc/hosts
[ -z "$(calls)" ] || fail "a path outside the root was copied: $(calls)"
grep -q '^WARN: .*/etc/hosts is outside the Magento root' "$LOG.err" || fail "no warning for a path outside the root"

: > "$LOG"; : > "$LOG.err"
chmod -x bin/copytocontainer
is "tool not executable"        '|1' -- m2_stack_push vendor/acme
is "shared, tool not executable" '|0' -- m2_stack_push app/code/Acme
profile '{"synced_paths": ["app/code"], "sync_to": null, "sync_from": "bin/gone"}'
is "no tool in the profile"     '|1' -- m2_stack_push vendor/acme
is "tool file missing"          '|1' -- m2_stack_pull vendor/acme
[ "$(grep -c '^WARN: .*vendor/acme is not shared with the container, and the stack has no sync_' "$LOG.err")" = 3 ] \
    || fail "a missing tool gives no warning: $(cat "$LOG.err")"
[ -z "$(calls)" ] || fail "a missing tool still copied: $(calls)"
chmod +x bin/copytocontainer

context '{"magento_root": "src", "stack_profile": null}'
is "no profile: push"           '|0' -- m2_stack_push vendor/acme
rm "$CONTEXT"
is "no context: pull"           '|0' -- m2_stack_pull vendor/acme
[ -z "$(calls)" ] || fail "without a profile something was copied: $(calls)"
profile '{"synced_paths": ["."], "sync_to": "bin/copytocontainer"}'
is "whole root: push"           '|0' -- m2_stack_push vendor/acme bin/magento
[ -z "$(calls)" ] || fail "a whole shared root was copied: $(calls)"

[ "$FAIL" -eq 0 ] && echo "PASS: common.sh and skill-version.sh"
exit "$FAIL"
