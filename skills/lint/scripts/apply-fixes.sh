#!/usr/bin/env bash
# apply-fixes.sh — run SAFE auto-fixers (phpcbf, php-cs-fixer) over an approved scope.
# Never touches vendor/, generated/, var/, or pub/static/.
#
# Rector is NOT auto-applied. Rector findings are proposals (dry-run only, produced by
# run-analysis.sh) that the developer applies manually after review.
#
# Inputs (env vars):
#   TARGET_PATH    Path to fix, as the host spells it: {ctx.magento_root}/app/code/… (required). Behind a
#                  container runner the fixers get it without the Magento root, see
#                  context/references/stack-profile.md
#   RUNNER         Runner prefix, {ctx.runner} (default: the runner of the context, else the host's PHP). Run from the project root.
#   PHPCBF         Path to phpcbf binary as the runner sees it (default: vendor/bin, looked up behind the runner)
#   PHP_CS_FIXER   Path to php-cs-fixer binary, the same
#   DRY_RUN        "1" to skip actual fixes (default: 0)
#
# Output:
#   Prints before/after violation counts to stdout as JSON, and nothing else there. A count that could
#   not be made, because phpcs is missing or failed, is null.
#
# Exits: 0 ok, also when violations remain or a fixer reported an error (a WARN line says so);
#        2 nothing was changed: TARGET_PATH is missing, is inside a vendor/ directory (also through .. or
#        a link), or contains a link to one; no python3; or the container does not share the target and
#        it could not be copied there.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

m2_require TARGET_PATH
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found: nothing was fixed"

# No RUNNER given: take the one of the context, so that a direct call does not fall to the host.
m2_context_default RUNNER
PHPCBF="${PHPCBF:-}"
PHP_CS_FIXER="${PHP_CS_FIXER:-}"
DRY_RUN="${DRY_RUN:-0}"

# shellcheck source=exclude-lib.sh
source "${SCRIPT_DIR}/exclude-lib.sh"
# shellcheck source=runner-lib.sh
source "${SCRIPT_DIR}/runner-lib.sh"

# The target and the tools as they are where the fixers run: behind the runner, else on the host.
if ! lint_runner_view "$TARGET_PATH" "$RUNNER" phpcs phpcbf php-cs-fixer; then
    m2_warn "the runner did not answer (${RUNNER}): no fixer was found, so nothing was fixed. Is the stack up?"
fi
RUN_TARGET="$LINT_RUN_TARGET"

# Never touch these directories — anchored at the target, as the tools will see it. Free-floating
# `*/var/*`-style globs matched a container's /var/www install root, so phpcbf fixed nothing and the
# before/after counts both read 0. See exclude-lib.sh.
EXCLUDE_PATTERN="$(lint_exclude_pattern "$RUN_TARGET" "$RUNNER")"

PHPCS_BIN="$(lint_tool "" phpcs)"
PHPCBF_BIN="$(lint_tool "$PHPCBF" phpcbf)"
PHP_CS_FIXER_BIN="$(lint_tool "$PHP_CS_FIXER" php-cs-fixer)"

# Safety guard: nothing below a directory named vendor is ever changed. The path as it was given, the place
# it really points to, and the place a container sees all count. Prints the nested vendor/ directories,
# relative to the target: the fixers leave them out.
TARGET_ANCHOR="${EXCLUDE_PATTERN%%/vendor/\**}"
NESTED_VENDOR="$(python3 -I - "$TARGET_PATH" "$TARGET_ANCHOR" "$RUN_TARGET" <<'PY'
import os
import sys

target, anchor, run_target = sys.argv[1:4]


def below_vendor(path):
    return 'vendor' in path.split('/')


def refuse(text):
    print('FAIL: apply-fixes: refusing to fix ' + ''.join(c if c.isprintable() else '?' for c in text), file=sys.stderr)
    sys.exit(2)


for place in (target, os.path.realpath(target), anchor, run_target):
    if below_vendor(place):
        refuse(f'{target}: it is below a vendor/ directory' + (f' ({place})' if place != target else ''))
for directory, dirs, files in os.walk(target):
    for name in dirs + files:
        path = os.path.join(directory, name)
        if os.path.islink(path) and (name == 'vendor' or below_vendor(os.path.realpath(path))):
            refuse(f'{target}: {path} is a link to a vendor/ directory. Fix the other modules one by one')
    if 'vendor' in dirs:
        dirs.remove('vendor')
        print(os.path.relpath(os.path.join(directory, 'vendor'), target))
    dirs[:] = [d for d in dirs if d not in ('node_modules', '.git')]
PY
)" || exit 2
while IFS= read -r nested; do
    [ -n "$nested" ] || continue
    m2_info "left out: ${TARGET_PATH%/}/${nested}"
    EXCLUDE_PATTERN="${EXCLUDE_PATTERN},${TARGET_ANCHOR}/${nested}/*"
done <<< "$NESTED_VENDOR"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

BEFORE_FILE="${TMP_DIR}/before.json"
AFTER_FILE="${TMP_DIR}/after.json"
FIX_LOG="${TMP_DIR}/fixes.log"

# Progress goes to the log and stderr. stdout carries only the JSON result.
progress() {
    echo "apply-fixes: $*" >> "$FIX_LOG"
    m2_info "$*"
}

# Count violations via phpcs, into a file. "null" when there is no count: a 0 would read as "nothing to fix".
# python3 reads the JSON, because in a Docker project the host may have no php.
count_phpcs_violations() {
    local target="$1" out_file="$2"
    local count="" raw
    if [ -n "$PHPCBF_BIN" ] || [ -n "$PHPCS_BIN" ]; then
        local phpcs_bin="$PHPCS_BIN"
        if [ -n "$phpcs_bin" ]; then
            local run_cmd=()
            if [ -n "$RUNNER" ]; then
                # shellcheck disable=SC2206
                run_cmd=($RUNNER)
            fi
            run_cmd+=("$phpcs_bin" --standard=Magento2
                "--ignore=${EXCLUDE_PATTERN}" "$target")
            # sed: phpcs prints DEPRECATED notices on stdout ahead of the JSON (see run-analysis.sh),
            # which broke the parser and made both the before and after counts read 0.
            raw="$("${run_cmd[@]}" --report=json 2>/dev/null </dev/null | sed -n '/^{/,$p')"
            count="$(python3 -I -c '
import json, sys
t = json.load(sys.stdin)["totals"]
print(int(t["errors"]) + int(t["warnings"]))' 2>/dev/null <<< "$raw")"
            [ -n "$count" ] || m2_warn "phpcs gave no result, so the violations are not counted"
        else
            m2_skip "phpcs not found, so the violations are not counted"
        fi
    fi
    printf '%s' "${count:-null}" > "$out_file"
}

count_phpcs_violations "$RUN_TARGET" "$BEFORE_FILE"
BEFORE_COUNT="$(cat "$BEFORE_FILE")"

# ---------------------------------------------------------------------------
# 1. phpcbf — auto-fix PHPCS violations (all phpcbf transforms are SAFE)
# ---------------------------------------------------------------------------
run_phpcbf() {
    if [ -z "$PHPCBF_BIN" ]; then
        echo "apply-fixes: phpcbf not found — skipping" >> "$FIX_LOG"
        m2_skip "phpcbf not found — skipping"
        return 0
    fi

    local run_cmd=()
    if [ -n "$RUNNER" ]; then
        # shellcheck disable=SC2206
        run_cmd=($RUNNER)
    fi
    run_cmd+=("$PHPCBF_BIN" --standard=Magento2
        "--ignore=${EXCLUDE_PATTERN}" "$RUN_TARGET")

    if [ "$DRY_RUN" = "1" ]; then
        progress "[dry-run] would run: ${run_cmd[*]}"
        return 0
    fi

    progress "running phpcbf..."
    # phpcbf exits 1 when it fixes something — that is the success case; exit 2 = error.
    "${run_cmd[@]}" >> "$FIX_LOG" 2>&1 </dev/null || {
        local rc=$?
        if [ "$rc" -ge 2 ]; then
            m2_warn "phpcbf exited with error code $rc"
        fi
    }
}

# ---------------------------------------------------------------------------
# 2. php-cs-fixer — apply safe formatting rules
# ---------------------------------------------------------------------------
run_php_cs_fixer() {
    if [ -z "$PHP_CS_FIXER_BIN" ]; then
        echo "apply-fixes: php-cs-fixer not found — skipping" >> "$FIX_LOG"
        m2_skip "php-cs-fixer not found — skipping"
        return 0
    fi

    local run_cmd=()
    if [ -n "$RUNNER" ]; then
        # shellcheck disable=SC2206
        run_cmd=($RUNNER)
    fi

    # Use project config if present where the fixer runs; otherwise apply safe rules only.
    if lint_first_file "$RUNNER" ".php-cs-fixer.dist.php" ".php-cs-fixer.php" >/dev/null; then
        run_cmd+=("$PHP_CS_FIXER_BIN" fix --diff --using-cache=no "$RUN_TARGET")
    else
        run_cmd+=("$PHP_CS_FIXER_BIN" fix --diff --using-cache=no
            "--rules=@PSR12,no_unused_imports,ordered_imports,trailing_comma_in_multiline,single_quote,no_extra_blank_lines"
            "$RUN_TARGET")
    fi

    if [ "$DRY_RUN" = "1" ]; then
        progress "[dry-run] would run: ${run_cmd[*]}"
        return 0
    fi

    progress "running php-cs-fixer..."
    "${run_cmd[@]}" >> "$FIX_LOG" 2>&1 </dev/null || {
        local rc=$?
        # php-cs-fixer exits 8 when it fixed something; 0 = nothing to fix; others = error.
        if [ "$rc" -ne 0 ] && [ "$rc" -ne 8 ]; then
            m2_warn "php-cs-fixer exited with error code $rc"
        fi
    }
}

# A target that the container does not share: the fixers must work on the host's files, not on an
# older copy in the container. Does nothing for a shared path or without a stack profile.
if [ "$DRY_RUN" != "1" ] && { [ -n "$PHPCBF_BIN" ] || [ -n "$PHP_CS_FIXER_BIN" ]; }; then
    m2_stack_push "$TARGET_PATH" \
        || m2_usage_error "${TARGET_PATH} is not shared with the container and could not be copied into it: nothing was fixed"
fi

run_phpcbf
run_php_cs_fixer

# Count violations after fixing.
# A target that the container does not share: bring the fixed files back to the host.
if [ "$DRY_RUN" != "1" ] && { [ -n "$PHPCBF_BIN" ] || [ -n "$PHP_CS_FIXER_BIN" ]; }; then
    m2_stack_pull "$TARGET_PATH" || m2_warn "the fixed files of ${TARGET_PATH} are in the container only"
fi

count_phpcs_violations "$RUN_TARGET" "$AFTER_FILE"
AFTER_COUNT="$(cat "$AFTER_FILE")"

RESOLVED=null
if [ "$BEFORE_COUNT" != null ] && [ "$AFTER_COUNT" != null ]; then RESOLVED=$(( BEFORE_COUNT - AFTER_COUNT )); fi

python3 -I - "$BEFORE_COUNT" "$AFTER_COUNT" "$RESOLVED" "$FIX_LOG" <<'PY'
import json
import sys

before, after, resolved = (json.loads(x) for x in sys.argv[1:4])
log_path = sys.argv[4]

try:
    with open(log_path, encoding='utf-8', errors='replace') as fh:
        log = fh.read()
except OSError:
    log = ''

result = {
    'before': before,
    'after': after,
    'resolved': resolved,
    'log': log[:2000],
}
print(json.dumps(result, indent=2))
PY
