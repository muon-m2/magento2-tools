#!/usr/bin/env bash
# A scanner that could not run must never look like a scan that found nothing.
#
# Without python3, or with a target that does not exist, several scanners printed `[]` and exited 0
# with no message, so both a person and build-findings.sh read the result as clean. The contract:
# nothing on stdout, a message on stderr that says the scan did NOT run, exit 2. The shared engine
# then records the scanner in scanner_errors.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=lib/no-python-path.sh
source tests/lib/no-python-path.sh

command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

NOPY="$WORK/nopy"
make_no_python_path "$NOPY"
PATH="$NOPY" command -v python3 >/dev/null 2>&1 && { echo "FAIL: the test PATH still has python3"; exit 1; }

MODULE="$WORK/app/code/Acme/Probe"
mkdir -p "$MODULE/etc" "$MODULE/view/frontend/templates"
echo '<img src="x.png">' > "$MODULE/view/frontend/templates/a.phtml"
echo '{}' > "$WORK/composer.lock"

# expect_not_run <label> <command…> — exit 2, empty stdout, "NOT" on stderr.
expect_not_run() {
    local label="$1" rc; shift
    (cd "$WORK" && "$@") > "$WORK/out" 2> "$WORK/err"
    rc=$?
    [ "$rc" -eq 2 ] || fail "$label: exit $rc, expected 2"
    [ -s "$WORK/out" ] && fail "$label: printed '$(head -c 80 "$WORK/out")' on stdout, expected nothing"
    grep -q 'NOT' "$WORK/err" || fail "$label: stderr does not say the scan did NOT run: $(cat "$WORK/err")"
}

SCANNERS="security/scripts/advisory-scan.sh|$WORK/composer.lock
security/scripts/secret-scan.sh|$MODULE
security/scripts/cross-module-scan.sh|$WORK/app/code
a11y-audit/scripts/scan-templates.sh|$MODULE
marketplace/scripts/check-readiness.sh|$MODULE
breeze-compat/scripts/static-scan.sh|$MODULE
perf-audit/scripts/static-perf.sh|$MODULE
perf-audit/scripts/runtime-checks.sh|
perf-audit/scripts/fpc-probe.sh|https://shop.example.com/"

while IFS='|' read -r script arg; do
    expect_not_run "$script without python3" env PATH="$NOPY" bash "$ROOT/skills/$script" ${arg:+"$arg"} </dev/null
done <<< "$SCANNERS"

rm -f "$WORK/analysis.json"
expect_not_run "lint/scripts/run-analysis.sh without python3" \
    env PATH="$NOPY" TARGET_PATH="$MODULE" FINDINGS_FILE="$WORK/analysis.json" \
    bash "$ROOT/skills/lint/scripts/run-analysis.sh"
[ -e "$WORK/analysis.json" ] && fail "run-analysis.sh without python3 left a findings file behind"

# A target that is not there was not scanned either.
for script in security/scripts/secret-scan.sh security/scripts/cross-module-scan.sh \
    a11y-audit/scripts/scan-templates.sh breeze-compat/scripts/static-scan.sh \
    perf-audit/scripts/static-perf.sh; do
    expect_not_run "$script on a missing path" bash "$ROOT/skills/$script" "$WORK/nowhere" </dev/null
done

# secret-scan: an external scanner that crashes must not stand in for a clean result.
STUB="$WORK/stub"
make_no_python_path "$STUB"
ln -sf "$(command -v python3)" "$STUB/python3"
printf '#!/usr/bin/env bash\necho "$*" > "%s"\necho "cannot open scan root" >&2\nexit 1\n' "$WORK/argv" \
    > "$STUB/trufflehog"
chmod +x "$STUB/trufflehog"
printf "<?php\n\$k = '%s%s';\n" 'sk_live_' 'abcdefghijklmnopqrstuvwx' > "$MODULE/Key.php"
PATH="$STUB" bash "$ROOT/skills/security/scripts/secret-scan.sh" "$MODULE" > "$WORK/out" 2> "$WORK/err"
grep -q 'stripe-live-secret' "$WORK/out" || fail "secret-scan: trufflehog crashed and the regex fallback did not run"
grep -q -e '--no-update' "$WORK/argv" || fail "secret-scan: trufflehog may replace its own binary during a scan"
grep -q 'cannot open scan root' "$WORK/err" || fail "secret-scan: the trufflehog failure is not on stderr"

# gitleaks reporting leaks (exit 1) with a report that cannot be read is not "no leaks".
rm -f "$STUB/trufflehog"
printf '#!/usr/bin/env bash\nexit 1\n' > "$STUB/gitleaks"
chmod +x "$STUB/gitleaks"
PATH="$STUB" bash "$ROOT/skills/security/scripts/secret-scan.sh" "$MODULE" > "$WORK/out" 2> "$WORK/err"
grep -q 'stripe-live-secret' "$WORK/out" || fail "secret-scan: an unreadable gitleaks report read as clean"
grep -q 'gitleaks' "$WORK/err" || fail "secret-scan: the unreadable gitleaks report is not on stderr"

# cross-module-scan: a file it cannot parse is named once, and the findings of the other files stay.
X="$WORK/x/app/code"
for m in One Two Three; do
    mkdir -p "$X/Acme/$m/etc"
    printf '<config><preference for="Acme\\Api\\I" type="Acme\\%s\\I"/></config>' "$m" > "$X/Acme/$m/etc/di.xml"
done
echo '<config><preference' > "$X/Acme/Three/etc/di.xml"
printf '<config><module name="Acme_One"><sequence>' > "$X/Acme/One/etc/module.xml"
bash "$ROOT/skills/security/scripts/cross-module-scan.sh" "$X" > "$WORK/out" 2> "$WORK/err" \
    || fail "cross-module-scan: an unreadable file ended the scan"
grep -q 'preference-collision' "$WORK/out" || fail "cross-module-scan: the findings of the readable files are lost"
for f in Three/etc/di.xml One/etc/module.xml; do
    [ "$(grep -c "WARN: cross-module-scan: .*$f was NOT scanned" "$WORK/err")" -eq 1 ] \
        || fail "cross-module-scan: $f is not named once as not scanned: $(cat "$WORK/err")"
done

# The engine records the scanner as not run, with the reason on its own line.
cat > "$WORK/scan-without-python.sh" <<EOF
PATH="$NOPY" exec bash "$ROOT/skills/breeze-compat/scripts/static-scan.sh" "$MODULE"
EOF
printf 'printf "no final newline" >&2; exit 1\n' > "$WORK/no-newline.sh"
(
    cd "$WORK" || exit 1
    TARGET_MODULE=Acme_Probe TARGET_PATH="$MODULE" OUTPUT_DIR="$WORK/docs"
    SKILL_NAME=breeze-compat SKILL_VERSION=0 OUTPUT_KIND=compatibility BASENAME_KIND=breeze-compat
    # shellcheck source=../skills/context/scripts/findings-lib.sh
    source "$ROOT/skills/context/scripts/findings-lib.sh"
    findings_init
    findings_scan static-scan "$WORK/scan-without-python.sh" || true
    findings_scan no-newline "$WORK/no-newline.sh" || true
    findings_emit
) > "$WORK/doc.json" 2>/dev/null
python3 -I - "$WORK/doc.json" <<'PY' || FAIL=1
import json
import sys

errors = {e['scanner']: e['stderr'] for e in json.load(open(sys.argv[1]))['scanner_errors']}
if 'NOT' not in errors.get('static-scan', ''):
    sys.exit(f'FAIL: static-scan is not recorded as not run: {errors}')
if 'no final newline\nno-newline: ' not in errors.get('no-newline', ''):
    sys.exit(f'FAIL: the engine ran its message into the scanner stderr: {errors}')
PY

[ "$FAIL" = "0" ] || exit 1
echo "PASS: a scanner that could not run says so, exits 2 and prints no findings"
