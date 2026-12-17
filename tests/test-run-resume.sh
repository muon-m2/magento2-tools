#!/usr/bin/env bash
# An interrupted run can be found and continued: `open` lists it, `resume` says where it stopped, what
# changed on disk, and which approvals still hold. An approval holds only for unchanged content.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }
command -v git >/dev/null 2>&1 || { echo "SKIP: git not found"; exit 77; }

RM="$PWD/skills/context/scripts/run-manifest.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
unset DOCS_ROOT GIT_DIR GIT_WORK_TREE
FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }
has() { printf '%s\n' "$2" | grep -qF -- "$3" || fail "$1: no '$3' in: $2"; }
hasnt() { if printf '%s\n' "$2" | grep -qF -- "$3"; then fail "$1: unexpected '$3' in: $2"; fi; }
rm_() { bash "$RM" "$@"; }
resume() { OUT="$(rm_ resume "$1" 2>&1)"; RC=$?; }
field() { python3 -I -c 'import json,sys; print(eval(sys.argv[2], {"d": json.load(open(sys.argv[1]))}))' ".docs/runs/$1.json" "$2"; }

mkdir "$WORK/shop" && cd "$WORK/shop" || exit 1
git init -q . && git config user.email t@example.test && git config user.name T && git config commit.gpgsign false
git checkout -q -b bugfix/total
echo one > Total.php; git add . && git commit -qm one

# --- nothing to find
OUT="$(rm_ open fix)" || fail "open without a runs directory: not exit 0"
[ -z "$OUT" ] || fail "open without runs printed: $OUT"
[ ! -e .docs ] || fail "open created files"

# --- one interrupted run
mkdir -p .docs/bug-fixes/total
echo rca > .docs/bug-fixes/total/rca.md
id="$(rm_ start fix --target=total)"
rm_ phase "$id" 3 started --name="Root cause" || fail "phase"
rm_ artifact "$id" .docs/bug-fixes/total/rca.md --kind=rca || fail "artifact"
rm_ approval "$id" rca approved --file=.docs/bug-fixes/total/rca.md || fail "approval with --file"
rm_ phase "$id" 4 started --name=Patch --next="write the failing test" || fail "phase --next"
rm_ state "$id" --done=red,green || fail "state --done"
rm_ state "$id" --done=green --next=$'run the\nsuite' || fail "state --next"
[ "$(field "$id" '[d["state"]["phase"], [f["id"] for f in d["state"]["finished"]], d["state"]["next"]]')" = \
  "['4', ['red', 'green'], 'run the suite']" ] || fail "state: $(field "$id" 'd["state"]')"

OUT="$(rm_ open fix)"
has "open" "$OUT" "$id"; has "open" "$OUT" "total"; has "open" "$OUT" "4 started (Patch)"
has "open" "$OUT" "red, green"; has "open" "$OUT" "run the suite"; has "a recent run" "$OUT" "another session"
[ -n "$(rm_ open)" ] || fail "open without a skill lists nothing"
[ -z "$(rm_ open upgrade)" ] || fail "open lists a run of another skill"
[ -z "$(rm_ open fix --target=other)" ] || fail "open ignores --target"

# --- everything as it was
resume "$id"
[ "$RC" -eq 0 ] || fail "resume of an untouched run: exit $RC: $OUT"
has "untouched" "$OUT" "approval: rca: holds"; has "untouched" "$OUT" "code:     unchanged"

# --- the approved text changed: the gate must be asked again, and stays so until a new approval
echo "another fix" > .docs/bug-fixes/total/rca.md
for n in 1 2; do
    resume "$id"
    [ "$RC" -eq 3 ] || fail "changed approval, resume $n: exit $RC"
    has "changed approval $n" "$OUT" "approval: rca: ASK AGAIN"
    has "changed artifact $n" "$OUT" "rca.md: CHANGED"
done
rm .docs/bug-fixes/total/rca.md; resume "$id"; has "missing approval file" "$OUT" "approval: rca: ASK AGAIN"
echo "another fix" > .docs/bug-fixes/total/rca.md
rm_ artifact "$id" .docs/bug-fixes/total/rca.md
rm_ approval "$id" rca approved --file=.docs/bug-fixes/total/rca.md
resume "$id"; [ "$RC" -eq 0 ] || fail "after a new approval: exit $RC: $OUT"
[ "$(field "$id" 'len(d["artifacts"])')" = 1 ] || fail "a recorded again artifact is a second entry"
[ "$(field "$id" 'd["artifacts"][0]["kind"]')" = rca ] || fail "the kind was lost"
[ "$(field "$id" '[r["unchanged"] for r in d["resumes"]]')" = "[True, False, False, False, True]" ] || fail "resumes: $(field "$id" 'd["resumes"]')"

# --- approvals that never hold
for case in "noproof approved" "flag auto --file=Total.php" "no rejected --file=Total.php" "gone approved --file=nothing.md"; do
    # shellcheck disable=SC2086
    rm_ approval "$id" $case 2>/dev/null || fail "approval $case"
done
resume "$id"
for gate in noproof flag no gone; do has "approval $gate" "$OUT" "approval: $gate: ASK AGAIN"; done
has "rca beside them" "$OUT" "approval: rca: holds"
rm_ approval "$id" rca rejected; resume "$id"; has "the last decision counts" "$OUT" "approval: rca: ASK AGAIN"

# --- the code changed
id="$(rm_ start upgrade --target=Acme_A,Acme_B)"
echo two > Total.php; echo new > New.php
resume "$id"; [ "$RC" -eq 3 ] || fail "changed code: exit $RC"
has "changed code" "$OUT" "CHANGED since the last entry"; has "changed code" "$OUT" "Total.php"; has "changed code" "$OUT" "New.php"
resume "$id"; has "a resume does not hide the change from the next one" "$OUT" "Total.php"
rm_ state "$id" --next=x; resume "$id"; [ "$RC" -eq 0 ] || fail "after a new entry: exit $RC: $OUT"
echo three > Total.php; resume "$id"; has "same file, other content" "$OUT" "Total.php"; hasnt "same file, other content" "$OUT" "New.php"
rm_ state "$id" --next=x; git add . && git commit -qm two; resume "$id"; has "a new commit" "$OUT" "commit "
rm_ state "$id" --next=x; git checkout -q -b other; resume "$id"; has "another branch" "$OUT" "branch bugfix/total -> other"
git mv New.php Moved.php; rm_ state "$id" --next=x; resume "$id"; [ "$RC" -eq 0 ] || fail "a renamed file: exit $RC: $OUT"
has "target list" "$(rm_ open upgrade --target=Acme_B)" "$id"
(mkdir "$WORK/nogit" && cd "$WORK/nogit" && i="$(GIT_CEILING_DIRECTORIES="$WORK" rm_ start fix)" &&
    { out="$(GIT_CEILING_DIRECTORIES="$WORK" rm_ resume "$i")"; [ $? -eq 3 ]; } && printf '%s' "$out" | grep -q 'not compared: not a git repository') ||
    fail "without git the code must be reported as not compared"

# --- order, nested runs, finished runs, files of other versions
sleep 1
child="$(rm_ start fix --parent="$id" --target=nested)"
OUT="$(rm_ open)"
[ "$(printf '%s\n' "$OUT" | head -1)" = "$child" ] || fail "not newest first: $OUT"
has "nested run" "$OUT" "part of:  $id"
rm_ finish "$id" aborted --reason="started fresh"
[ -z "$(rm_ open upgrade)" ] || fail "open lists a finished run"
hasnt "a nested run whose parent ended" "$(rm_ open fix)" "$child"
rm_ resume "$id" >/dev/null 2>&1; [ $? -eq 1 ] || fail "a finished run can be resumed"

old=20260101T000000Z-fix-abcdef
python3 -I - "$old" <<'PY'
import json, sys
json.dump({"schemaVersion": "1.0", "runId": sys.argv[1], "parentRunId": None, "skill": "fix", "pluginVersion": "2.4.2",
           "target": "a\x1b[31mred\nline", "startedAt": "2026-01-01T00:00:00Z", "outcome": "running", "phases": [],
           "approvals": [{"gate": "rca", "decision": "approved", "at": "x"}], "subagents": [], "artifacts": [], "skipped": []},
          open(f'.docs/runs/{sys.argv[1]}.json', 'w'))
PY
echo '{broken' > .docs/runs/20260102T000000Z-fix-abcdef.json
echo '[]' > .docs/runs/20260103T000000Z-fix-abcdef.json
OUT="$(rm_ open fix 2>"$WORK/err")"; RC=$?
[ "$RC" -eq 0 ] || fail "open with a broken file: exit $RC"
has "a 1.0 manifest" "$OUT" "$old"; has "a 1.0 manifest" "$OUT" "next:     not recorded"
[ "$(grep -c '^WARN: .*cannot read' "$WORK/err")" -eq 2 ] || fail "broken manifests are not named: $(cat "$WORK/err")"
printf '%s' "$OUT" | LC_ALL=C grep -q $'\x1b' && fail "control characters reach the terminal"
resume "$old"; [ "$RC" -eq 3 ] || fail "resume of a 1.0 manifest: exit $RC: $OUT"
has "1.0 manifest" "$OUT" "approval: rca: ASK AGAIN"; has "1.0 manifest" "$OUT" "2.4.2 ->"
has "1.0 manifest" "$OUT" "not compared: the run recorded no git state"
rm_ state "$old" --done=a || fail "a 1.0 manifest cannot be continued"

# --- a place that cannot be written is one plain line
OUT="$(DOCS_ROOT=/dev/null/x rm_ start fix 2>&1)"; RC=$?
[ "$RC" -eq 1 ] || fail "unwritable: exit $RC"
has "unwritable" "$OUT" "FAIL: run-manifest: cannot create"; hasnt "unwritable" "$OUT" "Traceback"

[ "$FAIL" -eq 0 ] && echo "PASS: interrupted runs are found, checked and continued"
exit "$FAIL"
