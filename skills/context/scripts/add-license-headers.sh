#!/usr/bin/env bash
# add-license-headers.sh — stamp the standard copyright/license header onto the new PHP files of a module.
#
# Usage: context/scripts/add-license-headers.sh [--all|--check] <module-path> <Vendor>
#
# Inserts, immediately after the `<?php` line of each new *.php file:
#
#     /**
#      * Copyright © <Vendor>. All rights reserved.
#      * See LICENSE.txt for license details.
#      */
#
# The header is generic (it points at LICENSE.txt rather than restating terms),
# so the same block is correct whether the module ships a proprietary EULA or an
# OSI license — the LICENSE.txt file holds the actual terms.
#
# Left alone:
#   - a file that is already committed in git: the run did not create it (--all includes these);
#   - a file with another copyright or license notice, always;
#   - a file whose first line is not `<?php`.
# Without git, or in a folder that git ignores, new and old files look the same: all count as new.
#
# Idempotent: a file that already contains the header marker is left untouched,
# so this is safe to re-run (augment mode) and never duplicates the block.
#
# --check changes nothing and names the files that would get the header.
#
# Exit codes:
#   0 — completed (some files may have been skipped — reported, not fatal)
#   1 — with --check: files without the header
#   2 — bad arguments

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
m2_handle_help "$@"

usage="usage: add-license-headers.sh [--all|--check] <module-path> <Vendor>"
all=0
check=0
while [[ "${1:-}" == --* ]]; do
    case "$1" in
        --all) all=1 ;;
        --check) check=1 ;;
        *) m2_usage_error "$usage" ;;
    esac
    shift
done
module_path="${1:-}"
vendor="${2:-}"

if [[ -z "$module_path" || -z "$vendor" ]]; then
    m2_usage_error "$usage"
fi
if [[ ! -d "$module_path" ]]; then
    m2_usage_error "not a directory: $module_path"
fi
module_path="${module_path%/}"

MARKER="See LICENSE.txt for license details."

# committed <file>: the file is part of the last commit.
committed() {
    git -C "$module_path" cat-file -e "HEAD:./${1#"$module_path"/}" 2>/dev/null
}

stamped=0
present=0
kept=0
skipped=0

while IFS= read -r -d '' file; do
    if grep -qF "$MARKER" "$file"; then
        present=$((present + 1))
        continue
    fi
    if [[ "$(head -n 1 "$file")" != "<?php" ]]; then
        m2_warn "skipped (no '<?php' on line 1): ${file#"$module_path"/}"
        skipped=$((skipped + 1))
        continue
    fi
    if sed -n '2,30p' "$file" | grep -iE '^[[:space:]]*(/?\*|//|#).*(copyright|@license|SPDX-License)' >/dev/null \
        || { [[ $all -eq 0 ]] && committed "$file"; }; then
        kept=$((kept + 1))
        continue
    fi
    if [[ $check -eq 1 ]]; then
        printf 'no header: %s\n' "${file#"$module_path"/}"
        stamped=$((stamped + 1))
        continue
    fi

    tmp="$(mktemp "${TMPDIR:-/tmp}/m2-hdr.XXXXXX")"
    {
        printf '<?php\n'
        printf '/**\n'
        printf ' * Copyright © %s. All rights reserved.\n' "$vendor"
        printf ' * %s\n' "$MARKER"
        printf ' */\n'
        tail -n +2 "$file"
    } > "$tmp"
    # Write back in place so the file's inode/permissions are preserved.
    cat "$tmp" > "$file"
    rm -f "$tmp"
    stamped=$((stamped + 1))
done < <(find "$module_path/" -type f -name '*.php' -print0)

if [[ $check -eq 1 ]]; then
    [[ $stamped -eq 0 ]] || exit 1
    exit 0
fi
printf "license headers — stamped: %d, already present: %d, left alone: %d, skipped: %d\n" \
    "$stamped" "$present" "$kept" "$skipped"
