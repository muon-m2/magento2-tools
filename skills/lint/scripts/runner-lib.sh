#!/usr/bin/env bash
# runner-lib.sh — what lint's tools see when they run behind the runner. Source it after common.sh.
# Sourced by run-analysis.sh and apply-fixes.sh. The rules: context/references/stack-profile.md.
#
#   lint_runner_view <target> <runner> <tool…>
#       Sets LINT_RUN_TARGET: the target as a command behind the runner must be given it. A container
#       runner works in the Magento root, so "src/app/code/A/B" becomes "app/code/A/B". The runner is
#       asked which of the two spellings exists there, so a container that works in the project root
#       keeps the path it was given. Without a runner it is the target itself.
#       Sets LINT_TOOL_<TOOL> (upper case, "-" as "_") for each tool that vendor/bin holds, as the
#       runner sees it: the host may have no vendor/ or an old copy. Without a runner the host is probed.
#       Returns 1 when the runner did not answer: the target is then translated by rule, no tool is set.
#   lint_tool <env override> <tool>
#       Prints the override, else what lint_runner_view found.
#   lint_first_file <runner> <path…>
#       Prints the first path that is a file where the tools run (behind the runner, else on the host).

LINT_RUN_TARGET=""

_lint_tool_var() { printf 'LINT_TOOL_%s' "$(printf '%s' "$1" | tr '[:lower:]-' '[:upper:]_')"; }

# Runs behind the runner: <translated target> <target as given> <Magento root on the host> <tool…>
# shellcheck disable=SC2016  # expands inside the runner's shell
_LINT_VIEW='t="$1"; given="$2"; root="$3"; shift 3
if [ ! -e "$t" ] && [ -e "$given" ]; then t="$given"; fi
printf "target\t%s\n" "$t"
for n do
    for c in "vendor/bin/$n" "$root/vendor/bin/$n"; do
        if [ -x "$c" ]; then printf "tool\t%s\t%s\n" "$n" "$c"; break; fi
    done
done'

lint_runner_view() {
    local target="$1" runner="$2" root kind name value answered=0 candidate
    shift 2
    LINT_RUN_TARGET="$target"
    root="${MAGENTO_ROOT:-}"
    if [ -z "$root" ]; then m2_context_default root magento_root; fi
    for name in "$@"; do printf -v "$(_lint_tool_var "$name")" '%s' ""; done

    if [ -z "$runner" ]; then
        for name in "$@"; do
            for candidate in "vendor/bin/${name}" "${root:+${root%/}/vendor/bin/${name}}" "src/vendor/bin/${name}"; do
                if [ -n "$candidate" ] && [ -x "$candidate" ]; then
                    printf -v "$(_lint_tool_var "$name")" '%s' "$candidate"
                    break
                fi
            done
        done
        return 0
    fi

    LINT_RUN_TARGET="$(m2_runner_path "$target")"
    while IFS=$'\t' read -r kind name value; do
        case "$kind" in
            target) LINT_RUN_TARGET="$name"; answered=1 ;;
            tool) printf -v "$(_lint_tool_var "$name")" '%s' "$value" ;;
        esac
    done < <(
        # shellcheck disable=SC2086  # the runner is a multi-word prefix
        $runner sh -c "$_LINT_VIEW" sh "$LINT_RUN_TARGET" "$target" "${root:-src}" "$@" 2>/dev/null </dev/null
    )
    [ "$answered" = 1 ]
}

lint_tool() {
    local var
    if [ -n "$1" ]; then printf '%s' "$1"; return 0; fi
    var="$(_lint_tool_var "$2")"
    printf '%s' "${!var:-}"
}

# shellcheck disable=SC2016  # expands inside the runner's shell
_LINT_FIRST='for f do if [ -f "$f" ]; then printf "%s\n" "$f"; exit 0; fi; done; exit 1'

lint_first_file() {
    local runner="$1" file
    shift
    [ $# -gt 0 ] || return 1
    if [ -n "$runner" ]; then
        # shellcheck disable=SC2086  # the runner is a multi-word prefix
        $runner sh -c "$_LINT_FIRST" sh "$@" 2>/dev/null </dev/null
        return
    fi
    for file in "$@"; do
        if [ -f "$file" ]; then printf '%s\n' "$file"; return 0; fi
    done
    return 1
}
