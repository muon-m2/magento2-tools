#!/usr/bin/env bash
# i18n: extract.sh, merge-csv.sh and validate-csv.sh. A translation must never be lost, and a broken CSV
# must not be called valid.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

S="$PWD/skills/i18n/scripts"
. tests/lib/no-python-path.sh
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
make_no_python_path "$WORK/nopy"
cd "$WORK" || exit 1
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
run() { "$@" >out 2>err </dev/null; rc=$?; }

# ================================================================ validate-csv.sh
# issues <expected: valid type:line,…> — of a CSV on stdin. Not in a pipe: there FAIL=1 would be lost.
issues() {
    local want="$1" got; cat > v.csv
    run bash "$S/validate-csv.sh" v.csv
    got="$(python3 -I -c '
import json, sys
d = json.load(open("out"))
print(str(d["valid"]).lower(), ",".join("%s:%s" % (i["type"], i.get("line", "-")) for i in d["issues"]))')"
    [ "$rc:$got" = "0:$want" ] || fail "validate-csv: '$rc:$got', expected '0:$want' for: $(head -c 120 v.csv)"
}
issues 'true ' < <(printf '"Hello %%1","Hallo %%1"\n"Empty",""\n"say ""hi""","sag ""hi"""\n')
python3 -I -c '
import json
d = json.load(open("out"))
assert (d["row_count"], d["empty_translations"], d["placeholder_mismatches"]) == (3, 1, 0), d' || fail "validate-csv: wrong counts"
issues 'false placeholder-mismatch:2' < <(printf '"A","A"\n"Save %%1 of %%2","Sichern %%1"\n')
issues 'false row-shape:1,row-shape:2' < <(printf '"one"\n"a","b","c"\n')
issues 'false encoding:-' < <(printf '\357\273\277"A","B"\n')
issues 'false encoding:-' < <(printf '"A","\344"\n')
# A missing quote swallows what follows it.
issues 'false row-shape:2' < <(printf '"A","B"\n"Hello","Hallo\n"Bye","Ciao"\n')
issues 'false line-break:2' < <(printf '"A","B"\n"Hello","Hallo\n')
run bash "$S/validate-csv.sh"; [ "$rc" = 2 ] || fail "validate-csv without a file: exit $rc"
run bash "$S/validate-csv.sh" none.csv; [ "$rc" = 2 ] || fail "validate-csv, a missing file: exit $rc"
run env PATH="$WORK/nopy" bash "$S/validate-csv.sh" v.csv
[ "$rc" = 3 ] && [ ! -s out ] || fail "validate-csv without python3: exit $rc, printed $(cat out)"

# ================================================================ merge-csv.sh
merge() { run bash "$S/merge-csv.sh" "$@"; }
printf '"Hello",""\n"Bye",""\n' > fresh.csv
printf '"Bye","Ciao"\r\n"Gone","Weg"\r\n"Hello","Hallo"\r\n' > de.csv
merge fresh.csv de.csv
[ "$rc" = 0 ] && [ "$(cat de.csv)" = "$(printf '"Bye","Ciao"\r\n"Hello","Hallo"\r')" ] || fail "merge: $(cat -v de.csv)"
[ "$(tr -d '\r' < de.obsolete.csv)" = '"Gone","Weg"' ] || fail "merge: obsolete file: $(cat de.obsolete.csv)"
# The same again, with nothing new to move: the translation must still exist somewhere.
merge fresh.csv de.csv
grep -q '"Gone","Weg"' de.obsolete.csv 2>/dev/null || fail "merge: the second run lost an obsolete translation"
# Another phrase disappears: both are kept.
printf '"Hello",""\n' > fresh2.csv
merge fresh2.csv de.csv
grep -q '"Gone","Weg"' de.obsolete.csv && grep -q '"Bye","Ciao"' de.obsolete.csv || fail "merge: obsolete now $(cat de.obsolete.csv)"
# The phrases come back: so do their translations, and the file that is empty now goes.
printf '"Hello",""\n"Bye",""\n"Gone",""\n"New",""\n' > fresh.csv
merge fresh.csv de.csv
[ "$(tr -d '\r' < de.csv)" = "$(printf '"Hello","Hallo"\n"Bye","Ciao"\n"Gone","Weg"\n"New",""')" ] \
    || fail "merge: phrases that came back: $(cat de.csv)"
[ ! -e de.obsolete.csv ] || fail "merge: an empty obsolete file stays: $(cat de.obsolete.csv)"
# An extraction that found nothing is a failed one: it must not empty the locale.
cp de.csv before.csv; : > nothing.csv
merge nothing.csv de.csv
[ "$rc" = 2 ] && cmp -s de.csv before.csv && [ ! -e de.obsolete.csv ] || fail "merge: an empty extraction: exit $rc, locale $(cat de.csv)"
merge fresh.csv; [ "$rc" = 2 ] || fail "merge with one argument: exit $rc"
merge none.csv de.csv; [ "$rc" = 2 ] || fail "merge, a missing file: exit $rc"
run env PATH="$WORK/nopy" bash "$S/merge-csv.sh" fresh.csv de.csv
[ "$rc" = 3 ] && cmp -s de.csv before.csv || fail "merge without python3: exit $rc"

# ================================================================ extract.sh
mkdir -p mod/Model mod/etc/adminhtml mod/view/frontend/web/{js,template} mod/Test/Unit shop/var
cat > mod/Model/A.php <<'P'
<?php
$a = __('Don\'t worry'); $b = __("She said %1", $x); $c = __($variable); $d = __('two
    lines'); $e = __('123');
P
echo '<f><label translate="true">A label</label></f>' > mod/etc/adminhtml/system.xml
echo "x = \$t('From JS');" > mod/view/frontend/web/js/a.js
echo "<span data-bind=\"i18n: 'From KO'\"></span>" > mod/view/frontend/web/template/a.html
echo "<?php __('Of a test');" > mod/Test/Unit/ATest.php
WANT='"A label",""
"Don'"'"'t worry",""
"From JS",""
"From KO",""
"She said %1",""
"two lines",""'
run bash "$S/extract.sh" mod
[ "$rc" = 0 ] && [ "$(tr -d '\r' < out)" = "$WANT" ] || fail "extract: exit $rc, $(cat out)"
run bash "$S/extract.sh" mod mod.csv
[ ! -s out ] && [ "$(tr -d '\r' < mod.csv)" = "$WANT" ] || fail "extract to a file: $(cat mod.csv)"

# With the Magento CLI. It prints a message of its own, which is not a phrase.
cat > magento <<'M'
#!/usr/bin/env bash
echo "$*" >> calls
echo 'Dictionary successfully processed.'
# Bare PHP works in the project root, and Magento opens the -o file from there.
[ -z "${STUB_WRITES:-}" ] || printf '%s\n' "$STUB_WRITES" > "$4"
exit "${STUB_EXIT:-0}"
M
chmod +x magento
printf '{"magento_cli": "%s/magento", "runner_kind": "bare", "magento_root": "shop"}' "$WORK" > ctx.json
export CONTEXT_FILE="$WORK/ctx.json"
run env STUB_WRITES='"Of the CLI","Of the CLI"' bash "$S/extract.sh" mod
[ "$rc" = 0 ] && [ "$(cat out)" = '"Of the CLI","Of the CLI"' ] || fail "extract with the CLI: exit $rc, stdout: $(cat out)"
grep -q '^i18n:collect-phrases mod -o shop/var/' calls || fail "extract called: $(cat calls)"
# The CLI fails half way, or writes where the host cannot see it: the scan of the files takes over.
run env STUB_WRITES='"half' STUB_EXIT=1 bash "$S/extract.sh" mod
[ "$(tr -d '\r' < out)" = "$WANT" ] || fail "extract, the CLI failed: $(cat out)"
run bash "$S/extract.sh" mod
[ "$(tr -d '\r' < out)" = "$WANT" ] || fail "extract, no file from the CLI: $(cat out)"
grep -q 'WARN: extract: ' err || fail "extract does not say that the CLI's file is missing"
[ -z "$(ls -A shop/var)" ] || fail "extract left $(ls -A shop/var) in var/"
unset CONTEXT_FILE
run bash "$S/extract.sh"; [ "$rc" = 2 ] || fail "extract without a module: exit $rc"
run bash "$S/extract.sh" none; [ "$rc" = 2 ] || fail "extract, a missing module: exit $rc"
run env PATH="$WORK/nopy" bash "$S/extract.sh" mod new.csv
[ "$rc" = 3 ] && [ ! -e new.csv ] || fail "extract without python3 and CLI: exit $rc"

[ "$FAIL" = 0 ] && echo "PASS: i18n scripts lose no translation and find a broken CSV"
exit "$FAIL"
