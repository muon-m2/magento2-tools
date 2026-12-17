#!/usr/bin/env bash
# debug errors: equal errors become one group, mapped to module and code, customer data in a log is never
# printed, and what was not read is said. "No logs" is not "no errors".
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'chmod -R u+rwX "$WORK"; rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
# shellcheck source=lib/wiring-fixture.sh
source "$ROOT/tests/lib/wiring-fixture.sh"
ERRORS="$ROOT/skills/debug/scripts/errors.sh"
TRIAGE="$ROOT/skills/debug/scripts/log-triage.sh"

# ask <expected exit code> <args…>: the answer goes to $WORK/out
ask() {
    local want="$1" rc; shift
    bash "$ERRORS" "$@" > "$WORK/out" 2> "$WORK/err"; rc=$?
    [ "$rc" = "$want" ] || { fail "errors $* exits $rc, expected $want"; sed 's/^/    /' "$WORK/err" "$WORK/out"; }
}
has()     { grep -qF -- "$1" "$WORK/out" || { fail "missing: $1"; sed 's/^/    /' "$WORK/out"; }; }
has_not() { if grep -qF -- "$1" "$WORK/out"; then fail "unexpected: $1"; fi; }

make_wiring_project "$WORK/p"
mkdir -p "$WORK/p/vendor/other/module-pay/etc"
printf '<config><module name="Other_Pay"/></config>\n' > "$WORK/p/vendor/other/module-pay/etc/module.xml"
cd "$WORK/p" || exit 1

# --- nothing to read ---------------------------------------------------------------------------------------
ask 1; has 'nothing to read'; has_not 'no errors in'
mkdir -p var/log var/report/api var/report/ab
ask 1; has 'nothing to read'
ask 1 --format=json; has '"status": "nothing to read"'
: > var/log/system.log
ask 0; has 'no errors in what was read: 1 log'

# --- grouping and mapping ------------------------------------------------------------------------------------
# thing <time> <product id>: an exception as Monolog writes it, with the path of a container
thing() {
    cat <<X
[$1.000000+00:00] main.CRITICAL: Cannot load $2 {"exception":"[object] (Acme\\\\Shop\\\\Exception\\\\PriceException(code: 0): Cannot load $2 at /var/www/html/vendor/magento/framework/Foo.php:45)
[stacktrace]
#0 /var/www/html/generated/code/Acme/Shop/Plugin/PricePlugin/Interceptor.php(5): Magento\\\\Framework\\\\Foo->load('argument-secret')
#1 /var/www/html/app/code/Acme/Shop/Plugin/PricePlugin.php(9): Acme\\\\Shop\\\\Plugin\\\\PricePlugin\\\\Interceptor->___callParent(Array)
#2 /var/www/html/vendor/magento/framework/Interceptor.php(135): Acme\\\\Shop\\\\Plugin\\\\PricePlugin->aroundGetPrice(Object(X))
#3 {main}
"} []
X
}
{ thing 2026-06-01T10:00:00 12; thing 2026-06-02T10:00:00 13
  cat <<'X'
[2026-06-03T09:00:00.000000+00:00] main.CRITICAL: Exception: Boom in /srv/packages/linked/Model/X.php:7
Stack trace:
#0 /srv/vendor/magento/framework/App/Http.php(116): Acme\Linked\Model\X->run()
#1 {main} [] []
[2026-06-03T09:00:00.000000+00:00] main.CRITICAL: RuntimeException: Declined in /srv/vendor/other/module-pay/Model/Pay.php:3
Stack trace:
#0 /srv/vendor/magento/framework/App/Http.php(116): Other\Pay\Model\Pay->run()
#1 {main} [] []
[2026-06-03T09:00:00.000000+00:00] main.CRITICAL: LogicException: Core only in /srv/vendor/magento/module-catalog/Model/Thing.php:3
Stack trace:
#0 {main} [] []
X
} > var/log/exception.log
# The same entries again, as debug.log repeats them: not counted twice.
cp var/log/exception.log var/log/debug.log
thing 2026-05-01T10:00:00 14 > var/log/exception.log.1
thing 2026-04-01T10:00:00 15 | gzip > var/log/exception.log.2.gz
cat > var/log/system.log <<'X'
[2026-06-01T10:00:00.000000+00:00] main.INFO: ordinary [] []
[2026-06-01T10:00:00.000000+00:00] main.CRITICAL: Type Error occurred when creating object: Acme\Shop\Plugin\PricePlugin, Too few arguments [] []
[01-Jun-2026 10:00:00 UTC] PHP Fatal error:  Allowed memory size of 99 bytes exhausted in /srv/app/code/Acme/Shop/Model/Thing.php on line 10
X
# Report files have no exception class: JSON joins its log entry, the serialized one has none.
printf '{"0":"Cannot load 77","1":"#1 /var/www/html/app/code/Acme/Shop/Plugin/PricePlugin.php(9): A->b()\\n#2 {main}","url":"/x"}' > var/report/ab/1
printf 'a:2:{i:0;s:8:"Old \303\251 tx";i:1;s:9:"#0 {main}";}' > var/report/2
ask 0
has '7 different errors'
has '1. **4x** Acme\Shop\Exception\PriceException: Cannot load N'
has '   - Acme_Shop, Acme\Shop\Plugin\PricePlugin::aroundGetPrice, app/code/Acme/Shop/Plugin/PricePlugin.php:9, plugin on Magento\Catalog\Model\Thing'
has '2026-04-01 10:00 to '
has 'debug.log 2, exception.log 4, var/report 1'
has 'Acme_Linked, Acme\Linked\Model\X::run, vendor/acme/module-linked/Model/X.php:7, file is not in this tree'
has 'report it to its vendor'; has 'package other/module-pay'
has 'no project code in the trace'
has 'next: perf-audit --module=Acme_Shop'
has 'Too few arguments'; has 'Old'
has_not 'ordinary'; has_not 'argument-secret'
ask 0 --module=Acme_Linked; has '1 different errors of Acme_Linked'; has 'Boom'
ask 0 --module=Acme_None; has 'no errors of Acme_None'; has 'Acme_None is not a module of this tree'
ask 0 --limit=1; has '6 more, add --limit=0'; has_not 'Boom'
ask 0 --since=2026-06-03; has 'Boom'; has_not 'Type Error'
ask 0 --since=2026-05-31 --module=Acme_Shop --sort=count; has '**2x** Acme\Shop\Exception\PriceException'
ask 0 --format=json --limit=1
python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); g=d["groups"][0]
assert (d["status"],d["groupsTotal"],g["count"],g["line"],g["fileExists"])==("complete",7,4,9,True), d' "$WORK/out" || fail "JSON"
ask 2 --since=soon; ask 2 --limit=x; ask 2 --sort=a; ask 2 --format=sarif; ask 2 --module=Acme; ask 2 --nope; ask 2 --max-mb=0
( cd "$WORK" && mkdir -p empty && cd empty && bash "$ERRORS" >/dev/null 2>&1 ); [ $? = 2 ] || fail "no Magento root is not exit 2"

# Nothing is left on disk, also no index.
[ -z "$(find . -newer var/report/2 -type f)$(ls -d .claude 2>/dev/null)" ] || fail "errors wrote a file"

# An exception that was wrapped, a module that only the message names, and an own package copied into vendor/.
rm -rf var/log/* var/report/*
cat > var/log/exception.log <<'X'
[2026-06-01T10:00:00.000000+00:00] main.CRITICAL: Wrapped {"exception":"[object] (GraphQL\\Error\\Error(code: 0): Wrapped at /srv/vendor/webonyx/graphql-php/src/Error.php:171)
[stacktrace]
#0 {main}
[previous exception] [object] (Acme\\Shop\\Inner(code: 0): Inner at /srv/app/code/Acme/Shop/Model/Thing.php:5)
[stacktrace]
#0 {main}
"} []
[2026-06-01T10:00:00.000000+00:00] main.CRITICAL: Error: Acme\Shop\Model\Thing::make(): wrong in /srv/vendor/magento/module-catalog/Model/Thing.php:3
Stack trace:
#0 {main} [] []
[2026-06-01T10:00:00.000000+00:00] main.CRITICAL: Error: Own in /srv/vendor/other/module-pay/Model/Pay.php:3
Stack trace:
#0 {main} [] []
X
ask 0
has 'GraphQL\Error\Error: Wrapped'; has 'app/code/Acme/Shop/Model/Thing.php:5'
has '   - Acme_Shop, Acme\Shop\Model\Thing, app/code/Acme/Shop/Model/Thing.php'
printf '{"vendor":"Other"}' > "$WORK/context.json"
CONTEXT_FILE="$WORK/context.json" ask 0; has 'fix, in the repository of this package'

# --- customer data ----------------------------------------------------------------------------------------------
rm -rf var/log/* var/report/*
cat > "$WORK/private.txt" <<'X'
Customer zz-jane.doe@example.com not found
Customer zz-jane%40example.com not found
Duplicate entry 'zz-jane' for key 'customer_entity.EMAIL'
Customer name: zz-Jane Doe, city: zz-Paris
password: zz-correct horse zz-battery
Authorization: Basic enotamFuZTpwYXNz
Bearer enotamFuZTpwYXNzzz rejected
Invalid token zzAbCdEfGh
Login with session zz12ab34cd56 refused
PHPSESSID=zzabcdef expired
GET https://zz-user:zz-pass@shop.example.com/a?token=zz-tok failed
GET /rest/V1/carts/mine?zz=zz-value&b=zz-other failed
Client 203.0.113.97 blocked, also 2001:db8::9797
Card 4111 1111 1111 9797 declined
Call +49 171 559797 failed
Order 000009797 and ORD-ZZ-9797A failed
Response {"firstname":"zz-Jane","street":["zz-Road"]} [] []
Response [{"a":"zz-Jane"}] {"customer":"zz-Jane"} []
Array ( [firstname] => zz-Jane )
[firstname] => zz-Jane
Response <customer><name>zz-Jane</name></customer>
SQLSTATE[23000]: Integrity constraint, query was: INSERT INTO `customer` VALUES ('zz-Jane', 1)
UPDATE customer SET a = zz-Jane WHERE b = 2
Cannot read /var/import/zz-jane/customers.csv
Cannot read "zz-Jane's file" or 'zz-O'Brien' or “zz-Jane” or `zz-jane`
Unterminated 'zz-Jane Doe
Value a:1:{s:4:"name";s:7:"zz-Jane";}
Key sk_live_zz97abcdef and 550e8400-e29b-41d4-a716-4466559797ab
X
{ while IFS= read -r line; do printf '[2026-06-01T10:00:00.000000+00:00] main.ERROR: %s\n' "$line"; done < "$WORK/private.txt"
  printf '[2026-06-01T10:00:00.000000+00:00] main.ERROR: Failed {"customer":"zz-Jane"} []\nzz-Jane in a continuation line\n'
  printf '[2026-06-01T10:00:00.000000+00:00] main.ERROR: Long %04000d zz-jane.doe@example.com\n' 0
  printf '[2026-06-01T10:00:00.000000+00:00] main.ERROR: Forged \033[31m\xe2\x80\xae text\r\n'
} > var/log/system.log
while IFS= read -r line; do
    n=$((${n:-0} + 1)); MSG="$line" python3 -I -c 'import json,os; print(json.dumps({"0": os.environ["MSG"], "1": "#0 {main}"}))' > "var/report/$n"
done < "$WORK/private.txt"
for mode in "ask 0 --limit=0" "ask 0 --limit=0 --format=json" triage "triage customer"; do
    case "$mode" in
        ask*) $mode; has 'Duplicate entry' ;;
        triage) bash "$TRIAGE" var/log/system.log > "$WORK/out" || fail "log-triage" ;;
        *) bash "$TRIAGE" var/log/system.log customer > "$WORK/out" || fail "log-triage with a pattern" ;;
    esac
    leak="$(grep -iE 'zz[-_A-Za-z0-9]|97|enota|correct|doe|example\.com' "$WORK/out")"
    [ -z "$leak" ] || fail "$mode prints customer data:
$leak"
    LC_ALL=C grep -q "$(printf '\033')" "$WORK/out" && fail "$mode prints control characters"
done
ask 0 --limit=0
has 'customer_entity.EMAIL'; has 'Customer EMAIL not found'; has 'Client IP blocked'

# --- gaps ----------------------------------------------------------------------------------------------------------
rm -rf var/log/* var/report/*
thing 2026-06-01T10:00:00 1 > var/log/system.log
echo 'x' > var/log/old.log.1.bz2; echo 'plain words' > var/log/custom.log; echo 'neither' > var/report/9
printf 'not a gzip' > var/log/broken.log.gz; mkfifo var/log/pipe.log
ask 1
has '**1x**'; has 'NOT READ: 5'; has 'only .gz'; has 'var/log/custom.log: not in the format'; has 'var/report/9: unknown format'
has 'var/log/broken.log.gz: stopped'; has 'var/log/pipe.log: not a regular file'; has_not 'plain words'
if [ "$(id -u)" != 0 ]; then
    rm -rf var/log/* var/report/*; echo x > var/log/system.log; chmod 000 var/log/system.log
    ask 1; has 'nothing to read'; has 'var/log/system.log: Permission denied'
    chmod 600 var/log/system.log
fi

# Large files: the newest part is read, the gap is named, and hostile lines do not take forever.
rm -rf var/log/* var/report/*
python3 -I - <<'PY'
head = '[2026-06-01T10:00:00.000000+00:00] main.ERROR: '
with open('var/log/system.log', 'w') as fh:
    fh.write(head + 'the oldest\n')
    fh.write(('x' * 1000 + '\n') * 3000)
    fh.write(head + 'the newest\n')
with open('var/log/hostile.log', 'w') as fh:
    for i, bad in enumerate(['a' * 5000, 'a.' * 2500, 'a/' * 2500, "'" * 5000, '[object] (' * 500, '=' * 5000, ' in /' * 1000,
                             '<a ' * 1600, '::' * 2500, 'SELECT ' * 700, 'A\\' * 2500, '-' * 5000, '"a ' * 1600, '1 ' * 2500,
                             'a=' * 2500, 'key ' * 1200, 'user_' * 1000]):
        fh.write('%s%d %s\n' % (head, i, bad))
PY
start="$(date +%s)"
ask 1 --max-mb=4 --limit=0
[ $(($(date +%s) - start)) -lt 20 ] || fail "hostile lines take too long"
has 'the newest'; has_not 'the oldest'; has 'var/log/system.log: only the last 1 MB of 2 MB read'

# --- the other log mode, and the text of the skill --------------------------------------------------------------------
printf '[2026-06-01T10:00:00.000000+00:00] main.INFO: a 1\nbelow needle\n[2026-06-02T10:00:00.000000+00:00] main.INFO: a 2\n' > var/log/system.log
count() { bash "$TRIAGE" "$@" | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["top_20"][0]["count"])'; }
[ "$(count var/log/system.log)" = 2 ] || fail "log-triage does not group"
[ "$(count var/log/system.log needle)" = 1 ] || fail "log-triage does not search the lines of an entry"
[ "$(count var/log/system.log --since=2026-06-02)" = 1 ] || fail "log-triage --since"
grep -qF '${CLAUDE_SKILL_DIR}/scripts/errors.sh' "$ROOT/skills/debug/SKILL.md" || fail "SKILL.md does not name errors.sh"

# --- masking, case by case
python3 -I -B - "$ROOT/skills/context/scripts/lib" <<'PY' || FAIL=1
import sys
sys.path.insert(0, sys.argv[1])
from magento_logs import normalise, clean
bad = 0
for text, secret in (
    ('Login failed for "zz-jane.doe"', 'jane'), ("No account for 'janedoe' in 'Springfield'", 'janedoe'),
    ("No account for 'janedoe' in 'Springfield'", 'Springfield'), ("Invalid option 'janedoe'", 'janedoe'),
    ("Value of field 'Janedoe' is wrong", 'Janedoe'), ('customer name: Doe, Jane', 'Jane'),
    ('Shipping address: 12 Main Street; Springfield, Acmeland', 'Springfield'),
    ('lastname=Doe; Jane wants a refund', 'Jane'),
    ('Order failed \U000e0049\U000e0047\u180e\ufe0f\u3164 now', '\U000e0049'), ('x\u180ey', '\u180e'), ('x\ufe0fy', '\ufe0f'),
    ('x\U000f0000y', '\U000f0000'), ('x\u3164y', '\u3164'),
):
    for shown in (normalise(text),) + ((clean(text),) if not secret.isascii() else ()):
        if secret in shown:
            bad = 1; print('FAIL: private or hidden text is printed: %r -> %r' % (text, shown))
for text, part in (("Class 'Acme\\Shop\\Model\\Thing' does not exist", 'Acme\\Shop\\Model\\Thing'),
                   ("Column not found: Unknown column 'is_paid'", "'is_paid'"), ("Module 'Acme_Shop' is missing", 'Acme_Shop'),
                   ('Prüfung fehlgeschlagen für 東京', 'Prüfung'), ('Undefined array key "sku"', 'sku')):
    if part not in normalise(text):
        bad = 1; print('FAIL: a name of the program is lost: %r -> %r' % (text, normalise(text)))
sys.exit(bad)
PY

[ "$FAIL" -eq 0 ] && echo "PASS: debug errors"
exit "$FAIL"
