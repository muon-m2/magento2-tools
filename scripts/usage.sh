#!/usr/bin/env bash
# usage.sh — what used the tokens of a Claude Code session: by skill, by subagent type, by file read.
#
# Finds the transcript of the session and passes it to token-report.py. Prints names, sizes and counts,
# never text from the conversation. Read-only, and nothing leaves the machine.
#
# Usage: usage.sh [--session=<id | start of an id | transcript.jsonl>] [--since=<ISO 8601 time>] [--top=<n>]
#                 [--json]
#        usage.sh --list          the newest sessions of this project: id, last change, size
#
# Inputs (env vars):
#   CLAUDE_CODE_SESSION_ID  set by Claude Code in the Bash tool; the session when --session is missing
#   CLAUDE_CONFIG_DIR       default: ~/.claude. Transcripts are in projects/<project>/<session id>.jsonl
#
# Without --session and without that variable it takes the newest transcript of the project in the
# current directory. Another open session of the project can be newer, so the first line on stderr always
# says which session was taken and why.
#
# Exits: 0 ok; 1 no transcript found, or it is not readable; 2 usage or environment error.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../skills/context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../skills/context/scripts/lib/common.sh"
m2_handle_help "$@"

command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 required"

SESSION="" LIST=0 TOP="" REPORT_ARGS=()
for arg in "$@"; do
    case "$arg" in
        --session=*) SESSION="${arg#*=}" ;;
        --since=*)   REPORT_ARGS+=("--since=${arg#*=}") ;;
        --top=*)     TOP="${arg#*=}"
                     case "$TOP" in ''|*[!0-9]*) m2_usage_error "--top must be a number" ;; esac
                     REPORT_ARGS+=("--top=${TOP}") ;;
        --json)      REPORT_ARGS+=(--json) ;;
        --list)      LIST=1 ;;
        *)           m2_usage_error "unknown argument '$arg'" ;;
    esac
done

TRANSCRIPT="$(python3 -I - "${CLAUDE_CONFIG_DIR:-${HOME}/.claude}/projects" "$SESSION" \
    "${CLAUDE_CODE_SESSION_ID:-}" "$LIST" "$PWD" "$(pwd -P)" <<'PY'
import glob
import os
import re
import sys
from datetime import datetime, timezone

projects, named, current, listing, *places = sys.argv[1:]


def stop(message, code=1):
    print(f'FAIL: usage: {message}', file=sys.stderr)
    sys.exit(code)


def newest_first(folder):
    paths = [p for p in glob.glob(os.path.join(glob.escape(folder), '*.jsonl')) if os.path.isfile(p)]
    return sorted(paths, key=os.path.getmtime, reverse=True)


def session_id(path):
    return os.path.basename(path)[:-len('.jsonl')]


def project_sessions():
    """The sessions of the project around the current directory, newest first.

    Claude Code names the folder after the directory the session started in, with every character that is
    no letter or digit as "-". A session usually starts in a directory above this one.
    """
    for place in places:
        while True:
            found = newest_first(os.path.join(projects, re.sub(r'[^A-Za-z0-9]', '-', place)))
            if found:
                return found
            parent = os.path.dirname(place)
            if parent == place:
                break
            place = parent
    return []


def by_id(text):
    if not re.fullmatch(r'[A-Za-z0-9-]{4,}', text):
        stop('--session takes a session id, the start of one (4 characters or more), or a .jsonl file', 2)
    found = glob.glob(os.path.join(glob.escape(projects), '*', text + '*.jsonl'))
    return [p for p in found if session_id(p) == text] or found


if listing == '1':
    sessions = project_sessions()
    if not sessions:
        stop(f'no session of this project under {projects}')
    for path in sessions[:10]:
        when = datetime.fromtimestamp(os.path.getmtime(path), timezone.utc).strftime('%Y-%m-%d %H:%M UTC')
        mark = '  (current)' if session_id(path) == current else ''
        print(f'{session_id(path)}  {when}  {os.path.getsize(path) / 1e6:6.1f} MB{mark}')
    sys.exit(0)

if named.endswith('.jsonl'):
    if not os.path.isfile(named):
        stop(f'not found: {named}')
    chosen, reason = named, 'named by --session'
elif named:
    found = by_id(named)
    if not found:
        stop(f'no session {named} under {projects}; --list shows the sessions of this project')
    if len(found) > 1:
        stop(f'{len(found)} sessions start with {named}, give more characters')
    chosen, reason = found[0], 'named by --session'
else:
    found = by_id(current) if re.fullmatch(r'[A-Za-z0-9-]{4,}', current) else []
    if len(found) == 1:
        chosen, reason = found[0], 'the current session'
    else:
        found = project_sessions()
        if not found:
            stop(f'no session of this project under {projects}')
        chosen, reason = found[0], ('a guess: the newest of this project, because the id of the current session is '
                                    'not known. --list shows the others')
print(f'INFO: usage: session {session_id(chosen)}, {reason}', file=sys.stderr)
print(chosen)
PY
)" || exit $?

if [ "$LIST" = 1 ]; then
    printf '%s\n' "$TRANSCRIPT"
    exit 0
fi
# bash 3.2 treats an empty array as unset under set -u.
python3 -I "${SCRIPT_DIR}/token-report.py" "$TRANSCRIPT" ${REPORT_ARGS[@]+"${REPORT_ARGS[@]}"}
