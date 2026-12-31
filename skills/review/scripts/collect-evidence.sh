#!/usr/bin/env bash
# collect-evidence.sh — collect evidence for a review: PHP parse errors and pattern hits over a module.
#
# Usage: collect-evidence.sh <module-path>
#
# Output: a plain-text report on stdout, one "== section ==" at a time.
# Exits: 0 ok; 2 the module path is missing or not a directory.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
# shellcheck source=../../context/scripts/lib/lint.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/lint.sh"
m2_handle_help "$@"

module_path="${1:-}"

if [[ -z "$module_path" || ! -d "$module_path" ]]; then
    m2_usage_error "Usage: collect-evidence.sh <module-path>"
fi

echo ""
echo "== PHP parse check =="
# The runner of the context, else the host's PHP: a container may hold the only PHP.
RUNNER="${RUNNER:-}"
m2_context_default RUNNER
report_parse_error() { printf '%s: %s\n' "$1" "$2"; }
if [ -n "$RUNNER" ] || command -v php >/dev/null 2>&1; then
    php_files=()   # no mapfile: the bash of macOS (3.2) does not have it
    while IFS= read -r -d '' file; do php_files+=("$file"); done < <(find "${module_path%/}/" -type f -name '*.php' -print0)
    m2_lint_php report_parse_error "$RUNNER" ${php_files[@]+"${php_files[@]}"} || true
else
    echo "SKIPPED php lint: php not found"
fi

# Search PHP files only.
search_php() {
    local title="$1"
    local pattern="$2"
    echo ""
    echo "== $title =="
    if command -v rg >/dev/null 2>&1; then
        rg -n -t php "$pattern" "$module_path" || true
    else
        # rg's `php` type also covers .phtml templates (the highest XSS-risk surface), so the
        # grep fallback must include them too — otherwise the escaping/XSS scan skips every
        # template on hosts without ripgrep.
        grep -RInE --include='*.php' --include='*.phtml' "$pattern" "$module_path" || true
    fi
}

# Search XML files only.
search_xml() {
    local title="$1"
    local pattern="$2"
    echo ""
    echo "== $title =="
    if command -v rg >/dev/null 2>&1; then
        rg -n -t xml "$pattern" "$module_path" || true
    else
        grep -RInE --include='*.xml' "$pattern" "$module_path" || true
    fi
}

# Search all text files.
search_all() {
    local title="$1"
    local pattern="$2"
    echo ""
    echo "== $title =="
    if command -v rg >/dev/null 2>&1; then
        rg -n "$pattern" "$module_path" || true
    else
        grep -RInE "$pattern" "$module_path" || true
    fi
}

search_php "Risk patterns" "ObjectManager::getInstance|die\(|exit\(|var_dump|print_r|eval\(|unserialize\(|base64_decode\(|shell_exec\(|exec\(|passthru\("
search_all "Suppressions and TODOs" "TODO|FIXME|@codingStandardsIgnore|phpcs:disable|SuppressWarnings"
# XML element names only — file-presence detection is handled by discover-module.sh.
search_xml "Magento DI and event surfaces" "<(preference|plugin|observer|event|route|job|virtualType)"
search_php "Input and request access" "getParam\(|getPost\(|getQuery\(|\\\$_GET|\\\$_POST|\\\$_REQUEST|\\\$_FILES"
search_php "Output and escaping" "escapeHtml|escapeHtmlAttr|escapeUrl|escapeJs"
search_php "PHPDoc tags" "@param|@return|@throws|@api|@internal|@deprecated"

