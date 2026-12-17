#!/usr/bin/env bash
# An interrupted run can be found and continued: `open` lists it, `resume` says where it stopped, what
# changed on disk, and which approvals the user could confirm by continuing. The manifest is never the approval.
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
has() { grep -qF -- "$3" <<< "$2" || fail "$1: no '$3' in: $2"; }
hasnt() { if grep -qF -- "$3" <<< "$2"; then fail "$1: unexpected '$3' in: $2"; fi; }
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
has "untouched" "$OUT" "approval: rca: Continue confirms it"; has "untouched" "$OUT" "code:     unchanged"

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
has "rca beside them" "$OUT" "approval: rca: Continue confirms it"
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
    { out="$(GIT_CEILING_DIRECTORIES="$WORK" rm_ resume "$i")"; [ $? -eq 3 ]; } && grep -q 'not compared: not a git repository' <<< "$out") ||
    fail "without git the code must be reported as not compared"

# --- what cannot be hashed is never "unchanged"
git add . && git commit -qm three
mkdir -p nested dir && git -C nested init -q . && echo a > dir/f
git -C nested -c user.email=t@example.test -c user.name=T -c commit.gpgsign=false commit -q --allow-empty -m n || fail "no commit in the nested repository"
ln -s dir dirlink; mkdir "$WORK/outside"; echo secret > "$WORK/outside/file"; ln -s "$WORK/outside/file" outlink
mkfifo pipe; git rm -q Total.php
id2="$(rm_ start upgrade --target=Acme_U)"
resume "$id2"; [ "$RC" -eq 3 ] || fail "unhashable paths: exit $RC: $OUT"
for p in nested dirlink outlink; do grep -qF "$p" <<< "$(grep 'code:     not compared' <<< "$OUT")" || fail "$p is not reported as not compared: $OUT"; done
hasnt "a deleted file is known to be gone" "$(printf '%s\n' "$OUT" | grep 'not compared')" "Total.php"
[ "$(field "$id2" 'd["code"]["uncommitted"]["Total.php"]')" = absent ] || fail "a deleted file has no marker of its own"
echo back > Total.php; resume "$id2"; grep -q Total.php <<< "$(grep 'CHANGED since' <<< "$OUT")" || fail "a deleted file that came back: $OUT"
rm_ finish "$id2" aborted --reason=test
rm -rf nested dir dirlink outlink pipe; git checkout -q HEAD -- Total.php
id2="$(rm_ start fix --target=links)"
mkfifo .docs/pipe; ln -s "$WORK/outside/file" .docs/out.md
python3 -I - "$RM" "$id2" <<'PY' || fail "a pipe blocks the script"
import subprocess, sys
for p in ('.docs/pipe', '.docs/out.md'):
    subprocess.run(['bash', sys.argv[1], 'artifact', sys.argv[2], p], timeout=20, check=True)
PY
[ "$(field "$id2" '[a["sha256"] for a in d["artifacts"]]')" = "[None, None]" ] || fail "a link out of the project was followed"
rm_ approval "$id2" rca approved --file=.docs/out.md 2>/dev/null
resume "$id2"; has "approval of a link out of the project" "$OUT" "approval: rca: ASK AGAIN"
rm .docs/pipe .docs/out.md; rm_ finish "$id2" aborted --reason=test
mkfifo .docs/runs/20260104T000000Z-fix-abcdef.json; ln -s "$WORK/outside/file" .docs/runs/20260105T000000Z-fix-abcdef.json
python3 -I - "$RM" <<'PY' || fail "open blocks on a pipe, or follows a link"
import subprocess, sys
r = subprocess.run(['bash', sys.argv[1], 'open'], timeout=20, capture_output=True, text=True)
sys.exit(r.returncode != 0 or r.stderr.count('cannot read') != 2)
PY
rm .docs/runs/2026010[45]*

# --- the manifest is not the approval: `open` names what Continue would confirm, with date and file
echo ok > .docs/rca.md
id3="$(rm_ start fix --target=trust)"; rm_ approval "$id3" rca approved --file=.docs/rca.md
OUT="$(rm_ open fix --target=trust)"
has "open names the gate" "$OUT" "approval: rca: Continue confirms it"; has "open names the file" "$OUT" ".docs/rca.md"
has "open names the date" "$OUT" "$(field "$id3" 'd["approvals"][0]["at"]')"
for gate in deploy push plan; do rm_ approval "$id3" "$gate" approved --file=.docs/rca.md; done
d="$(rm_ start deploy --target=trust)"; rm_ approval "$d" plan approved --file=.docs/rca.md
resume "$id3"; for gate in deploy push plan; do has "fix: gate $gate" "$OUT" "approval: $gate: ASK AGAIN"; done
resume "$d"; has "a deploy approval" "$OUT" "approval: plan: ASK AGAIN"
rm_ finish "$d" aborted --reason=test
git add -f ".docs/runs/$id3.json"
for OUT in "$(rm_ open fix --target=trust)" "$(rm_ resume "$id3")"; do
    has "a manifest tracked by git" "$OUT" "approval: rca: ASK AGAIN"; hasnt "a manifest tracked by git" "$OUT" "Continue confirms"
done
git rm -q -f --cached ".docs/runs/$id3.json"
OUT="$(rm_ open fix --target=trust)"; has "no longer tracked" "$OUT" "Continue confirms"
python3 -I - "$(dirname "$RM")/lib/run_manifest.py" ".docs/runs/$id3.json" <<'PY' || fail "a manifest of another user is trusted"
import os, runpy, sys
script, path = sys.argv[1:]
os.getuid = lambda: 12345
os.environ.update(DOCS_ROOT='.docs', M2_PLUGIN_VERSION='x')
sys.argv = [script, 'open', 'fix', '--target=trust']
import contextlib, io
out = io.StringIO()
with contextlib.redirect_stdout(out):
    try: runpy.run_path(script, run_name='__main__')
    except SystemExit: pass
sys.exit('ASK AGAIN' not in out.getvalue() or 'Continue confirms' in out.getvalue())
PY
rm_ finish "$id3" aborted --reason=test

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
LC_ALL=C grep -q $'\x1b' <<< "$OUT" && fail "control characters reach the terminal"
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
