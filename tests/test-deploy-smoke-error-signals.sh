#!/usr/bin/env bash
# deploy/scripts/smoke.sh must check var/log and var/report whatever form a timestamp has.
#
# A log line (or SINCE_TS) without a timezone parsed to a naive datetime. Comparing it with the aware
# window start raised TypeError, the Python step died, and the whole error-signal check was recorded
# as skipped. Magento's logger writes UTC, so a timestamp without a timezone is UTC.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

SCRIPT="$PWD/skills/deploy/scripts/smoke.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0

ROOT="$WORK/store"
mkdir -p "$ROOT/app/etc" "$ROOT/var/log" "$ROOT/var/report"
echo '<?php return [];' > "$ROOT/app/etc/env.php"

# check <since> <log line> <expected error-logs result>
check() {
    local since="$1" line="$2" want="$3" got
    printf '%s\n' "$line" > "$ROOT/var/log/system.log"
    (cd "$WORK" && TZ=America/New_York MODULES=Acme_Probe MAGENTO_CLI='' MAGENTO_ROOT="$ROOT" \
        SINCE_TS="$since" BASE_URL=http://127.0.0.1:9 bash "$SCRIPT") > "$WORK/out.json" 2> "$WORK/err"
    got="$(python3 -I -c '
import json, sys
r = {x["name"]: x["result"] for x in json.load(open(sys.argv[1]))["smoke"]["results"]}
print(r.get("error-logs", "missing:" + r.get("error-signals", "?")), r.get("error-reports", "missing"))
' "$WORK/out.json")"
    [ "$got" = "$want pass" ] || {
        echo "FAIL: since '$since', line '$line': got '$got', expected '$want pass'"
        sed 's/^/    /' "$WORK/err"
        FAIL=1
    }
}

MSG='main.ERROR: boom in Acme\Probe\Model\Thing [] []'
check 2026-07-01T10:00:00Z "[2026-07-01 10:00:05] $MSG" fail
check 2026-07-01T10:00:00Z "[2026-07-01T10:00:05.123456] $MSG" fail
check 2026-07-01T10:00:00Z "[2026-07-01 09:59:55] $MSG" pass
check 2026-07-01T10:00:00Z "[2026-07-01T10:00:05.123456+00:00] $MSG" fail
check 2026-07-01T10:00:00Z "[2026-07-01T12:00:05+02:00] $MSG" fail
check "2026-07-01 10:00:00" "[2026-07-01T10:00:05+00:00] $MSG" fail
check "2026-07-01 10:00:00" "[2026-07-01 09:59:55] $MSG" pass

[ "$FAIL" = "0" ] || exit 1
echo "PASS: smoke error signals accept timestamps with and without a timezone"
