#!/usr/bin/env bash
# module-create/scripts/create-dirs.sh: each surface gets its directories, and wrong input creates nothing.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

SCRIPT="$PWD/skills/module-create/scripts/create-dirs.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/app/code"
cd "$WORK" || exit 1
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
run() { env -u MODULE_DIR -u VERBOSE bash "$SCRIPT" "$@" >out 2>err </dev/null; rc=$?; }

refused() { # refused <exit code> <text on stderr> <argument…>
    local code="$1" text="$2"; shift 2
    run "$@"
    [ "$rc" = "$code" ] || fail "'$*' exits $rc, expected $code"
    grep -qF -- "$text" err || fail "'$*': no '$text' in: $(cat err)"
    [ -z "$(ls -A app/code)" ] || { fail "'$*' created $(find app/code)"; rm -rf app/code/*; }
}
refused 2 Usage Acme
refused 2 VendorName acme Note
refused 2 VendorName ../Acme Note
refused 2 ModuleName Acme order_export
refused 2 ModuleName Acme ../../Out
refused 2 admin-ui Acme Note core admin-ui
refused 2 --force Acme Note core --force
env MODULE_DIR=none bash "$SCRIPT" Acme Note 2>/dev/null; [ $? = 2 ] || fail "a MODULE_DIR that does not exist: no exit 2"

while read -r surface dirs; do
    rm -rf app/code/Acme
    run Acme Note "$surface"
    [ "$rc" = 0 ] || fail "$surface: exit $rc, $(cat err)"
    for d in etc Test/Unit $dirs; do [ -d "app/code/Acme/Note/$d" ] || fail "$surface: no $d"; done
done <<'S'
core
persistence Model/ResourceModel Setup/Patch/Data Api/Data
service_contracts Api/Data Service
admin_config etc/adminhtml
frontend_ui view/frontend/templates ViewModel i18n
rest_api Api/Data Service
graphql Model/Resolver/Mutation Model/Resolver/Batch
cron Cron
queue Model/Consumer Api/Data
i18n i18n
tests Test/Integration
extensions
S
run Acme Note cron
[ "$rc" = 1 ] && [ ! -d app/code/Acme/Note/Cron ] || fail "an existing module without --augment: exit $rc"
echo keep > app/code/Acme/Note/etc/di.xml
run Acme Note cron --augment
[ "$rc" = 0 ] && [ -d app/code/Acme/Note/Cron ] && [ "$(cat app/code/Acme/Note/etc/di.xml)" = keep ] || fail "--augment: exit $rc"

[ "$FAIL" = 0 ] && echo "PASS: create-dirs creates what was asked, and nothing for wrong input"
exit "$FAIL"
