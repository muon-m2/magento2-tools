#!/usr/bin/env bash
# magerun2 is extra information: the resolver records it and where it runs, and magerun.sh runs a fixed list of
# read-only commands and nothing else. Docker and magerun2 are stubs that log how they were called.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
command -v php >/dev/null 2>&1 || { echo "skip: php not on PATH"; exit 77; }

ROOT="$PWD"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
SHOP="$WORK/shop"
mkdir -p "$WORK/host" "$WORK/docker" "$SHOP/.claude/.cache"
export LOG="$WORK/log"

cat > "$WORK/magerun-stub" <<'STUB'
#!/usr/bin/env bash
printf '[%s]' "$(basename "$0")" "$@" >> "$LOG"; echo >> "$LOG"
case "${STUB_MODE:-ok}" in
    slow) sleep 30 ;;
    fail) echo "database gone" >&2; exit 1 ;;
    text) echo "no rows here" ;;
    many) seq 1 100 ;;
    *) echo "Cache fallback folder was found."; echo '{"0":{"Group":"php","Message":"a <b>","Result":"ok"}}' ;;
esac
STUB
chmod +x "$WORK/magerun-stub"
# A container of this project. $IN_CONTAINER names the only program of the kind that it has.
cat > "$WORK/docker/docker" <<'STUB'
#!/usr/bin/env bash
case "$1" in
    ps) echo shop-php ;;
    inspect) printf '{"Name":"/shop-php","Mounts":[{"Source":"%s"}]}\n' "$SHOP" ;;
    exec)
        shift 3
        case "$1" in
            php) echo 8.3.1 ;;
            sh) [ "$5" = "${IN_CONTAINER:-}" ] && echo "/usr/local/bin/$5" ;;
            test) exit 1 ;;
            *magerun2*) echo "IN CONTAINER" >> "$LOG"; exec bash "$WORK/magerun-stub" "${@:2}" ;;
        esac ;;
    *) exit 1 ;;
esac
STUB
chmod +x "$WORK/docker/docker"
export WORK SHOP

# --- the resolver: value and source
resolve() { # resolve <PATH prefix> -> "<value> | <source>"
    (cd "$SHOP" && PATH="$1:$PATH" bash "$ROOT/skills/context/scripts/resolve-context.sh" --no-cache 2>/dev/null) \
        | python3 -I -c 'import json,sys; d=json.load(sys.stdin); print(d["tools"]["magerun2"], "|", d["resolution_source"]["tools.magerun2"])'
}
is() { [ "$2" = "$3" ] || fail "$1: got '$2', expected '$3'"; }
printf '#!/usr/bin/env bash\nexit 1\n' > "$WORK/host/docker"; chmod +x "$WORK/host/docker"
echo '{}' > "$SHOP/composer.lock"
if ! command -v n98-magerun2 >/dev/null 2>&1 && ! command -v magerun2 >/dev/null 2>&1; then
    is "nowhere" "$(resolve "$WORK/host")" "None | None"
fi
is "in the container" "$(IN_CONTAINER=magerun2 resolve "$WORK/docker")" "magerun2 | runner: PATH"
cp "$WORK/magerun-stub" "$WORK/host/n98-magerun2"
is "on the host, bare PHP" "$(resolve "$WORK/host")" "n98-magerun2 | host: PATH"
is "container before host" "$(IN_CONTAINER=n98-magerun2 resolve "$WORK/docker:$WORK/host")" "n98-magerun2 | runner: PATH"
is "only on the host" "$(resolve "$WORK/docker:$WORK/host")" "n98-magerun2 | host: PATH"
mkdir -p "$SHOP/vendor/bin"; cp "$WORK/magerun-stub" "$SHOP/vendor/bin/n98-magerun2"
is "in the project, container" "$(resolve "$WORK/docker")" "vendor/bin/n98-magerun2 | runner: vendor/bin"
is "in the project, bare PHP" "$(resolve "$WORK/host")" "vendor/bin/n98-magerun2 | host: vendor/bin"

# --- --no-write leaves the cache alone
echo old > "$SHOP/.claude/.cache/context.json"
(cd "$SHOP" && PATH="$WORK/host:$PATH" bash "$ROOT/skills/context/scripts/resolve-context.sh" --no-write 2>/dev/null) \
    | python3 -I -c 'import json,sys; json.load(sys.stdin)' || fail "--no-write prints no document"
is "--no-write" "$(cat "$SHOP/.claude/.cache/context.json")" old

# --- the wrapper
context() { # context <value> <source> <runner>
    printf '{"magento_root":"src","runner":"%s","tools":{"magerun2":%s},"resolution_source":{"tools.magerun2":"%s"}}' \
        "$3" "$1" "$2" > "$SHOP/.claude/.cache/context.json"
}
run() { : > "$LOG"; OUT="$(cd "$SHOP" && PATH="$WORK/docker:$WORK/host:$PATH" bash "$ROOT/skills/context/scripts/magerun.sh" "$@" 2>"$WORK/err")"; RC=$?; }
context '"n98-magerun2"' "host: PATH" ""
run sys:check
[ "$RC" = 0 ] || fail "sys:check exits $RC: $(cat "$WORK/err")"
is "fixed options" "$(cat "$LOG")" \
    "[n98-magerun2][sys:check][--no-interaction][--no-ansi][--skip-config][--skip-root-check][--root-dir=src]"
run --json sys:check
is "JSON rows" "$OUT" '[{"Group": "php", "Message": "a <b>", "Result": "ok"}]'
context '"magerun2"' "runner: PATH" "docker exec -i shop-php"
run indexer:list
grep -q 'IN CONTAINER' "$LOG" || fail "a magerun2 of the container does not run there"
grep -q 'root-dir' "$LOG" && fail "the container gets a host path"
context '"n98-magerun2"' "host: PATH" ""

# Everything else is refused before anything starts.
while IFS= read -r line; do
    [ -n "$line" ] || continue
    IFS='~' read -r -a words <<< "$line"
    run "${words[@]}"
    [ "$RC" = 2 ] || fail "not refused (exit $RC): $line"
    [ ! -s "$LOG" ] || fail "started magerun2 for: $line"
    grep -q '^FAIL: magerun: ' "$WORK/err" || fail "no message for: $line"
done <<'REFUSED'
db:query
db:query~SELECT 1
db:dump
script
dev:console
config:set
config:store:get
config:env:show
sys:info
sys:cron:run
sys:check~--format=json
sys:check~db:dump
sys:check; touch pwned
sys:check $(touch pwned)
sys:chec
SYS:CHECK
 sys:check
--json
--json~db:dump
--root-dir=/~sys:check
REFUSED
run; [ "$RC" = 2 ] || fail "no command: exit $RC"
run ""; [ "$RC" = 2 ] || fail "empty command: exit $RC"
run $'sys:check\ndb:dump'; [ "$RC" = 2 ] && [ ! -s "$LOG" ] || fail "a line break gets past the list"
[ ! -e "$SHOP/pwned" ] || fail "an argument reached a shell"

# A context that names another program is refused too.
for value in '"rm"' '"sh -c magerun2"' '"magerun2; rm"' '["magerun2"]'; do
    context "$value" "host: PATH" ""; run sys:check
    [ "$RC" = 2 ] && [ ! -s "$LOG" ] || fail "ran $value from the context (exit $RC)"
done
context null "" ""; run sys:check; [ "$RC" = 3 ] || fail "without magerun2: exit $RC, expected 3"
grep -q '^SKIP: magerun: ' "$WORK/err" || fail "without magerun2: no SKIP line"
context '"n98-magerun2"' "host: PATH" ""

export STUB_MODE=fail; run sys:check; [ "$RC" = 1 ] && grep -q 'database gone' "$WORK/err" || fail "a failure: exit $RC"
STUB_MODE=text; run --json sys:check; [ "$RC" = 1 ] || fail "no rows: exit $RC"
STUB_MODE=many; run sys:cron:history; [ "$(printf '%s\n' "$OUT" | wc -l)" -le 61 ] || fail "a long table is printed whole"
printf '%s' "$OUT" | grep -q '40 more lines' || fail "a cut table does not say so"
STUB_MODE=slow; START=$SECONDS; M2_CHECK_TIMEOUT=1 run sys:check
[ "$RC" = 1 ] && [ $((SECONDS - START)) -lt 15 ] && grep -q 'within 1 seconds' "$WORK/err" || fail "no time limit (exit $RC)"
run --list; [ "$RC" = 0 ] && [ "$(printf '%s\n' "$OUT" | wc -l)" -eq 4 ] || fail "--list"

# The reference lists the same commands.
while read -r name _; do
    grep -qF "| \`$name\` |" skills/context/references/doctor.md || fail "doctor.md does not explain $name"
done <<< "$OUT"

# --- the debug snapshot adds two sections when the context has magerun2, and is unchanged without it
snapshot() { # snapshot <magerun2 as JSON>
    mkdir -p "$WORK/snap/bin"; cp "$WORK/magerun-stub" "$WORK/snap/bin/magerun2"
    printf '{"runner":"","magento_cli":"true","magento_root":".","tools":{"magerun2":%s},"resolution_source":{"tools.magerun2":"path:magerun2"}}' "$1" \
        > "$WORK/snap/context.json"
    (cd "$WORK/snap" && PATH="$WORK/host:$PATH" CONTEXT_FILE=context.json bash "$ROOT/skills/debug/scripts/snapshot.sh" 2>&1)
}
STUB_MODE=ok; snapshot '"bin/magerun2"' > "$WORK/with"; snapshot null > "$WORK/without"
grep -q 'Environment check (magerun2)' "$WORK/with" && grep -q 'Last cron runs (magerun2)' "$WORK/with" \
    && grep -q 'Cache fallback folder' "$WORK/with" || { fail "the snapshot does not show what magerun2 adds"; cat "$WORK/with"; }
grep -q magerun2 "$WORK/without" && fail "the snapshot names magerun2 although the context has none"

[ "$FAIL" -eq 0 ] && echo "PASS: magerun2 is found, and only its read-only commands run"
exit "$FAIL"
