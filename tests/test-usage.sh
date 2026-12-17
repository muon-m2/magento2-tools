#!/usr/bin/env bash
# usage.sh takes the right session and says which one, and its output never holds text of the conversation.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

USAGE="$PWD/scripts/usage.sh"
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

mkdir -p "$WORK/shop.dir/src"
export CLAUDE_CONFIG_DIR="$WORK/claude"
P="$CLAUDE_CONFIG_DIR/projects/$(printf '%s' "$WORK/shop.dir" | sed 's/[^A-Za-z0-9]/-/g')"
mkdir -p "$P" "$CLAUDE_CONFIG_DIR/projects/-other"
OLD=aaaa1111-0000-4000-8000-000000000001 NEW=aaaa2222-0000-4000-8000-000000000002 FAR=bbbb3333-0000-4000-8000-000000000003
python3 -I - "$WORK/shop.dir" "$P/$OLD.jsonl" "$P/$NEW.jsonl" "$CLAUDE_CONFIG_DIR/projects/-other/$FAR.jsonl" <<'PY'
import json, os, sys
cwd, *files = sys.argv[1:]
n = 0
def asst(ctx, *uses):
    global n; n += 1
    return {"type": "assistant", "cwd": cwd, "timestamp": "2026-12-16T10:00:00Z", "message": {
        "id": f"m{n}", "model": "model-x", "usage": {"input_tokens": ctx, "output_tokens": 1},
        "content": [{"type": "text", "text": "SECRET answer"}] + [
            {"type": "tool_use", "id": i, "name": t, "input": v} for i, t, v in uses]}}
def user(content): return {"type": "user", "timestamp": "2026-12-16T10:00:00Z", "message": {"content": content}}
def result(i, size): return {"type": "tool_result", "tool_use_id": i, "content": "SECRET" + "x" * (size - 6)}
rows = [
    user("SECRET prompt about <command-name>/fake:cmd</command-name>"), asst(1000),
    user("<command-message>x</command-message>\n<command-name>/magento2-tools:bugfix</command-name>\n<command-args>SECRET</command-args>"),
    asst(5000, ("r1", "Read", {"file_path": cwd + "/app/Big.php"}), ("r2", "Read", {"file_path": "/x/e\x1b[2Jvil\nname.php"}),
         ("b1", "Bash", {"command": "curl -H 'Authorization: SECRET' https://example.com"})),
    user([result("r1", 8000), result("r2", 400), result("b1", 40)]),
    user("<command-name>/model</command-name>"), asst(2000),
]
for i, f in enumerate(files):
    with open(f, "w") as fh: fh.writelines(json.dumps(r) + "\n" for r in rows)
    os.utime(f, (1700000000 + i, 1700000000 + i))
PY
run() { # run <label> <exit code> <text> [VAR=value] <argument…> — from a folder below the project
    local label="$1" code="$2" text="$3" rc id=""; shift 3
    case "${1:-}" in ID=*) id="${1#ID=}"; shift ;; esac
    (cd "$WORK/shop.dir/src" && CLAUDE_CODE_SESSION_ID="$id" bash "$USAGE" "$@") >"$WORK/out" 2>"$WORK/err"; rc=$?
    [ "$rc" = "$code" ] || fail "$label: exit $rc, expected $code: $(cat "$WORK/err")"
    cat "$WORK/out" "$WORK/err" | grep -F -- "$text" >/dev/null || fail "$label: no '$text' in: $(cat "$WORK/out" "$WORK/err")"
}

run "the current session" 0 "session $OLD, the current session" ID="$OLD"
for text in 'magento2-tools:bugfix' 'app/Big.php' 'curl'; do
    grep -qF "$text" "$WORK/out" || fail "the report lacks $text: $(cat "$WORK/out")"
done
grep -qE '^ +app/Big\.php +1 +2\.0k$' "$WORK/out" || fail "largest read: $(grep Big "$WORK/out")"
grep -qE 'magento2-tools:bugfix +2 ' "$WORK/out" || fail "/model must not end the command: $(grep bugfix "$WORK/out")"
grep -q 'fake:cmd' "$WORK/out" && fail "a command name inside a prompt was taken for a command"
for args in '' --json; do
    # shellcheck disable=SC2086
    run "no content $args" 0 bugfix ID="$OLD" $args
    grep -qE 'SECRET|Authorization|example\.com' "$WORK/out" "$WORK/err" && fail "conversation text is printed with '$args'"
    grep -q "$(printf '\033')" "$WORK/out" && fail "a control character is printed with '$args'"
done
run "session not known" 0 "session $NEW, a guess" --top=1
run "an id without a transcript" 0 "session $NEW, a guess" ID=ffff9999-0000
run "start of an id, another project" 0 "session $FAR, named by --session" --session=bbbb
run "a file" 0 "session $OLD, named" --session="$P/$OLD.jsonl"
run "an ambiguous id" 1 '2 sessions start with aaaa' --session=aaaa
run "an unknown id" 1 'no session cccc' --session=cccc
run "a pattern" 2 '--session takes' --session='../*'
run "an unknown flag" 2 'unknown argument' --all
run "list" 0 "$OLD" ID="$OLD" --list
[ "$(wc -l < "$WORK/out" | tr -d ' ')" = 2 ] && grep -q "^$OLD .*(current)" "$WORK/out" || fail "list: $(cat "$WORK/out")"
rm -rf "$CLAUDE_CONFIG_DIR"
run "no transcripts" 1 'no session of this project'

[ "$FAIL" -eq 0 ] && echo "PASS: usage names its session and prints names, sizes and counts only"
exit "$FAIL"
