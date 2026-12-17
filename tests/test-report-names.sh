#!/usr/bin/env bash
# A report never replaces an earlier one, and consumers find the right one among several.
#
# The emitters built {Vendor}_{Module}-{kind}-{date}, so the second run of a day replaced the first:
# after audit, fixes and a second audit, the baseline for `audit --compare` was gone.
# The rule is in skills/context/references/artifact-layout.md, "Several runs on one day".
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

ROOT="$PWD"
CTX="$ROOT/skills/context/scripts"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 1
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
DAY="$(date -u +%Y-%m-%d)"

# finding <title> — one confirmed finding as an array
finding() {
    printf '[{"id":"x-1","severity":"high","category":"security","title":"%s","confidence":"confirmed",' "$1"
    printf '"evidence":[{"file":"a.php","line":1,"snippet":"%s"}],"recommendation":"r","verification":"v"}]' "$1"
}
finding one > one.json
finding two > two.json

# emit <findings.json> <dir> [VAR=value…]
emit() {
    local findings="$1" dir="$2"; shift 2
    env FINDINGS_FILE="$findings" TARGET_MODULE=Acme_Foo TARGET_PATH=p OUTPUT_DIR="$dir" SKILL_NAME=review \
        SKILL_VERSION=0 OUTPUT_KIND=review BASENAME_KIND=review "$@" bash "$CTX/emit-findings.sh"
}
names() { (cd "$1" && find . -type f | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' '); }

# --- a second run gets the next name, the first stays as it was ---
B="Acme_Foo-review-$DAY"
emit one.json r > /dev/null 2>&1
cp "r/$B.json" first.json 2>/dev/null
emit two.json r > out.json 2> err.txt
cmp -s first.json "r/$B.json" || fail "the second run changed the first report"
[ "$(names r)" = "$B-2.json $B-2.sarif $B.json $B.sarif " ] || fail "after two runs: $(names r)"
grep -q "wrote r/$B-2.json" err.txt || fail "the emitter does not print the path it wrote"
cmp -s out.json "r/$B-2.json" || fail "stdout is not the second document"
emit one.json r > /dev/null 2>&1
[ -f "r/$B-3.json" ] && [ -f "r/$B-3.sarif" ] || fail "the third run did not get -3"

# --- any file of an earlier run takes the name, also with a name the caller gives ---
for ext in md html sarif; do
    mkdir -p "x-$ext"; echo old > "x-$ext/doc.$ext"
    emit one.json "x-$ext" OUTPUT_BASENAME=doc > /dev/null 2>&1
    [ "$(cat "x-$ext/doc.$ext")" = old ] && [ -s "x-$ext/doc-2.json" ] && [ ! -e "x-$ext/doc.json" ] \
        || fail "an existing doc.$ext: $(names "x-$ext")"
done

# --- emit-json.sh and the upgrade emitter follow the same rule ---
for _ in 1 2; do
    FINDINGS_FILE=one.json TARGET_MODULE=Acme_Foo TARGET_PATH=p SKILL_VERSION=0 OUTPUT_DIR=j \
        bash "$CTX/emit-json.sh" > /dev/null 2>&1
    FINDINGS_FILE=one.json TARGET_MODULE=Acme_Foo TARGET_PATH=p OUTPUT_DIR=u OUTPUT_BASENAME=up \
        bash "$ROOT/skills/upgrade/scripts/emit-report.sh" > /dev/null 2>&1
done
[ "$(names j)" = "$B-2.json $B.json " ] || fail "emit-json.sh twice: $(names j)"
[ "$(names u)" = "up-2.json up-2.sarif up.json up.sarif " ] || fail "emit-report.sh twice: $(names u)"

# --- a run that fails leaves no file behind and takes no name ---
mkdir f
echo '{}' > bad.json
emit bad.json f > /dev/null 2>&1; rc=$?
[ "$rc" = 4 ] || fail "invalid findings: exit $rc, expected 4"
[ -z "$(names f)" ] || fail "a failed run left: $(names f)"

# --- runs at the same moment ---
for _ in 1 2 3 4 5 6 7 8; do emit one.json c > /dev/null 2>&1 & done
wait
[ "$(find c -name '*.json' -size +0 | wc -l)" = 8 ] && [ "$(find c -name '*.sarif' -size +0 | wc -l)" = 8 ] \
    || fail "8 runs at once: $(names c)"

# --- audit, fix, audit again, compare: the baseline is still there ---
audit() { # audit <dimension.json> → path of the report
    INPUT_JSONS="$1" TARGET_MODULE=Acme_Foo TARGET_PATH=p DOCS_ROOT=.docs \
        bash "$ROOT/skills/audit/scripts/consolidate.sh" 2>&1 > /dev/null | sed -n 's/.*wrote //p'
}
echo '[]' > none.json
emit none.json clean > /dev/null 2>&1
BASE="$(audit "r/$B.json")"
NOW="$(audit "clean/$B.json")"
[ "$BASE" != "$NOW" ] || fail "both audits are in $BASE"
BASELINE_JSON="$BASE" CURRENT_JSON="$NOW" TARGET_MODULE=Acme_Foo TARGET_PATH=p OUTPUT_DIR=cmp \
    bash "$ROOT/skills/audit/scripts/compare-findings.sh" 2>/dev/null > closure.json
python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1]))["closure"]; sys.exit(len(d["closed"]) != 1)' closure.json \
    || fail "the closure diff does not see the fixed finding as closed"

# --- which report is the newest ---
# doc <path> <skill> <kind> <module> <runAt> <title> [scope]
doc() {
    mkdir -p "$(dirname "$1")"
    printf '{"schemaVersion":"1.1","skill":"%s","outputKind":"%s","mode":"full","runAt":"%s",' "$2" "$3" "$5" > "$1"
    printf '"target":{"module":"%s","path":"p","scope":"%s"},"findings":%s}' "$4" "${7:-module}" "$(finding "$6")" >> "$1"
}
D=2026-07-03
for n in 10 2; do doc "t/audits/Acme_Foo-audit-$D-$n.json" audit audit Acme_Foo "${D}T10:00:00Z" "run$n"; done
doc "t/audits/Acme_Foo-audit-$D.json" audit audit Acme_Foo "${D}T10:00:00Z" run1
doc "t/audits/Acme_Bar-audit-2026-07-04.json" audit audit Acme_Bar 2026-07-04T10:00:00Z other
doc "t/audits/audit-site-2026-07-05.json" audit audit site 2026-07-05T10:00:00Z site site
doc "t/audits/Acme_Foo-closure-2026-07-06.json" audit closure Acme_Foo 2026-07-06T10:00:00Z closure
: > "t/audits/Acme_Foo-audit-2026-07-07.json"     # claimed by a run that has not finished

titles() { python3 -I -c 'import json,sys; print(" ".join(sorted(f["title"] for f in json.load(sys.stdin)["findings"])))' 2>/dev/null; }
plan() { # plan [VAR=value…] → titles in the plan
    env TARGET_MODULE=Acme_Foo TARGET_PATH=p DOCS_ROOT=t OUTPUT_DIR="$WORK/plans" "$@" \
        bash "$ROOT/skills/triage/scripts/build-plan.sh" 2>/dev/null | titles
}
got="$(plan)"; [ "$got" = run10 ] || fail "triage default input: '$got', expected run10"
got="$(plan SCOPE=site)"; [ "$got" = site ] || fail "triage default input, site scope: '$got'"
rc=0
TARGET_MODULE=Acme_None TARGET_PATH=p DOCS_ROOT=t bash "$ROOT/skills/triage/scripts/build-plan.sh" \
    > /dev/null 2>&1 || rc=$?
[ "$rc" = 3 ] || fail "triage for a module without an audit: exit $rc, expected 3"

# --- a directory: the newest report of each kind, not every run of the day ---
doc "dir/Acme_Foo-security-$D.json"   security security Acme_Foo "${D}T10:00:00Z" fixed
echo '{"runs":[]}' > "dir/Acme_Foo-security-$D.sarif"
doc "dir/Acme_Foo-security-$D-2.json" security security Acme_Foo "${D}T11:00:00Z" open
doc "dir/Acme_Foo-perf-$D.json" perf-audit performance Acme_Foo "${D}T09:00:00Z" slow
doc "dir/Acme_Foo-closure-$D.json" audit closure Acme_Foo "${D}T12:00:00Z" closure
got="$(plan INPUT_JSON=dir)"; [ "$got" = "open slow" ] || fail "triage of a directory: '$got'"
got="$(INPUT_DIR=dir TARGET_MODULE=Acme_Foo TARGET_PATH=p OUTPUT_DIR=cons \
    bash "$ROOT/skills/audit/scripts/consolidate.sh" 2>/dev/null | titles)"
[ "$got" = "open slow" ] || fail "consolidate of a directory: '$got'"

[ "$FAIL" = 0 ] || exit 1
echo "PASS: reports keep their names, and the newest one is found"
