#!/usr/bin/env bash
# test-triage-waivers.sh — contract test for waiver suppression state.
#
# waivers-lib.sh must:
#   - suppress a finding whose fingerprint matches an unexpired waiver;
#   - RESURFACE a finding whose waiver has expired (never keep suppressing);
#   - report a waiver whose fingerprint matches nothing as stale;
#   - warn when the waivers file is gitignored or untracked, because .docs suppressions
#     that are not committed reset silently;
#   - never treat a waived finding as closed;
#   - read .claude/m2/waivers.yml when the output root has no waivers file, in both consumers.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

LIB="skills/context/scripts/waivers-lib.sh"
[ -f "$LIB" ] || { echo "FAIL: $LIB not found"; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

work="$(mktemp -d "${TMPDIR:-/tmp}/m2-waivers.XXXXXX")"
trap 'rm -rf "$work"' EXIT

cat > "$work/waivers.yml" <<'YAML'
version: 1
waivers:
  - fingerprint: "aaaa1111"
    finding: "security/csrf: POST controller missing form key validation"
    file: Controller/Adminhtml/Order/Save.php
    verdict: false-positive
    reason: "Validated by the parent Action; see ADR-14"
    author: s.autushka
  - fingerprint: "bbbb2222"
    finding: "review/style: line too long"
    file: Model/Foo.php
    verdict: accepted-risk
    reason: "Generated file"
    author: s.autushka
    expires: 2020-01-01
  - fingerprint: "cccc3333"
    finding: "a finding that no longer exists"
    file: Model/Gone.php
    verdict: wont-fix
    reason: "Module removed"
    author: s.autushka
YAML

# shellcheck source=/dev/null
source "$LIB"
waivers_load "$work/waivers.yml"

FAIL=0

S="$(waivers_status aaaa1111 2026-09-16)"
[ "$S" = "active" ] || { echo "FAIL: unexpired waiver → '$S', expected 'active'"; FAIL=1; }

S="$(waivers_status bbbb2222 2026-09-16)"
[ "$S" = "expired" ] || { echo "FAIL: waiver with expires=2020-01-01 → '$S', expected 'expired'"; FAIL=1; }

S="$(waivers_status dddd4444 2026-09-16)"
[ "$S" = "none" ] || { echo "FAIL: unknown fingerprint → '$S', expected 'none'"; FAIL=1; }

waivers_index aaaa1111 || { echo "FAIL: aaaa1111 was not loaded"; exit 1; }
[ "${WAIVER_REASON[$WAIVER_INDEX]}" = "Validated by the parent Action; see ADR-14" ] \
    || { echo "FAIL: reason not carried through"; FAIL=1; }
[ "${WAIVER_AUTHOR[$WAIVER_INDEX]}" = "s.autushka" ] \
    || { echo "FAIL: author not carried through"; FAIL=1; }

# cccc3333 is waived but matches no current finding → stale.
STALE="$(waivers_stale aaaa1111 bbbb2222)"
if ! grep -q cccc3333 <<< "$STALE"; then
    echo "FAIL: waiver matching no finding was not reported stale (got '$STALE')"
    FAIL=1
fi
if grep -q aaaa1111 <<< "$STALE"; then
    echo "FAIL: a matched waiver was wrongly reported stale"
    FAIL=1
fi

# Gitignored waivers file must warn (on stderr) but not fail.
git -C "$work" init -q 2>/dev/null
echo ".docs/" > "$work/.gitignore"
mkdir -p "$work/.docs/findings"
cp "$work/waivers.yml" "$work/.docs/findings/waivers.yml"
WARN="$( cd "$work" && waivers_check_ignored .docs/findings/waivers.yml 2>&1 >/dev/null )"
RC=$?
[ "$RC" -eq 0 ] || { echo "FAIL: waivers_check_ignored exited $RC, expected 0"; FAIL=1; }
if [ -z "$WARN" ]; then
    echo "FAIL: gitignored waivers file produced no warning — suppressions would reset silently"
    FAIL=1
fi

# The fallback file. Both scripts run from a project root that has only .claude/m2/waivers.yml,
# then with a file under the output root as well, which wins, then with WAIVERS_FILE, which wins
# over both.
REPO="$PWD"
proj="$work/proj"
waiver() { # waiver <file> <fingerprint>
    mkdir -p "$(dirname "$1")"
    printf 'version: 1\nwaivers:\n  - fingerprint: "%s"\n    verdict: accepted-risk\n    reason: "r"\n    author: a\n' "$2" > "$1"
}
mkdir -p "$proj"
python3 -I - "$proj/doc.json" <<'PY'
import json, sys
json.dump({"schemaVersion": "1.1", "skill": "security", "outputKind": "security",
           "findings": [{"id": fp, "fingerprint": fp, "severity": "high", "category": "csrf", "title": fp,
                         "evidence": [{"file": "A.php", "line": 1}], "recommendation": "r",
                         "verification": "v"} for fp in ("f1", "f2", "f3")]}, open(sys.argv[1], "w"))
PY
waived_by() { # waived_by <want> <label> — the fingerprints each script reports as waived
    local want="$1" label="$2" plan closure
    rm -rf "$proj/.docs/remediation" "$proj/.docs/audits"
    (cd "$proj" && TARGET_MODULE=Acme_Test TARGET_PATH=app/code/Acme/Test INPUT_JSON=doc.json \
        RUN_DATE=2026-09-16 bash "$REPO/skills/triage/scripts/build-plan.sh") >/dev/null 2>&1
    (cd "$proj" && TARGET_MODULE=Acme_Test TARGET_PATH=app/code/Acme/Test BASELINE_JSON=doc.json \
        CURRENT_JSON=doc.json RUN_DATE=2026-09-16 \
        bash "$REPO/skills/audit/scripts/compare-findings.sh") >/dev/null 2>&1
    plan="$(python3 -I -c 'import json,sys; print(",".join(w["fingerprint"] for w in json.load(open(sys.argv[1]))["waived"]))' \
        "$proj/.docs/remediation/Acme_Test-plan-2026-09-16.json" 2>&1)"
    closure="$(python3 -I -c 'import json,sys; print(",".join(json.load(open(sys.argv[1]))["closure"]["waived"]))' \
        "$proj/.docs/audits/Acme_Test-closure-2026-09-16.json" 2>&1)"
    [ "$plan" = "$want" ] || { echo "FAIL: $label: build-plan.sh waived '$plan', expected '$want'"; FAIL=1; }
    [ "$closure" = "$want" ] || { echo "FAIL: $label: compare-findings.sh waived '$closure', expected '$want'"; FAIL=1; }
}
waived_by "" "no waivers file"
waiver "$proj/.claude/m2/waivers.yml" f1
waived_by f1 "only .claude/m2/waivers.yml"
waiver "$proj/.docs/findings/waivers.yml" f2
waived_by f2 "both files"
waiver "$proj/own.yml" f3
export WAIVERS_FILE=own.yml
waived_by f3 "WAIVERS_FILE set"
unset WAIVERS_FILE

# A waiver with fields left out keeps its own values, and an expiry that is no date does not last forever.
cat > "$work/gaps.yml" <<'YAML'
waivers:
  - fingerprint: "only-date"
    verdict: accepted-risk
    expires: 2020-01-01
  - fingerprint: "no-reason"
    verdict: accepted-risk
    author: a
    expires: 2020-01-01
  - fingerprint: "words"
    verdict: accepted-risk
    reason: "r"
    expires: next month
  - fingerprint: "later"
    verdict: accepted-risk
    expires: 2099-01-01 # after the migration
  - fingerprint: "open-end"
    verdict: accepted-risk
YAML
gaps="$(bash -c 'source "$1"; waivers_load "$2"
    for fp in only-date no-reason words later open-end; do waivers_status "$fp" 2026-09-16; done
    waivers_index no-reason; echo "${WAIVER_AUTHOR[$WAIVER_INDEX]}|${WAIVER_REASON[$WAIVER_INDEX]}"' _ "$LIB" "$work/gaps.yml" 2>"$work/gaps.err" | tr '\n' ' ')"
[ "$gaps" = "expired expired expired active active a| " ] || { echo "FAIL: waivers with missing fields: got '$gaps'"; FAIL=1; }
grep -q 'words' "$work/gaps.err" || { echo "FAIL: an expiry that is no date is not named"; FAIL=1; }

# Two entries for one fingerprint: the last one counts, once. No waivers: nothing is unset.
printf 'waivers:\n  - fingerprint: "x"\n    expires: 2099-01-01\n  - fingerprint: "y"\n  - fingerprint: "x"\n    expires: 2020-01-01\n' > "$work/twice.yml"
twice="$(bash -uc 'source "$1"; waivers_load "$2"; echo "$WAIVER_COUNT $(waivers_status x 2026-09-16) $(waivers_stale y)"
    waivers_load /nonexistent; echo "$WAIVER_COUNT $(waivers_status x 2026-09-16)$(waivers_stale)"' _ "$LIB" "$work/twice.yml" 2>&1 | tr '\n' ' ')"
[ "$twice" = "2 expired x 0 none " ] || { echo "FAIL: repeated and missing waivers: got '$twice'"; FAIL=1; }

# macOS has bash 3.2, without associative arrays and mapfile: a script that uses them fails there.
OLD="$(git grep -nE '(declare|local|typeset) -[a-zA-Z]*A|^[^#]*\b(mapfile|readarray) -' -- 'skills/*.sh' 'hooks/*.sh' 'scripts/*.sh' skills/context/scripts/lib/doctor.py)"
[ -z "$OLD" ] || { echo "FAIL: does not work in the bash of macOS: $OLD"; FAIL=1; }

if [ "$FAIL" -eq 0 ]; then echo "PASS: waiver suppression, expiry, staleness, the ignore warning and the fallback file"; fi
exit "$FAIL"
