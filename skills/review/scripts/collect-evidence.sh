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
m2_handle_help "$@"

module_path="${1:-}"

if [[ -z "$module_path" || ! -d "$module_path" ]]; then
    m2_usage_error "Usage: collect-evidence.sh <module-path>"
fi

echo ""
echo "== PHP parse check =="
if command -v php >/dev/null 2>&1; then
    # Lint each file independently (-n1) so one syntax error does not abort the
    # batch, and so we do not rely on PHP >= 8.1 multi-file `php -l` behaviour.
    # `php -l` exits 255 on a syntax error; xargs treats 255 as a fatal stop and
    # would suppress every remaining file. Wrap the lint in a shell that prints
    # the error but always exits 0, so each file is linted and reported.
    find "${module_path%/}/" -type f -name '*.php' -print0 \
        | xargs -0 -n1 sh -c 'php -l "$1" 2>&1 || true' sh \
        | grep -v "^No syntax errors" || true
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

