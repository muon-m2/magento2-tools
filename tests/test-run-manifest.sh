#!/usr/bin/env bash
# run-manifest.sh: the documented shape, rejected input, and parallel writers losing nothing.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
export DOCS_ROOT="$WORK/docs root"
RM=skills/context/scripts/run-manifest.sh
FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }
refuses() { # refuses <want rc> <label> <args…>
    local want="$1" label="$2" rc; shift 2
    bash "$RM" "$@" >/dev/null 2>"$WORK/err"; rc=$?
    [ "$rc" -eq "$want" ] || fail "$label: exit $rc, expected $want"
    grep -q '^FAIL: ' "$WORK/err" || fail "$label: no FAIL line: $(cat "$WORK/err")"
}

id="$(bash "$RM" start fix --with=context,review --target='Acme_Order "Export"' --mode=agents)" || fail "start failed"
[ -f "$DOCS_ROOT/runs/$id.json" ] || { echo "FAIL: no manifest for '$id'"; exit 1; }
bash "$RM" phase "$id" 1 started --name=Collect || fail "phase started"
bash "$RM" phase "$id" 1 completed || fail "phase completed"
bash "$RM" phase "$id" 6 skipped --reason="not authorized" || fail "phase skipped"
bash "$RM" approval "$id" rca approved || fail "approval"
bash "$RM" artifact "$id" bug-fixes/x/rca.md --kind=rca || fail "artifact"
bash "$RM" artifact "$id" bug-fixes/x/rca.md --kind=rca || fail "repeated artifact"
bash "$RM" skip "$id" phpstan --reason="not installed" || fail "skip"
for n in $(seq 12); do bash "$RM" subagent "$id" explorer --model=sonnet --purpose="n$n" & done; wait

refuses 2 "unknown command"           bogus "$id"
refuses 2 "skipped without a reason"  phase "$id" 7 skipped
refuses 2 "bad phase status"          phase "$id" 7 done
refuses 2 "unknown option"            phase "$id" 7 started --nope=1
refuses 2 "path traversal in run id"  show ../../etc/passwd
refuses 2 "failed without a reason"   finish "$id" failed
refuses 1 "unknown run"               show 20260101T000000Z-fix-abcdef
refuses 1 "unknown skill"             start nope
refuses 2 "start without a skill"     start

echo precious > "$WORK/victim"; rm "$DOCS_ROOT/runs/.lock"; ln -s "$WORK/victim" "$DOCS_ROOT/runs/.lock"
refuses 1 "a symlinked lock file"     phase "$id" 7 started
[ "$(cat "$WORK/victim")" = precious ] || fail "the lock file followed a symlink"
rm "$DOCS_ROOT/runs/.lock"

bash "$RM" finish "$id" completed || fail "finish"
refuses 1 "write after finish"        phase "$id" 8 started

# "completed" closes a phase whose end was not recorded and says so. Another outcome keeps where the run stopped.
phases() { bash "$RM" show "$1" | python3 -I -c 'import json, sys
print(*(f"{p['"'id'"']}:{p['"'status'"']}:{p['"'reason'"']}:{bool(p['"'endedAt'"'])}" for p in json.load(sys.stdin)["phases"]))'; }
for how in completed partial; do
    open_id="$(bash "$RM" start fix)"
    bash "$RM" phase "$open_id" 1 started; bash "$RM" phase "$open_id" 1 completed
    bash "$RM" phase "$open_id" 2 skipped --reason=none; bash "$RM" phase "$open_id" 3 started
    bash "$RM" finish "$open_id" "$how" --reason=x
    case "$how" in completed) last="completed:closed by finish:True" ;; *) last="started:None:False" ;; esac
    [ "$(phases "$open_id")" = "1:completed:None:True 2:skipped:none:True 3:$last" ] || fail "finish $how: $(phases "$open_id")"
done

DOC="$DOCS_ROOT/runs/$id.json" ID="$id" python3 - <<'PY' || FAIL=1
import json, os, re, sys
d = json.load(open(os.environ['DOC'])); bad = []
def check(ok, what):
    if not ok: bad.append(what)
ver = lambda s: re.search(r'^version:\s*(\S+)', open(f'skills/{s}/SKILL.md').read(), re.M).group(1)
check(d['runId'] == os.environ['ID'], 'runId')
check(d['skillVersions'] == [f'{s}@{ver(s)}' for s in ('fix', 'context', 'review')], f"skillVersions {d['skillVersions']}")
check(d['pluginVersion'] == json.load(open('.claude-plugin/plugin.json'))['version'], 'pluginVersion')
check(d['target'] == 'Acme_Order "Export"', f"target {d['target']}")
check([(p['id'], p['name'], p['status']) for p in d['phases']] ==
      [('1', 'Collect', 'completed'), ('6', None, 'skipped')], f"phases {d['phases']}")
check(d['phases'][0]['startedAt'] and d['phases'][0]['endedAt'], 'phase 1 times')
check(d['phases'][1]['reason'] == 'not authorized', 'skip reason')
check([a['decision'] for a in d['approvals']] == ['approved'], 'approvals')
check(len(d['artifacts']) == 1, 'a repeated artifact must be recorded once')
check(sorted(s['purpose'] for s in d['subagents']) == sorted(f'n{n}' for n in range(1, 13)),
      f"parallel writers lost entries: {len(d['subagents'])} of 12")
check(d['outcome'] == 'completed' and isinstance(d['durationSeconds'], int) and d['durationSeconds'] >= 0, 'outcome')

# Every field is in the reference, and the reference names no field that is not written.
ref = open('skills/context/references/run-manifest.md').read()
table = ref.split('## Fields', 1)[1].split('\n## ', 1)[0]
documented = set(re.findall(r'^\| `([A-Za-z]+)', table, re.M))
check(documented == set(d), f'reference vs manifest: {sorted(documented ^ set(d))}')
for b in bad: print('FAIL:', b)
sys.exit(bool(bad))
PY
[ -z "$(find "$DOCS_ROOT/runs" -name '*.tmp.*')" ] || fail "temporary files left behind"

[ "$FAIL" -eq 0 ] && echo "PASS: run-manifest.sh"
exit "$FAIL"
