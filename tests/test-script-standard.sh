#!/usr/bin/env bash
# Every runnable script follows docs/authoring-standard.md: options line, shared library, --help,
# documented exit codes, and messages that go through the shared logger.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }

COUNT=0
for f in skills/*/scripts/*.sh skills/*/scripts/lib/*.sh scripts/*.sh; do
    case "$f" in
        */lib/*.sh|*-lib.sh)
            grep -qE '^set -' "$f" && fail "$f: a sourced file must not change shell options"
            continue ;;
    esac
    COUNT=$((COUNT + 1))
    name="$(basename "$f")"

    opts="$(grep -E '^set ' "$f" | head -1)"
    case "$opts" in
        'set -uo pipefail'|'set -euo pipefail') ;;
        *) fail "$f: options line is '${opts:-missing}'" ;;
    esac
    grep -q 'lib/common\.sh"$' "$f" || fail "$f: does not source lib/common.sh"
    # shellcheck disable=SC2016
    grep -qxF 'm2_handle_help "$@"' "$f" || fail "$f: does not call m2_handle_help"

    # --help must work with no input at all, from anywhere, and must not write or wait on stdin.
    rm -rf "$WORK/cwd"; mkdir "$WORK/cwd"
    (cd "$WORK/cwd" && env -i PATH="$PATH" HOME="$WORK/cwd" bash "$ROOT/$f" --help) \
        >"$WORK/help" 2>"$WORK/err" </dev/null; rc=$?
    [ "$rc" -eq 0 ] || fail "$f: --help exits $rc: $(head -2 "$WORK/err")"
    grep -qF "$name — " <<< "$(head -1 "$WORK/help")" || fail "$f: --help does not start with '$name — …'"
    grep -qE '^ *(Usage|Inputs)' "$WORK/help" || fail "$f: --help shows neither Usage nor Inputs"
    [ ! -s "$WORK/err" ] || fail "$f: --help writes to stderr: $(head -1 "$WORK/err")"
    [ -z "$(ls -A "$WORK/cwd")" ] || fail "$f: --help created files"

    # A code above 2 needs a line in the header.
    for code in $(grep -vE '^[[:space:]]*#' "$f" | grep -oE '\b(exit |sys\.exit\()[0-9]+' \
            | grep -oE '[0-9]+$' | sort -un); do
        [ "$code" -gt 2 ] || continue
        grep -qE "(^|[^0-9])${code}([^0-9]|$)" <<< "$(grep -iE '(^|[^a-z])exit' -A6 "$WORK/help")" \
            || fail "$f: exit code $code is not documented in the header"
    done

    bad="$(grep -nE '^[^#]*\b(echo|printf)\b.*>&2|\$\{[A-Z_0-9]+:\?' "$f")"
    [ -z "$bad" ] || fail "$f: message or input check bypasses the library:
$(printf '%s\n' "$bad" | head -3 | sed 's/^/      /')"
    bad="$(grep -nE "print\(f?['\"].*sys\.stderr" "$f" | grep -vE "print\(f?['\"](INFO|WARN|FAIL|SKIP): ")"
    [ -z "$bad" ] || fail "$f: Python message without a level:
$(printf '%s\n' "$bad" | head -3 | sed 's/^/      /')"
done
[ "$COUNT" -gt 40 ] || fail "only $COUNT scripts found, the glob is wrong"

[ "$FAIL" -eq 0 ] && echo "PASS: $COUNT scripts follow the standard"
exit "$FAIL"
