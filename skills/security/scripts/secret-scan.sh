#!/usr/bin/env bash
# secret-scan.sh — find committed secrets.
#
# Usage: secret-scan.sh [<scan-path>]
#   <scan-path>  default: the app/ tree of the context's Magento root, else app, src/app, app/code
#                or src/app/code.
#
# Strategy:
#   1. Try gitleaks (preferred — purpose-built).
#   2. Try trufflehog (alternative).
#   3. Fall back to regex pack from references/secret-patterns.md.
#
# Output: JSON array of finding objects per the shared findings schema. What was left out is named on
#   stderr: links, and in step 3 also vendor/, node_modules/ and the generated directories of a Magento
#   root: var/, generated/, pub/static/. Directories of these names inside a module are scanned.
#
# Exits: 0 ok, findings included; 1 the last scanner failed; 2 the scan did not run: no such path,
#   or no python3.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

# Secrets live OUTSIDE app/code too — most importantly the crypt key in app/etc/env.php. Default
# to the whole `app/` tree (custom code + app/etc + design/i18n) so env.php is covered, but NOT
# vendor/var/pub/generated (third-party noise). An explicit path argument still wins.
CTX_ROOT=""
m2_context_default CTX_ROOT magento_root
if [ -n "${1:-}" ]; then
    SCAN_PATH="$1"
elif [ -n "$CTX_ROOT" ] && [ -d "${CTX_ROOT%/}/app" ]; then
    SCAN_PATH="${CTX_ROOT%/}/app"; SCAN_PATH="${SCAN_PATH#./}"
elif [ -d app/etc ]; then
    SCAN_PATH="app"
elif [ -d src/app/etc ]; then
    SCAN_PATH="src/app"
elif [ -d app/code ]; then
    SCAN_PATH="app/code"
else
    SCAN_PATH="src/app/code"
fi

[ -e "$SCAN_PATH" ] || m2_usage_error "nothing at ${SCAN_PATH}: the secret scan did NOT run"
command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found: the secret scan did NOT run"

# Hits in test code (unit/MFTF/API tests) are usually dummy keys, but a live key pasted into a
# test still leaks. So an UNVERIFIED test-code hit drops to medium/candidate (no longer a
# release blocker, still reported); a verified (live) secret is never downgraded. Test code is
# only the known roots: a `Test/` dir (Magento convention, case-sensitive), `dev/tests/`, a
# top-level `tests/`, or a JS *.test|spec file. Paths are relative to the scan root, so a root
# that itself sits under tests/ is unaffected.
_downgrade_test_hits() {
    python3 -I -c '
import json, os, re, sys
root = os.path.abspath(sys.argv[1])
JS_TEST = re.compile(r"\.(test|spec)\.(m?js|ts)$")
def is_test(path):
    ap = os.path.abspath(path)
    rel = os.path.relpath(ap, root) if ap.startswith(root + os.sep) else path
    parts = rel.replace(os.sep, "/").split("/")
    dirs = parts[:-1]
    if "Test" in dirs or (dirs and dirs[0] == "tests"):
        return True
    if any(dirs[i] == "dev" and dirs[i + 1] == "tests" for i in range(len(dirs) - 1)):
        return True
    return bool(JS_TEST.search(parts[-1]))
try:
    data = json.load(sys.stdin)
except ValueError:
    sys.exit("FAIL: secret-scan: the scanner produced no readable result")
for f in data:
    ev = (f.get("evidence") or [{}])[0]
    if f.get("severity") == "critical" and f.get("verified"):
        continue
    if not is_test(str(ev.get("file", ""))):
        continue
    f["severity"] = "medium"
    f["confidence"] = "candidate"
    f["description"] = ("Match is in test code (unit, API or MFTF test). It may be a dummy value, but a real "
                        "credential committed to a test is leaked like any other: confirm before dismissing.")
    f["recommendation"] = "Confirm the value is a dummy. If it is a real credential, rotate it and replace it with an obvious placeholder."
for f in data:
    f.pop("verified", None)
print(json.dumps(data, indent=2))
' "$SCAN_PATH"
}

SCAN_LIB="${SCRIPT_DIR}/../../context/scripts/lib"

# gitleaks and trufflehog do not follow links, and say nothing about it.
_name_links() {
    python3 -I -B -c '
import sys
sys.path.insert(0, sys.argv[1])
import scan_walk
scan_walk.name_links(sys.argv[2], "secret-scan")
' "$SCAN_LIB" "$SCAN_PATH"
}

if command -v gitleaks >/dev/null 2>&1; then
    # gitleaks writes its JSON to the --report-path file, NOT to stdout. The old pipe read
    # stdout (which carries only a human summary), so json.load() got nothing and every run
    # reported zero secrets — installing the better tool silently disabled detection (SEC-3).
    # --no-git scans the files as-is (the module dir is usually not a git root). Exit codes:
    # 0 = no leaks, 1 = leaks found, >1 = real error (fall through to the next tool).
    GL_REPORT="$(mktemp)"
    GL_ERR="$(mktemp)"
    gitleaks detect --no-banner --no-git --report-format=json \
        --report-path="$GL_REPORT" --source="$SCAN_PATH" >/dev/null 2>"$GL_ERR"
    gl_rc=$?
    # Exit 1 with a report that has no leaks is a failure too: gitleaks also uses 1 for an error.
    if [ "$gl_rc" -le 1 ] && python3 -I -c '
import json, sys
try:
    with open(sys.argv[1]) as fh:
        text = fh.read().strip()
    leaks = json.loads(text) if text else []
except ValueError:
    sys.exit(1)
sys.exit(1 if sys.argv[2] == "1" and not leaks else 0)
' "$GL_REPORT" "$gl_rc"; then
        python3 -I -c '
import json, sys
with open(sys.argv[1]) as fh:
    data = json.loads(fh.read().strip() or "[]")
out = []
for i, f in enumerate(data or []):
    out.append({
        "id": f"security-secret-{i+1:03d}",
        "severity": "critical",
        "category": "secret",
        "title": f.get("Description", "Secret detected"),
        "evidence": [{"file": f.get("File", "?"), "line": f.get("StartLine", 1)}],
        "recommendation": "Rotate the secret immediately. Move to env vars or encrypted config. Remove from git history.",
        "verification": "Re-run scan after rotation."
    })
print(json.dumps(out, indent=2))
' "$GL_REPORT" | _downgrade_test_hits
        rc=$?
        rm -f "$GL_REPORT" "$GL_ERR"
        _name_links
        exit "$rc"
    fi
    # gitleaks errored — do NOT exit 0 with empty results. Surface it and fall through to the
    # next available tool / regex fallback so secret detection still runs.
    m2_warn "gitleaks failed (exit ${gl_rc}): $(head -c 300 "$GL_ERR" | tr -d '\n') — falling back"
    rm -f "$GL_REPORT" "$GL_ERR"
fi

if command -v trufflehog >/dev/null 2>&1; then
    TH_OUT="$(mktemp)"
    TH_ERR="$(mktemp)"
    # --no-update: without it trufflehog replaces its own binary at start, and a failed update ends
    # the run before anything is scanned.
    trufflehog filesystem --no-update --json "$SCAN_PATH" > "$TH_OUT" 2> "$TH_ERR"
    th_rc=$?
    if [ "$th_rc" -eq 0 ]; then
        python3 -I -c '
import json, sys
out = []
for i, line in enumerate(sys.stdin):
    try:
        f = json.loads(line)
    except Exception:
        continue
    # Map severity off the trufflehog Verified flag rather than hardcoding Critical: a
    # verified live secret is Critical; an unverified regex hit is High (verify before acting).
    verified = bool(f.get("Verified"))
    out.append({
        "id": f"security-secret-{i+1:03d}",
        "severity": "critical" if verified else "high",
        "category": "secret",
        "title": f.get("DetectorName", "Secret detected") + ("" if verified else " (unverified)"),
        "evidence": [{"file": f.get("SourceMetadata", {}).get("Data", {}).get("Filesystem", {}).get("file", "?"), "line": f.get("SourceMetadata", {}).get("Data", {}).get("Filesystem", {}).get("line", 1)}],
        "recommendation": "Rotate the secret immediately." if verified else "Verify, then rotate if live.",
        "verification": "Re-run scan.",
        "verified": verified
    })
print(json.dumps(out, indent=2))
' < "$TH_OUT" | _downgrade_test_hits
        rc=$?
        rm -f "$TH_OUT" "$TH_ERR"
        _name_links
        exit "$rc"
    fi
    m2_warn "trufflehog failed (exit ${th_rc}): $(tail -c 300 "$TH_ERR" | tr -d '\n') — falling back"
    rm -f "$TH_OUT" "$TH_ERR"
fi

# Regex fallback
python3 -I -B - "$SCAN_PATH" "$SCAN_LIB" <<'PY' | _downgrade_test_hits
import json
import os
import re
import sys

path = sys.argv[1]

# Full pack mirroring references/secret-patterns.md (the old list shipped 7 of ~18 and
# none of the 3 Magento-specific patterns). Severity per the doc's mapping table.
PATTERNS = [
    # AWS
    ('aws-access-key-id', 'critical', re.compile(rb'AKIA[0-9A-Z]{16}')),
    ('aws-secret-access-key', 'critical',
     re.compile(rb'aws_secret_access_key["\']?\s*[=:]\s*["\'][A-Za-z0-9/+]{40}["\']')),
    # Stripe
    ('stripe-live-secret', 'critical', re.compile(rb'sk_live_[0-9a-zA-Z]{24,99}')),
    ('stripe-test-secret', 'low', re.compile(rb'sk_test_[0-9a-zA-Z]{24,99}')),
    ('stripe-webhook-secret', 'high', re.compile(rb'whsec_[a-zA-Z0-9]{32,99}')),
    # GitHub
    ('github-pat', 'high', re.compile(rb'ghp_[A-Za-z0-9]{36}')),
    ('github-fine-grained-pat', 'high', re.compile(rb'github_pat_[A-Za-z0-9_]{82}')),
    ('github-server-token', 'high', re.compile(rb'ghs_[A-Za-z0-9]{36}')),
    # Google
    ('google-api-key', 'high', re.compile(rb'AIza[0-9A-Za-z\-_]{35}')),
    # Generic
    ('jwt', 'medium', re.compile(rb'ey[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}')),
    ('bearer-token', 'high', re.compile(rb'Bearer\s+[A-Za-z0-9._-]{32,}')),
    ('rsa-private-key', 'critical', re.compile(rb'-----BEGIN (?:RSA )?PRIVATE KEY-----')),
    ('ssh-private-key', 'critical', re.compile(rb'-----BEGIN OPENSSH PRIVATE KEY-----')),
    ('password-define', 'high',
     re.compile(rb"define\(['\"](?:DB_PASSWORD|PASSWORD|SECRET)['\"]\s*,\s*['\"][^'\"]{6,}['\"]\)")),
    # Magento-specific (were entirely missing)
    ('magento-crypt-key', 'critical',
     re.compile(rb"['\"]crypt['\"].{0,40}['\"]key['\"]\s*=>\s*['\"][a-f0-9]{32,}['\"]")),
    ('magento-marketplace-token', 'high',
     re.compile(rb'repo\.magento\.com.{0,200}[a-f0-9]{32}|[a-f0-9]{32}.{0,200}repo\.magento\.com')),
    ('magento-admin-reset-token', 'high', re.compile(rb'key/[a-f0-9]{64}/')),
]

# Canonical-doc examples and template placeholders must NOT be flagged as live secrets.
# Without this, AWS's own documented example key (AKIAIOSFODNN7EXAMPLE) reads as Critical.
PLACEHOLDER_MARKERS = [
    b'example', b'xxxx', b'your_', b'your-', b'replace-me', b'replaceme',
    b'placeholder', b'changeme', b'change-me', b'dummy', b'test-secret',
    b'redacted', b'<your', b'sample',
]


def _line_of(content, start, end):
    ls = content.rfind(b'\n', 0, start) + 1
    le = content.find(b'\n', end)
    return content[ls:(le if le != -1 else len(content))]


def _is_placeholder(match_bytes, line_bytes):
    blob = (match_bytes + b' ' + line_bytes).lower()
    return any(marker in blob for marker in PLACEHOLDER_MARKERS)


sys.path.insert(0, sys.argv[2])
import scan_walk  # noqa: E402

unread = []
out = []
fid = 1
one_file = [(os.path.dirname(path), [os.path.basename(path)])]
for root, files in scan_walk.walk(path, 'secret-scan') if os.path.isdir(path) else one_file:
    for name in files:
        full = os.path.join(root, name)
        try:
            with open(full, 'rb') as fh:
                content = fh.read()
        except OSError:
            unread.append(full)
            continue
        for pname, sev, pat in PATTERNS:
            for m in pat.finditer(content):
                line_bytes = _line_of(content, m.start(), m.end())
                if _is_placeholder(m.group(0), line_bytes):
                    continue
                line_no = content[:m.start()].count(b'\n') + 1
                out.append({
                    'id': f'security-secret-{fid:03d}',
                    'severity': sev,
                    'category': 'secret',
                    'subcategory': pname,
                    'title': f'Possible {pname} in source',
                    'evidence': [{'file': full, 'line': line_no}],
                    'recommendation': 'Rotate secret immediately. Move to env vars or encrypted config. Remove from git history.',
                    'verification': 'Re-run scan after rotation.'
                })
                fid += 1

scan_walk.say('WARN', 'secret-scan', 'NOT scanned, no access', unread)
print(json.dumps(out, indent=2))
PY
