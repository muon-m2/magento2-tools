#!/usr/bin/env bash
# test-run-tracker-hook.sh — hooks/run-tracker.sh: records subagent dispatches in the open run's
# manifest, and points back to the skill after a compaction. Silent and exit 0 in every other case.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$PWD"

command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not available"; exit 77; }

HOOK="$ROOT/hooks/run-tracker.sh"
RM="$ROOT/skills/context/scripts/run-manifest.sh"
[ -f "$HOOK" ] || { echo "FAIL: $HOOK missing"; exit 1; }

FAIL=0
ok() { printf '  ok   %s\n' "$1"; }
bad() { printf '  FAIL %s\n' "$1"; FAIL=1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
P="$tmp/pro ject"; mkdir -p "$P"
export CLAUDE_PLUGIN_ROOT="$ROOT" CLAUDE_PROJECT_DIR="$P"
unset DOCS_ROOT

start() { DOCS_ROOT="$P/${ROOT_DIR:-.docs}" bash "$RM" start "$@"; }
manifest() { DOCS_ROOT="$P/${ROOT_DIR:-.docs}" bash "$RM" "$@"; }

# transcript <file> <command> [<tool result>] …  — pairs of Bash calls and their output.
transcript() {
    python3 -I - "$@" <<'PY'
import json, sys
with open(sys.argv[1], 'w') as fh:
    fh.write('not json run-manifest.sh\n')
    for n, (command, result) in enumerate(zip(sys.argv[2::2], sys.argv[3::2])):
        fh.write(json.dumps({'type': 'assistant', 'message': {'content': [
            {'type': 'tool_use', 'id': f'toolu_{n}', 'name': 'Bash', 'input': {'command': command}}]}}) + '\n')
        fh.write(json.dumps({'type': 'user', 'message': {'content': [
            {'type': 'tool_result', 'tool_use_id': f'toolu_{n}', 'content': result}]}}) + '\n')
PY
}
agent_payload() { # transcript type model description
    python3 -I -c '
import json, sys
t, kind, model, text = sys.argv[1:]
print(json.dumps({"hook_event_name": "PostToolUse", "tool_name": "Agent", "transcript_path": t,
  "tool_input": {"subagent_type": kind, "description": text, "prompt": "SECRET-PROMPT"},
  "tool_response": {"status": "async_launched", "agentId": "a1", "resolvedModel": model}}))' "$@"
}
compact_payload() { # transcript [source]
    python3 -I -c '
import json, sys
print(json.dumps({"hook_event_name": "SessionStart", "source": sys.argv[2], "transcript_path": sys.argv[1]}))' "$1" "${2:-compact}"
}
fire() { printf '%s' "$1" | bash "$HOOK" 2>&1; }
silent() { # description payload
    local out rc=0
    out="$(fire "$2")" || rc=$?
    if [ "$rc" = 0 ] && [ -z "$out" ]; then ok "$1"; else bad "$1 — exit $rc, output: $out"; fi
}
count() { manifest show "$1" | python3 -I -c 'import json,sys; print(len(json.load(sys.stdin)["subagents"]))'; }
note() { fire "$1" | python3 -I -c '
import json, sys
out = json.load(sys.stdin)["hookSpecificOutput"]
assert out["hookEventName"] == "SessionStart"
print(out["additionalContext"])'; }
has() { case "$2" in *"$3"*) ok "$1" ;; *) bad "$1 — not found: $3" ;; esac; }
hasnt() { case "$2" in *"$3"*) bad "$1 — found: $3" ;; *) ok "$1" ;; esac; }

RUN="$(start fix --target=Acme_Checkout)"
T="$tmp/t.jsonl"
transcript "$T" 'RUN="$(DOCS_ROOT=.docs bash /x/run-manifest.sh start fix)"; echo "$RUN"' "$RUN"

echo "recording dispatches"
silent "a dispatch prints nothing" "$(agent_payload "$T" magento2-tools:reviewer claude-sonnet-5-5 $'review\x1b[31m security')"
doc="$(manifest show "$RUN")"
has "type recorded" "$doc" '"type": "magento2-tools:reviewer"'
has "model recorded" "$doc" '"model": "claude-sonnet-5-5"'
has "description without control characters" "$doc" '"purpose": "review[31m security"'
hasnt "the prompt is never recorded" "$doc" SECRET-PROMPT
for n in 1 2 3 4 5 6 7 8; do fire "$(agent_payload "$T" Explore "m$n" "job $n")" >/dev/null & done; wait
[ "$(count "$RUN")" = 9 ] && ok "8 parallel dispatches, none lost" || bad "parallel dispatches: $(count "$RUN") of 9"

child="$(start review --parent="$RUN")"
transcript "$tmp/nested.jsonl" 'run-manifest.sh start fix' "$RUN" 'run-manifest.sh start review' "$child"
fire "$(agent_payload "$tmp/nested.jsonl" Explore m nested)"
[ "$(count "$child")" = 1 ] && [ "$(count "$RUN")" = 9 ] && ok "a nested run gets its own dispatches" || bad "nested run"
manifest finish "$child" completed
fire "$(agent_payload "$tmp/nested.jsonl" Explore m outer)"
[ "$(count "$RUN")" = 10 ] && ok "after the nested run ends, back to the outer run" || bad "outer run after nested"

echo "after a compaction"
manifest phase "$RUN" 2 completed --name=Reproduce
manifest phase "$RUN" 3 started --name="Root cause"
manifest approval "$RUN" rca approved
text="$(note "$(compact_payload "$T")")"
has "names the run" "$text" "$RUN"
has "names the phase" "$text" 'phase 3 (Root cause), started'
has "names the target" "$text" Acme_Checkout
has "names the skill file" "$text" "$ROOT/skills/fix/SKILL.md"
has "lists the approval" "$text" 'rca: approved'
has "is not an approval itself" "$text" 'approves nothing'
hasnt "no state in the manifest, none in the note" "$text" 'Next step'
python3 -I - "$P/.docs/runs/$RUN.json" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
doc['state'] = {'phase': '3', 'finished': [{'id': 'test', 'at': None}], 'next': 'write\nthe patch'}
doc['approvals'].append({'gate': 'rca', 'decision': 'rejected', 'at': None})
json.dump(doc, open(sys.argv[1], 'w'))
PY
text="$(note "$(compact_payload "$T")")"
has "finished work, when recorded" "$text" 'Finished: test.'
has "the next step, on one line" "$text" 'Next step: "write the patch"'
has "the last answer of a gate" "$text" 'Approvals recorded: rca: rejected.'
silent "an ordinary start" "$(compact_payload "$T" startup)"
silent "a resumed session" "$(compact_payload "$T" resume)"

has "an approval counts only with the user's answer" "$text" "user's answer in this conversation"
mv "$P/.docs/runs/$RUN.json" "$tmp/elsewhere.json"; ln -s "$tmp/elsewhere.json" "$P/.docs/runs/$RUN.json"
silent "a linked manifest is not read" "$(compact_payload "$T")"
rm "$P/.docs/runs/$RUN.json"; mv "$tmp/elsewhere.json" "$P/.docs/runs/$RUN.json"

echo "where the manifest is"
ROOT_DIR="custom docs"
other="$(start upgrade)"
transcript "$tmp/root.jsonl" "DOCS_ROOT='custom docs' bash run-manifest.sh phase $other 1 started" ''
has "a custom output root from the command" "$(note "$(compact_payload "$tmp/root.jsonl")")" "$other"
ROOT_DIR=.docs

echo "nothing to do: silent"
transcript "$tmp/none.jsonl" 'ls' "$RUN"
silent "a conversation without a run (compaction)" "$(compact_payload "$tmp/none.jsonl")"
before="$(count "$RUN")"
silent "a conversation without a run (dispatch)" "$(agent_payload "$tmp/none.jsonl" Explore m x)"
transcript "$tmp/show.jsonl" "run-manifest.sh show $RUN" "$RUN" 'run-manifest.sh open fix' "$RUN"
silent "a run that was only looked at (compaction)" "$(compact_payload "$tmp/show.jsonl")"
silent "a run that was only looked at (dispatch)" "$(agent_payload "$tmp/show.jsonl" Explore m x)"
[ "$(count "$RUN")" = "$before" ] && ok "and nothing was recorded" || bad "recorded for a foreign conversation"
silent "no transcript" "$(compact_payload "$tmp/absent.jsonl")"
silent "bad JSON" '{"hook_event_name": "SessionStart", "source": "compact"'
silent "a JSON list" '["SessionStart", "compact"]'
silent "empty input" ''
gone="20260101T000000Z-fix-abcdef"
transcript "$tmp/gone.jsonl" "run-manifest.sh phase $gone 1 started" ''
silent "the manifest was deleted" "$(compact_payload "$tmp/gone.jsonl")"
echo '{"outcome": "running", "phases": 7' > "$P/.docs/runs/$gone.json"
silent "a broken manifest" "$(compact_payload "$tmp/gone.jsonl")"
echo '{"outcome": "running", "skill": "../../etc", "phases": 7, "approvals": "x", "state": []}' > "$P/.docs/runs/$gone.json"
silent "a manifest that names no real skill" "$(compact_payload "$tmp/gone.jsonl")"
mkdir -p "$tmp/nopy"; ln -s "$(command -v bash)" "$(command -v cat)" "$tmp/nopy/"
out="$(compact_payload "$T" | PATH="$tmp/nopy" bash "$HOOK" 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] && ok "no python3" || bad "no python3 — exit $rc, output: $out"
manifest finish "$RUN" completed
silent "a finished run" "$(compact_payload "$T")"

echo "speed"
python3 -I - "$tmp/big.jsonl" "$T" <<'PY'
import json, sys
row = json.dumps({'type': 'user', 'message': {'content': 'x' * 4000}}) + '\n'
with open(sys.argv[1], 'w') as fh:
    fh.write(open(sys.argv[2]).read())
    for _ in range(12000):
        fh.write(row)
PY
began="$(python3 -I -c 'import time; print(time.time())')"
fire "$(compact_payload "$tmp/big.jsonl")" >/dev/null
python3 -I -c 'import sys, time; t = time.time() - float(sys.argv[1]); print(f"  48 MB transcript: {t:.2f}s"); sys.exit(t > 3)' "$began" \
    && ok "a large transcript stays fast" || bad "too slow"

echo "wiring"
python3 -I - hooks/hooks.json <<'PY' && ok "hooks.json runs it for Agent calls and compactions only" || bad "hooks.json wiring"
import json, sys
hooks = json.load(open(sys.argv[1]))['hooks']
found = {(event, group.get('matcher')) for event, groups in hooks.items() for group in groups
         for hook in group['hooks'] if 'run-tracker.sh' in hook['command']}
sys.exit(found != {('PostToolUse', 'Agent'), ('SessionStart', 'compact')})
PY
exit "$FAIL"
