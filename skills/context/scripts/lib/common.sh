#!/usr/bin/env bash
# common.sh — shared shell helpers for every script in this plugin. Source it, do not run it.
#
#   SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
#   source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
#   m2_handle_help "$@"
#
# Provides:
#   m2_info|m2_warn|m2_fail|m2_skip <message…>   one line on stderr, never stdout
#   m2_usage_error <message…>                    FAIL line, then exit 2
#   m2_die <message…>                            FAIL line, then exit 1
#   m2_require <VAR> [<hint>]                    usage error unless that variable is non-empty
#   m2_handle_help "$@"                          first argument --help/-h: print the calling
#                                                script's header comment, exit 0
#   m2_skill_version [<skill>]                   version from that skill's SKILL.md frontmatter;
#                                                default: the skill that owns the calling script
#   m2_plugin_version                            version from .claude-plugin/plugin.json
#   m2_end_line <file>                           add a final newline to a file that lacks one, before
#                                                appending a line to another program's output
#   m2_claim_basename <dir> <name> <ext>         first free report name: <name>, else <name>-2, -3 …
#                                                Creates <dir>/<that name>.<ext>, empty, so that a run
#                                                at the same moment gets another name. Returns 1 when
#                                                <dir> is not writable
#   m2_context_get <key>                         one top-level value from the context JSON
#                                                ($CONTEXT_FILE, default .claude/.cache/context.json)
#   m2_context_default <VAR> [<key>]             set VAR from that context key (default: VAR in lower
#                                                case) unless VAR has a value. VAR is empty afterwards
#                                                when there is no context, no python3 or no value
#   m2_runner_path <path>                        the path as a command behind the runner sees it. A
#                                                container runner works in the Magento root, so the
#                                                root prefix goes ("src/app/code/A/B" -> "app/code/A/B",
#                                                the root itself -> "."). Unchanged for bare PHP, for a
#                                                root of "." and for a path outside the root. Reads
#                                                RUNNER_KIND and MAGENTO_ROOT, else the context
#   m2_stack_shared <path>                       0 when the host and the PHP container share that path
#                                                (relative to the Magento root, or with the root
#                                                prefix), or when the project has no stack profile;
#                                                1 when only one side has it
#   m2_stack_push <path…>                        copy host paths that are not shared into the container
#                                                (stack_profile.sync_to). Does nothing for a shared path
#                                                or without a stack profile. Returns 1 when a copy failed,
#                                                the stack has no copy tool, or a path is outside the root
#   m2_stack_pull <path…>                        the same from the container to the host (sync_from)
#
# Log line: "LEVEL: script: message", or "LEVEL: [run id] script: message" when M2_RUN_ID is set.
# Sourcing changes no shell option, so a caller keeps its own `set` line. Works in bash 3.2.
# The rules behind this file: docs/authoring-standard.md.

if [ -n "${_M2_COMMON_LOADED:-}" ]; then return 0; fi
_M2_COMMON_LOADED=1

_M2_PLUGIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"

_m2_log() {
    local level="$1"; shift
    local name; name="$(basename "$0")"
    printf '%s: %s%s: %s\n' "$level" "${M2_RUN_ID:+[${M2_RUN_ID}] }" "${name%.sh}" "$*" >&2
}
m2_info() { _m2_log INFO "$@"; }
m2_warn() { _m2_log WARN "$@"; }
m2_fail() { _m2_log FAIL "$@"; }
m2_skip() { _m2_log SKIP "$@"; }

m2_die()         { m2_fail "$@"; exit 1; }
m2_usage_error() { m2_fail "$@"; exit 2; }

m2_require() { [ -n "${!1:-}" ] || m2_usage_error "$1 is required${2:+ ($2)}"; }

m2_handle_help() {
    case "${1:-}" in
        --help|-h) awk 'NR==1 && /^#!/{next} /^#/{sub(/^# ?/, ""); print; next} {exit}' "$0"; exit 0 ;;
    esac
}

m2_skill_version() {
    local skill="${1:-}" dir version
    if [ -z "$skill" ]; then
        dir="$(cd "$(dirname "$0")" && pwd)"
        case "$dir" in
            "${_M2_PLUGIN_ROOT}/skills/"*) skill="${dir#"${_M2_PLUGIN_ROOT}/skills/"}"; skill="${skill%%/*}" ;;
            *) m2_fail "m2_skill_version: $0 is not inside a skill, name one"; return 1 ;;
        esac
    fi
    version="$(awk '/^---[[:space:]]*$/{c++; next} c==1 && /^version:/{print $2; exit}' \
        "${_M2_PLUGIN_ROOT}/skills/${skill}/SKILL.md" 2>/dev/null)"
    if [ -z "$version" ]; then m2_fail "no version in the frontmatter of skill '${skill}'"; return 1; fi
    printf '%s\n' "$version"
}

m2_plugin_version() {
    local version
    version="$(sed -n -E 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' \
        "${_M2_PLUGIN_ROOT}/.claude-plugin/plugin.json" 2>/dev/null | head -1)"
    if [ -z "$version" ]; then m2_fail "no version in .claude-plugin/plugin.json"; return 1; fi
    printf '%s\n' "$version"
}

m2_end_line() {
    if [ -s "$1" ] && [ -n "$(tail -c 1 "$1")" ]; then echo >> "$1"; fi
}

# The rule: skills/context/references/artifact-layout.md, "Several runs on one day".
m2_claim_basename() {
    local dir="$1" base="$2" ext="$3" name="$2" n=1 other taken
    while :; do
        taken=0
        for other in json sarif md html "$ext"; do
            if [ -e "${dir}/${name}.${other}" ]; then taken=1; fi
        done
        if [ "$taken" = 0 ]; then
            # noclobber creates the file only if no other process did so since the check.
            if (set -o noclobber; : > "${dir}/${name}.${ext}") 2>/dev/null; then
                printf '%s\n' "$name"
                return 0
            fi
            if [ ! -e "${dir}/${name}.${ext}" ]; then
                m2_fail "cannot create ${dir}/${name}.${ext}"
                return 1
            fi
        fi
        n=$((n + 1))
        name="${base}-${n}"
    done
}

# Prints nothing for a null or absent key. Returns 1 when the context cannot be read, so
# "not configured" and "not resolved" stay distinguishable.
m2_context_get() {
    local file="${CONTEXT_FILE:-.claude/.cache/context.json}"
    if [ ! -f "$file" ]; then m2_fail "context not found at ${file}, run the context skill first"; return 1; fi
    python3 -I - "$file" "$1" <<'PY' || { m2_fail "context at ${file} is not readable JSON"; return 1; }
import json
import sys

try:
    with open(sys.argv[1], encoding='utf-8') as fh:
        value = json.load(fh).get(sys.argv[2])
except (OSError, ValueError, AttributeError):
    sys.exit(1)
if value is not None:
    print(value if isinstance(value, str) else json.dumps(value))
PY
}

# For a script that also works without the context. One that needs it calls m2_context_get.
m2_context_default() {
    local _key="${2:-}" _value=""
    if [ -n "${!1:-}" ]; then return 0; fi
    if [ -z "$_key" ]; then _key="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"; fi
    if [ -f "${CONTEXT_FILE:-.claude/.cache/context.json}" ] && command -v python3 >/dev/null 2>&1; then
        _value="$(m2_context_get "$_key")" || _value=""
    fi
    printf -v "$1" '%s' "$_value"
}

# --- Runner paths and stack sync ---
# See context/references/stack-profile.md.

# Path relative to the Magento root, or empty when the path lies outside it.
_m2_root_relative() {
    local path="${1%/}" root="${MAGENTO_ROOT:-}"
    if [ -z "$root" ]; then m2_context_default MAGENTO_ROOT; root="${MAGENTO_ROOT:-.}"; fi
    root="${root%/}"; root="${root#./}"; path="${path#./}"
    case "$path" in "${PWD}"/*) path="${path#"${PWD}"/}" ;; "$PWD") path="." ;; esac
    if [ -z "$root" ] || [ "$root" = "." ]; then
        case "$path" in /*) return 0 ;; *) printf '%s\n' "${path:-.}" ;; esac
        return 0
    fi
    case "$path" in
        "$root") printf '.\n' ;;
        "$root"/*) printf '%s\n' "${path#"$root"/}" ;;
    esac
}

m2_runner_path() {
    local relative
    if [ -z "${RUNNER_KIND:-}" ]; then m2_context_default RUNNER_KIND; fi
    case "${RUNNER_KIND:-}" in
        docker-compose|docker-exec|custom)
            relative="$(_m2_root_relative "$1")"
            printf '%s\n' "${relative:-$1}" ;;
        *) printf '%s\n' "$1" ;;
    esac
}

# _m2_stack_query <field|shared> [<root-relative path>] — one profile field, or exit 0/1 for "shared".
# Exit 3: the project has no stack profile.
_m2_stack_query() {
    local file="${CONTEXT_FILE:-.claude/.cache/context.json}"
    if [ ! -f "$file" ] || ! command -v python3 >/dev/null 2>&1; then return 3; fi
    python3 -I - "$file" "$@" <<'PY'
import json
import sys

try:
    with open(sys.argv[1], encoding='utf-8') as fh:
        profile = json.load(fh).get('stack_profile')
except (OSError, ValueError, AttributeError):
    sys.exit(3)
if not isinstance(profile, dict):
    sys.exit(3)
if sys.argv[2] != 'shared':
    value = profile.get(sys.argv[2])
    if isinstance(value, str) and value:
        print(value)
        sys.exit(0)
    sys.exit(1)
synced = profile.get('synced_paths')
if not isinstance(synced, list):
    sys.exit(1)
path = sys.argv[3].strip('/') or '.'
for entry in synced:
    entry = str(entry).strip('/') or '.'
    if entry == '.' or path == entry or path.startswith(entry + '/'):
        sys.exit(0)
sys.exit(1)
PY
}

m2_stack_shared() {
    local relative rc
    relative="$(_m2_root_relative "$1")"
    _m2_stack_query shared "${relative:-$1}"; rc=$?
    [ "$rc" -eq 3 ] && return 0
    return "$rc"
}

# _m2_stack_copy <profile field> <path…>
_m2_stack_copy() {
    local field="$1" tool rc path relative bad=0; shift
    tool="$(_m2_stack_query "$field")"; rc=$?
    [ "$rc" -eq 3 ] && return 0
    for path in "$@"; do
        relative="$(_m2_root_relative "$path")"
        # The copy tools take a path below the Magento root. An absolute path that is not below it has no
        # place in the container.
        case "${relative:-$path}" in
            /*) m2_warn "${path} is outside the Magento root, so it is not copied"; bad=1; continue ;;
        esac
        relative="${relative:-$path}"
        if m2_stack_shared "$relative"; then continue; fi
        if [ -z "$tool" ] || [ ! -x "$tool" ]; then
            m2_warn "${relative} is not shared with the container, and the stack has no ${field} tool"; bad=1; continue
        fi
        # The tool calls docker, which reads stdin: it must not drain the caller's.
        if "$tool" "$relative" </dev/null >&2; then m2_info "${field}: ${relative}"; else
            m2_warn "${field} failed for ${relative}"; bad=1
        fi
    done
    return "$bad"
}

m2_stack_push() { _m2_stack_copy sync_to "$@"; }
m2_stack_pull() { _m2_stack_copy sync_from "$@"; }
