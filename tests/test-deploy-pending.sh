#!/usr/bin/env bash
# pending.sh tells what an installation still has to do, with read-only commands, and never takes "could not be
# checked" for "nothing to do". The Magento CLI is a stub that logs its commands.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

ROOT="$PWD"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
SHOP="$WORK/shop"
mkdir -p "$SHOP/bin" "$SHOP/app/etc" "$SHOP/.claude/.cache" "$WORK/path"
export LOG="$WORK/log" WORK
cat > "$SHOP/bin/magento" <<'STUB'
#!/usr/bin/env bash
echo "$1" >> "$LOG"
case "$1" in
    setup:db:status)
        case "${DB:-ok}" in
            ok) echo "All modules are up to date." ;;
            old) echo "Declarative Schema is not up to date"; echo "Run 'setup:upgrade' to update your DB schema and data."; exit 2 ;;
            newer) echo "Some modules use code versions newer or older than the database."; echo "Run 'setup:upgrade'"; exit 2 ;;
            two) echo "Usage: something else"; exit 2 ;;
            down) echo "SQLSTATE[HY000] Access denied for user 'shopuser'@'dbhost'" >&2; exit 1 ;;
            slow) sleep 30 ;;
        esac ;;
    app:config:status) [ "${CONF:-ok}" = ok ] || { echo "Config files have changed. Run app:config:import or setup:upgrade"; exit 2; } ;;
    queue:consumers:list) printf 'product_action\nacme.old\n' ;;
    deploy:mode:show) echo "Current application mode: ${MODE:-developer}. (Note: Environment variables may override this value.)" ;;
    *) echo "unexpected command $1"; exit 1 ;;
esac
STUB
chmod +x "$SHOP/bin/magento"
context() { printf '{"magento_cli":%s,"runner":"%s","runner_kind":"%s","magento_root":".","tools":{"magerun2":%s},"resolution_source":{"tools.magerun2":"host: PATH"}}' \
    "$1" "${2:-}" "${3:-bare}" "${4:-null}" > "$SHOP/.claude/.cache/context.json"; }
run() { : > "$LOG"; OUT="$(cd "$SHOP" && PATH="$WORK/path:$PATH" bash "$ROOT/skills/deploy/scripts/pending.sh" "$@" 2>"$WORK/err")"; RC=$?; }
has() { case "$OUT" in *"$1"*) ;; *) fail "$2: the output lacks '$1':
$OUT" ;; esac; }
rc() { [ "$RC" = "$1" ] || fail "$2: exit $RC, expected $1"; }
context '"bin/magento"'

run; rc 0 "nothing pending"; has "Result: 0 pending, 0 unknown" "nothing pending"
has "Not checked:" "nothing pending"
[ "$(sort -u "$LOG" | tr '\n' ' ')" = "app:config:status deploy:mode:show queue:consumers:list setup:db:status " ] \
    || fail "other commands than the four read-only ones ran: $(cat "$LOG")"
DB=old run; rc 3 "database"; has "PENDING database: setup:db:status asks for setup:upgrade" "database"
DB=newer run; rc 3 "code older than the database"; has "setup:upgrade does not help" "code older than the database"
CONF=old run; rc 3 "configuration"; has "PENDING configuration" "configuration"

# No answer is unknown, and the message of the database does not get into the result.
DB=down run; rc 1 "database down"; has "UNKNOWN database: setup:db:status ended with exit code 1" "database down"
case "$OUT" in *shopuser*|*dbhost*) fail "the result holds the database user or host" ;; esac
grep -q 'WARN: pending: setup:db:status: .*Access denied' "$WORK/err" || fail "the reason is not on stderr"
DB=two run; rc 1 "exit 2 of something else"; has "UNKNOWN database" "exit 2 of something else"
START=$SECONDS; DB=slow M2_CHECK_TIMEOUT=1 run; rc 1 "timeout"; has "did not finish within 1 seconds" "timeout"
[ $((SECONDS - START)) -lt 15 ] || fail "the time limit does not end the command"
DB=down CONF=old run; rc 3 "pending and unknown"; has "Result: 1 pending, 1 unknown" "pending and unknown"
context null; run; rc 1 "no CLI"; has "UNKNOWN database: there is no Magento CLI" "no CLI"
context '"bin/magento"'

# Production mode: what is missing is known, whether it is current is not.
MODE=production run; rc 3 "production"
has "PENDING generated code: production mode without generated/metadata/global.php" "production"
has "PENDING static content" "production"
mkdir -p "$SHOP/generated/metadata" "$SHOP/pub/static"
touch "$SHOP/generated/metadata/global.php" "$SHOP/pub/static/deployed_version.txt"
MODE=production run; rc 0 "production, built"
has "whether the generated code matches the code of now" "production, built"
rm "$SHOP/pub/static/deployed_version.txt"
echo "<?php return ['static_content_on_demand_in_production' => 1, 'crypt' => ['key' => 'topsecret']];" > "$SHOP/app/etc/env.php"
MODE=production run; rc 0 "on demand"; has "static content: app/etc/env.php lets Magento create it" "on demand"
case "$OUT$(cat "$WORK/err")" in *topsecret*) fail "prints from env.php" ;; esac
# Files that live only in the container are asked for there; a container that fails is no "missing".
cat > "$WORK/path/docker" <<'STUB'
#!/usr/bin/env bash
shift 3
case "$1 $2" in
    "test -e") [ "${BOX:-}" = broken ] && { echo "Error response from daemon" >&2; exit 1; }; [ "$3" = generated/metadata/global.php ] ;;
    "bin/magento "*) shift; exec bin/magento "$@" ;;
    *) exit 1 ;;
esac
STUB
chmod +x "$WORK/path/docker"; rm -r "$SHOP/generated" "$SHOP/app/etc/env.php"
context '"docker exec -i shop-php bin/magento"' "docker exec -i shop-php" docker-exec
MODE=production run; rc 3 "container"; has "none    generated code: generated/metadata/global.php exists" "container"; has "PENDING static content" "container"
BOX=broken MODE=production run; rc 1 "container fails"; has "UNKNOWN generated code" "container fails"
context '"bin/magento"'

# Queue consumers of the modules that are deployed, from app/code and from vendor/.
new_module() { # new_module <dir> <name> <consumer>
    mkdir -p "$SHOP/$1/etc"
    echo "<config><module name=\"$2\"><sequence><module name=\"Acme_Base\"/></sequence></module></config>" > "$SHOP/$1/etc/module.xml"
    echo "<config><!-- <consumer name=\"acme.gone\"/> --><consumer name=\"$3\" queue=\"q\"/></config>" > "$SHOP/$1/etc/queue_consumer.xml"
}
new_module app/code/Acme/Old Acme_Old acme.old; new_module vendor/acme/module-export Acme_Export acme.export
MODULES="Acme_Old" run; rc 0 "known consumer"
MODULES="Acme_Old Acme_Export" run; rc 3 "new consumer"; has "start them after the deploy: acme.export (Acme_Export)" "new consumer"
MODULES="Acme_Nowhere" run; rc 1 "module not found"; has "UNKNOWN queue consumers: module not found: Acme_Nowhere" "module not found"

# magerun2 only adds a line.
printf '#!/usr/bin/env bash\n[ "${MR:-}" = bad ] && exit 1\necho %s\n' "'{\"0\":{\"code\":\"catalog_rule\",\"status\":\"invalid\"},\"1\":{\"code\":\"x\",\"status\":\"valid\"}}'" > "$WORK/path/n98-magerun2"
chmod +x "$WORK/path/n98-magerun2"; context '"bin/magento"' "" bare '"n98-magerun2"'
run; rc 0 "magerun2"; has "info    magerun2: indexers that need a reindex: catalog_rule" "magerun2"
MR=bad run; rc 0 "magerun2 fails"

run --json; printf '%s' "$OUT" | python3 -I -c '
import json, sys
d = json.load(sys.stdin)
assert d["result"] == "none" and d["checkedThrough"] == "bin/magento" and {i["state"] for i in d["items"]} == {"none"}' || fail "--json"
run --fix; rc 2 "unknown option"

# deploy runs it before its gate and shows the result there.
python3 -I - <<'PY' || FAIL=1
import re, sys
skill = open('skills/deploy/SKILL.md', encoding='utf-8').read()
one, two = (re.search(rf'^### Phase {n} .*?(?=^### )', skill, re.M | re.S).group(0) for n in (1, 2))
bad = []
if 'scripts/pending.sh' not in one: bad.append('Phase 1 of deploy does not run pending.sh')
if not re.search(r'Exit 0:? nothing.*1:? .*3:? ', one, re.S): bad.append('Phase 1 does not explain the exit codes')
if 'Pending Work' not in two: bad.append('the approval gate of deploy does not show the pending work')
if '## Pending Work' not in open('skills/deploy/templates/plan.md', encoding='utf-8').read(): bad.append('plan.md has no Pending Work section')
for b in bad: print('FAIL:', b)
sys.exit(bool(bad))
PY

[ "$FAIL" -eq 0 ] && echo "PASS: pending work is reported, nothing is done, unknown stays unknown"
exit "$FAIL"
