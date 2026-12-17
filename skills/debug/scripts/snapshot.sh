#!/usr/bin/env bash
# snapshot.sh — one-shot, read-only system snapshot for the debug skill's `snapshot` mode.
#
# Emits a single Markdown document (to stdout) suitable for pasting into a ticket. Every probe
# is best-effort: a missing tool/command is reported in-line rather than aborting the run.
#
# Usage: snapshot.sh
#
# Inputs (env vars, optional): MAGENTO_CLI, RUNNER, RUNNER_KIND, COMPOSER and MAGENTO_ROOT. Default:
# from CONTEXT_FILE, which is .claude/.cache/context.json unless set. Run it from the project root.
# RUNNER_KIND says whether there is PHP: an empty RUNNER is bare PHP ("bare") or none ("null").
#
# Exits: 0 always; a probe that fails is noted in the document.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

CONTEXT_FILE="${CONTEXT_FILE:-.claude/.cache/context.json}"

export CONTEXT_FILE
m2_context_default MAGENTO_CLI
m2_context_default RUNNER
m2_context_default RUNNER_KIND
m2_context_default COMPOSER
m2_context_default MAGENTO_ROOT
# Without a context the kind is unknown: a runner that was passed in is used, else PHP of the host.
if [ -z "$RUNNER_KIND" ]; then
    if [ -n "$RUNNER" ]; then RUNNER_KIND="custom"
    elif command -v php >/dev/null 2>&1; then RUNNER_KIND="bare"
    else RUNNER_KIND="null"; fi
fi

# php_run <args…> — PHP in the project's environment. Returns 127 when there is none.
php_run() {
    case "$RUNNER_KIND" in
        bare|docker-compose|docker-exec|custom)
            # shellcheck disable=SC2086  # RUNNER is a command prefix; stdin is kept from a docker runner
            $RUNNER php "$@" </dev/null 2>&1 ;;
        *) return 127 ;;
    esac
}

# Run a Magento CLI sub-command best-effort; print its output or a "not available" note.
mg() {
    if [ -z "$MAGENTO_CLI" ]; then
        echo "_(Magento CLI not available — run \`bin/magento $*\` manually.)_"
        return
    fi
    # shellcheck disable=SC2086  # MAGENTO_CLI may be a multi-word runner+cli prefix
    if ! $MAGENTO_CLI "$@" </dev/null 2>&1; then
        echo "_(\`$* \` failed or is unavailable in this environment.)_"
    fi
}

section() { printf '\n## %s\n\n```\n' "$1"; }
endsec() { printf '```\n'; }

TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo "# Magento debug snapshot"
echo
echo "- Captured: ${TS}"
echo "- Magento CLI: \`${MAGENTO_CLI:-<none>}\`"

section "Magento mode";            mg deploy:mode:show; endsec
section "Maintenance status";      mg maintenance:status; endsec
section "Indexer status";          mg indexer:status; endsec
section "Cache status";            mg cache:status; endsec
section "Queue consumers";         mg queue:consumers:list; endsec

# Extra facts, only when the context has magerun2 (exit 3: it has none).
extra() {
    local out rc
    out="$(CONTEXT_FILE="${CONTEXT_FILE:-.claude/.cache/context.json}" \
        bash "${SCRIPT_DIR}/../../context/scripts/magerun.sh" "$2" 2>&1)"; rc=$?
    [ "$rc" -eq 3 ] && return 0
    section "$1"; printf '%s\n' "$out"; endsec
}
extra "Environment check (magerun2)" sys:check
extra "Last cron runs (magerun2)" sys:cron:history

NO_PHP="_(no PHP: the context found no runner (runner_kind '${RUNNER_KIND}'). Start the stack, then run the context skill again.)_"

section "PHP version"
php_run -v; rc=$?
if [ "$rc" -eq 127 ]; then echo "$NO_PHP"; elif [ "$rc" -ne 0 ]; then echo "_(php not reachable via runner)_"; fi
endsec

section "PHP extensions"
php_out="$(php_run -m)"; rc=$?
if [ "$rc" -eq 127 ]; then echo "$NO_PHP"
elif [ "$rc" -ne 0 ]; then echo "_(php -m not reachable)_"
else printf '%s' "$php_out" | tr '\n' ' '; echo; fi
endsec

section "Pending cron jobs"
echo "There is no bin/magento command that lists pending cron jobs. Query the DB instead:"
echo "  SELECT job_code, status, COUNT(*) FROM cron_schedule"
echo "  WHERE status IN ('pending','running') GROUP BY job_code, status;"
endsec

section "Composer outdated (direct deps)"
# The context's composer runs where the store's vendor/ is. A container works in the Magento root;
# Composer of the host is told where that is.
composer_argv=()
if [ -n "$COMPOSER" ]; then
    # shellcheck disable=SC2206
    composer_argv=($COMPOSER)
elif command -v composer >/dev/null 2>&1 && [ "$RUNNER_KIND" = "bare" ]; then
    composer_argv=(composer)
fi
if [ "${#composer_argv[@]}" -gt 0 ]; then
    if [ "$RUNNER_KIND" = "bare" ] && [ -n "$MAGENTO_ROOT" ] && [ "$MAGENTO_ROOT" != "." ]; then
        composer_argv+=("--working-dir=${MAGENTO_ROOT}")
    fi
    "${composer_argv[@]}" outdated --direct </dev/null 2>&1 | head -50 || echo "_(composer outdated failed)_"
else
    echo "_(no Composer in the context — run \`composer outdated --direct\` in the Magento root)_"
fi
endsec

echo
echo "_Read-only snapshot — no state was modified._"
