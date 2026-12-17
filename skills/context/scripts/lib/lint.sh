#!/usr/bin/env bash
# lint.sh — syntax checks over many files. Source it after common.sh, do not run it.
#
# Provides:
#   m2_lint_php <callback> <runner> <file…>   `php -l` on every file, in one start of the runner
#                                             (empty: the host's PHP). Calls <callback> <file> <message>
#                                             for each file that did not pass, also for a file the
#                                             runner never got to. Returns 1 if there was one.
#                                             Files are host paths: a container runner gets them
#                                             without the Magento root (m2_runner_path), the callback
#                                             gets the host path back. Call it from the project root
#   m2_verify_files <label> [<entity>]        for verify-form.sh and verify-listing.sh: reads a
#                                             NUL-separated file list on stdin, checks .xml with
#                                             xmllint and .php with php (the runner of the context,
#                                             else the host's), prints what is invalid or one
#                                             OK line. Returns 1 if a file is invalid or the list is empty

if [ -n "${_M2_LINT_LOADED:-}" ]; then return 0; fi
_M2_LINT_LOADED=1

# Runs inside the runner. One file per `php -l`: before PHP 8.3 it checks only the first of several.
# Output per file: name NUL message NUL, the message empty when the file is good.
# shellcheck disable=SC2016  # expands inside the runner's shell
_M2_LINT_LOOP='for f do
    out="$(php -l "$f" 2>&1 </dev/null)"
    case "$out" in
        *"No syntax errors"*) out="" ;;
        "") out="php -l printed nothing" ;;
    esac
    printf "%s\0%s\0" "$f" "$out"
done'

m2_lint_php() {
    local callback="$1" runner="$2" bad=0 errors file out
    shift 2
    [ $# -gt 0 ] || return 0
    local hosts=("$@") seen=() at=0
    if [ -n "$runner" ]; then
        # Read the context once, here: m2_runner_path runs in a subshell for every file.
        local RUNNER_KIND="${RUNNER_KIND:-}" MAGENTO_ROOT="${MAGENTO_ROOT:-}"
        m2_context_default RUNNER_KIND
        m2_context_default MAGENTO_ROOT
        case "$RUNNER_KIND" in
            docker-compose|docker-exec|custom)
                if [ "${MAGENTO_ROOT:-.}" != . ]; then
                    for file in "$@"; do seen+=("$(m2_runner_path "$file")"); done
                    set -- "${seen[@]}"
                fi ;;
        esac
    fi
    errors="$(mktemp "${TMPDIR:-/tmp}/m2-lint.XXXXXX")" || return 1
    # xargs gives the runner /dev/null as stdin, so `docker compose exec -T` cannot eat the list.
    # hosts[] runs in step with the arguments, so the callback always gets the name the caller gave.
    while IFS= read -r -d '' file && IFS= read -r -d '' out; do
        while [ $# -gt 0 ] && [ "$1" != "$file" ]; do
            "$callback" "${hosts[$at]}" "not checked: the PHP runner skipped it"; bad=1
            shift; at=$((at + 1))
        done
        if [ $# -gt 0 ]; then file="${hosts[$at]}"; shift; at=$((at + 1)); fi
        if [ -n "$out" ]; then "$callback" "$file" "$out"; bad=1; fi
    done < <(
        # shellcheck disable=SC2086  # the runner is a multi-word prefix
        printf '%s\0' "$@" | xargs -0 $runner sh -c "$_M2_LINT_LOOP" sh 2>"$errors"
    )
    while [ "$at" -lt "${#hosts[@]}" ]; do
        file="${hosts[$at]}"; at=$((at + 1))
        out="$(tail -n 1 "$errors" 2>/dev/null)"
        "$callback" "$file" "not checked: the PHP runner stopped before this file${out:+ ($out)}"; bad=1
    done
    rm -f "$errors"
    return "$bad"
}

_m2_invalid() { # <kind> <file> <message>
    echo "$1 INVALID: $2"
    printf '%s\n' "$3" | sed 's/^/    /'
}
_m2_php_invalid() { _m2_invalid PHP "$@"; }

m2_verify_files() {
    local label="$1" entity="${2:-}" bad=0 n_xml=0 n_php=0 good="" file out
    local xml=() php=()
    while IFS= read -r -d '' file; do
        case "$file" in
            *.xml) xml+=("$file"); n_xml=$((n_xml + 1)) ;;
            *.php) php+=("$file"); n_php=$((n_php + 1)) ;;
        esac
    done
    if [ $((n_xml + n_php)) -eq 0 ]; then m2_fail "no ${label} file found, nothing was checked"; return 1; fi

    if ! command -v xmllint >/dev/null 2>&1; then
        echo "skip: xmllint not on PATH"
    elif [ "$n_xml" -gt 0 ]; then
        for file in "${xml[@]}"; do
            if ! out="$(xmllint --noout "$file" 2>&1)"; then _m2_invalid XML "$file" "$out"; bad=1; fi
        done
        good="XML well-formed"
    fi
    # The runner of the context, as in the lint skill: a container may hold the only PHP.
    local RUNNER="${RUNNER:-}"
    m2_context_default RUNNER
    if [ -z "$RUNNER" ] && ! command -v php >/dev/null 2>&1; then
        echo "skip: php not on PATH"
    elif [ "$n_php" -gt 0 ]; then
        m2_lint_php _m2_php_invalid "$RUNNER" "${php[@]}" || bad=1
        good="${good:+$good and }PHP lints clean"
    fi
    if [ "$bad" -eq 0 ] && [ -z "$good" ]; then m2_fail "no tool for the ${label} files, nothing was checked"; return 2; fi
    # Only what was checked is called good.
    if [ "$bad" -eq 0 ]; then echo "OK: ${label} ${good}${entity:+ ($entity)}"; fi
    return "$bad"
}
