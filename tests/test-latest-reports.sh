#!/usr/bin/env bash
# context/scripts/latest-reports.sh: the newest report of each subject comes first, and an older run of the
# same subject is left out. With the old one a caller would judge findings that are fixed, or miss new ones.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

SCRIPT="$PWD/skills/context/scripts/latest-reports.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cd "$WORK" || exit 1
mkdir d
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
doc() { # doc <name> <kind> <module> <scope> <runAt>
    printf '{"skill": "%s", "outputKind": "%s", "target": {"module": "%s", "scope": "%s"}, "runAt": "%s"}' \
        "$2" "$2" "$3" "$4" "$5" > "d/$1.json"
}
lists() { # lists <label> <expected names> <argument…>
    local label="$1" want="$2" got; shift 2
    got="$(bash "$SCRIPT" "$@" d 2>err | sed 's|^d/||; s|\.json$||' | tr '\n' ' ')"
    [ "$got" = "${want:+$want }" ] || fail "$label: '$got', expected '$want' $(cat err)"
}
D=2026-07-01
doc Acme_A-audit-$D    audit Acme_A module ${D}T10:00:00Z
doc Acme_A-audit-$D-2  audit Acme_A module ${D}T11:00:00Z
doc Acme_A-audit-$D-10 audit Acme_A module ${D}T12:00:00Z
doc Acme_B-audit-2026-07-03 audit Acme_B module 2026-07-03T09:00:00Z
doc security-site-2026-07-02 security "" site 2026-07-02T09:00:00Z
lists "all" "Acme_B-audit-2026-07-03 security-site-2026-07-02 Acme_A-audit-$D-10"
lists "by module" "Acme_A-audit-$D-10" --module=Acme_A
lists "by scope" security-site-2026-07-02 --scope=site
lists "by kind" "Acme_B-audit-2026-07-03 Acme_A-audit-$D-10" --kind=audit
lists "without a kind" security-site-2026-07-02 --not-kind=audit
lists "nothing matches" "" --module=Acme_None
# Without runAt the number in the name decides: 10 is after 2.
for n in "" -2 -10; do doc "Acme_A-audit-$D$n" audit Acme_A module ""; done
lists "no runAt" "Acme_A-audit-$D-10" --module=Acme_A
# A run that is not finished is left out, and a broken file is named last.
: > d/Acme_A-audit-2026-07-09.json; echo '{"ski' > d/Acme_A-audit-2026-07-08.json
lists "a broken file" "Acme_B-audit-2026-07-03 security-site-2026-07-02 Acme_A-audit-$D-10 Acme_A-audit-2026-07-08"
lists "a broken file, filtered" "Acme_A-audit-$D-10" --module=Acme_A

for args in "" none "--wrong d"; do
    # shellcheck disable=SC2086
    bash "$SCRIPT" $args >out 2>/dev/null </dev/null; [ $? = 2 ] && [ ! -s out ] || fail "'$args' does not exit 2"
done

[ "$FAIL" = 0 ] && echo "PASS: latest-reports names the newest run of each subject"
exit "$FAIL"
