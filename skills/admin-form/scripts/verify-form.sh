#!/usr/bin/env bash
# verify-form.sh — syntax checks for a generated adminhtml form: `xmllint` on the form,
# layout, ACL, menu and route XML, and `php -l` on the controllers, data provider, button blocks and
# modifiers.
#
# Usage: verify-form.sh <module_root> [Entity]
#   <module_root>  e.g. src/app/code/Acme/Faq
#
# Checks every matching file, does not stop at the first. A tool that is absent is skipped with a
# notice. Prints one OK line, or each invalid file with the tool's message. It does not check that
# the names in the files agree.
# Exits: 0 ok; 1 a file is invalid, or no file was found; 2 usage or environment error.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
# shellcheck source=../../context/scripts/lib/lint.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/lint.sh"
m2_handle_help "$@"

MODULE_ROOT="${1:-}"
[ -n "$MODULE_ROOT" ] || m2_usage_error "usage: verify-form.sh <module_root> [Entity]"
[ -d "$MODULE_ROOT" ] || m2_usage_error "not a directory: $MODULE_ROOT"

# The slash: find does not enter a link without it, and nothing checked would read as fine.
find "${MODULE_ROOT%/}/" -type f \( \
       -path '*/view/adminhtml/ui_component/*_form.xml' \
    -o -path '*/view/adminhtml/layout/*_edit.xml' \
    -o -path '*/etc/adminhtml/*.xml' \
    -o -path '*/etc/acl.xml' \
    -o -path '*/Controller/Adminhtml/*.php' \
    -o -path '*/Model/*/DataProvider.php' \
    -o -path '*/Block/Adminhtml/*/Edit/*Button.php' \
    -o -path '*/Ui/*/Form/Modifier/*.php' \
    \) -print0 | m2_verify_files form "${2:-}"
