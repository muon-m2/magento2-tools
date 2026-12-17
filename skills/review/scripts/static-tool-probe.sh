#!/usr/bin/env bash
# static-tool-probe.sh — report which static-analysis tools are available. Installs and runs none.
#
# Usage: static-tool-probe.sh <module-path>
#
# Run it from the project root, with the module's path on the host. With a context ($CONTEXT_FILE,
# default .claude/.cache/context.json) whose runner is a container, PHP, Composer, vendor/bin and
# bin/magento are looked for behind that runner, and each command is printed as it must be run there:
# with the runner in front and the path without the Magento root (context/references/stack-profile.md).
# The host may have no vendor/, or an old copy.
#
# Output: one AVAILABLE or MISSING line per tool on stdout, with the command to run.
# Exits: 0 ok; 2 the module path is missing or not a directory.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

module_path="${1:-}"

if [[ -z "$module_path" || ! -d "$module_path" ]]; then
    m2_usage_error "Usage: static-tool-probe.sh <module-path>"
fi

# Where PHP runs: RUNNER is empty for the host. A context without PHP (kind null) leaves the PHP tools MISSING.
RUNNER="" RUNNER_KIND="" MAGENTO_ROOT="" MAGENTO_CLI=""
m2_context_default RUNNER
m2_context_default RUNNER_KIND
m2_context_default MAGENTO_ROOT
m2_context_default MAGENTO_CLI
case "$RUNNER_KIND" in docker-compose|docker-exec|custom) ;; *) RUNNER="" ;; esac
run_path="$module_path"
prefix=""
vendor_dir="vendor"
if [[ -n "$RUNNER" ]]; then
    run_path="$(m2_runner_path "$module_path")"
    prefix="$RUNNER "
elif [[ ! -d vendor && -n "$MAGENTO_ROOT" && "$MAGENTO_ROOT" != . ]]; then
    vendor_dir="${MAGENTO_ROOT%/}/vendor"
fi

# has <test flag> <path-or-command>: asked where PHP runs. </dev/null: a container runner reads stdin.
has() {
    if [[ -n "$RUNNER" ]]; then
        # shellcheck disable=SC2086  # the runner is a multi-word prefix
        if [[ "$1" == command ]]; then $RUNNER sh -c 'command -v "$1"' sh "$2" >/dev/null 2>&1 </dev/null
        else $RUNNER test "$1" "$2" >/dev/null 2>&1 </dev/null; fi
    elif [[ "$RUNNER_KIND" == null ]]; then
        return 1
    elif [[ "$1" == command ]]; then command -v "$2" >/dev/null 2>&1
    else test "$1" "$2"; fi
}
line() { if "$1"; then printf 'AVAILABLE %-18s %s\n' "$2" "$3"; else printf 'MISSING   %-18s %s\n' "$2" "$3"; fi; }

# A tool of the host.
tool() {
    local name="$1" command="$2"
    if command -v "$name" >/dev/null 2>&1; then line true "$name" "$command"; else line false "$name" "$command"; fi
}
# A tool that runs where PHP runs.
php_tool() {
    local name="$1" command="$2"
    if has command "$name"; then line true "$name" "${prefix}${command}"; else line false "$name" "${prefix}${command}"; fi
}
file_tool() {
    local name="$1" command="$2"
    if has -f "${vendor_dir}/bin/${name}"; then line true "vendor/bin/$name" "${prefix}${vendor_dir}/bin/${command}"
    else line false "vendor/bin/$name" "${prefix}${vendor_dir}/bin/${command}"; fi
}

echo "Static tool probe"
echo "Module path argument: $module_path"
if [[ -n "$RUNNER" ]]; then echo "PHP tools run behind: $RUNNER (module path there: $run_path)"; fi
echo ""

php_tool php "php -l <php-file>"
tool xmllint "xmllint --noout <xml-file>"
php_tool composer "composer validate <composer-json> --strict"
tool rg "rg -n '<pattern>' $module_path"
tool semgrep "semgrep scan $module_path"

echo ""
echo "Project-local vendor tools"
file_tool phpcs "phpcs --standard=Magento2 $run_path"
file_tool phpmd "phpmd $run_path text phpmd.xml"
file_tool phpstan "phpstan analyse $run_path"
file_tool psalm "psalm --show-info=false $run_path"
file_tool phpunit "phpunit -c dev/tests/unit/phpunit.xml.dist $run_path/Test/Unit"
file_tool rector "rector process $run_path --dry-run"

echo ""
echo "Optional Magento runtime"
if [[ -n "$MAGENTO_CLI" ]]; then
    echo "AVAILABLE bin/magento        $MAGENTO_CLI setup:di:compile"
elif [[ -z "$RUNNER_KIND" && -f bin/magento ]]; then
    echo "AVAILABLE bin/magento        bin/magento setup:di:compile"
else
    echo "MISSING   bin/magento        Magento CLI runtime checks should be skipped"
fi
