#!/usr/bin/env bash
# validate-csv.sh — check Magento translation CSV well-formedness + placeholder consistency.
#
# Usage:
#   validate-csv.sh <csv-path>
#
# Output: JSON document with validation results.
#
# Exits: 0 ok; 2 usage error; 3 python3 not available.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

CSV="${1:-}"
[ -n "$CSV" ] || m2_usage_error "usage: validate-csv.sh <csv-path>"
[ -f "$CSV" ] || m2_usage_error "file not found: $CSV"

if ! command -v python3 >/dev/null 2>&1; then
    m2_fail "python3 required"
    exit 3
fi

python3 -I - "$CSV" <<'PY'
import csv
import json
import os
import re
import sys

path = sys.argv[1]

issues = []
row_count = 0
empty_translation_count = 0
mismatch_count = 0

# Encoding check
with open(path, 'rb') as fh:
    raw = fh.read()
if raw.startswith(b'\xef\xbb\xbf'):
    issues.append({'severity': 'medium', 'type': 'encoding', 'detail': 'BOM detected (Magento expects no BOM)'})
try:
    raw.decode('utf-8')
except UnicodeDecodeError as exc:
    issues.append({'severity': 'medium', 'type': 'encoding', 'detail': f'Not valid UTF-8: {exc}'})

# Parse rows
def placeholders(s: str):
    return set(re.findall(r'%(\d+|s)', s))

with open(path, encoding='utf-8', errors='replace', newline='') as fh:
    reader = csv.reader(fh)
    for line_no, row in enumerate(reader, start=1):
        if not row:
            continue
        row_count += 1
        if len(row) != 2:
            issues.append({'severity': 'medium', 'type': 'row-shape',
                           'line': line_no, 'detail': f'expected 2 fields, got {len(row)}'})
            continue
        source, target = row
        if '\n' in source + target or '\r' in source + target:
            issues.append({'severity': 'medium', 'type': 'line-break', 'line': line_no,
                           'detail': 'line break inside a field, usually a missing closing quote'})
            continue
        if not target:
            empty_translation_count += 1
            continue
        if placeholders(source) != placeholders(target):
            mismatch_count += 1
            issues.append({
                'severity': 'medium',
                'type': 'placeholder-mismatch',
                'line': line_no,
                'source': source,
                'target': target,
                'detail': f'source={sorted(placeholders(source))}, target={sorted(placeholders(target))}'
            })

print(json.dumps({
    'csv': path,
    'row_count': row_count,
    'empty_translations': empty_translation_count,
    'placeholder_mismatches': mismatch_count,
    'issues': issues,
    'valid': not issues
}, indent=2))
PY
