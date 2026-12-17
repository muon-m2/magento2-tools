#!/usr/bin/env bash
# test-generate/scripts/coverage-gap.sh: every class without a unit test is listed once, with its type and
# the place of the missing test. Which directories are test code: test-silent-skips.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

SCRIPT="$PWD/skills/test-generate/scripts/coverage-gap.sh"
. tests/lib/no-python-path.sh
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
make_no_python_path "$WORK/nopy"
cd "$WORK" || exit 1
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
run() { bash "$SCRIPT" "$@" >out 2>err </dev/null; rc=$?; }

# file|type, or "-" when it has a test or needs none
LIST='Service/Price.php|service
Service/Sub/Price.php|-
Model/Note.php|model
Model/Resolver/Note.php|resolver
Model/ResourceModel/Note/Collection.php|model
Plugin/Login.php|plugin
Observer/Save.php|observer
Cron/Clean.php|cron
Controller/Index/Index.php|controller
ViewModel/Note.php|viewmodel
Console/Command/Sync.php|command
Ui/Component/Listing/Column/Actions.php|ui
Setup/Patch/Data/AddNotes.php|setup
Setup/Patch/Data/AddMore.php|-
Setup/Patch/Data/AddOld.php|-
Helper/Data.php|helper
Gateway/Client.php|other
Modeling/Shape.php|other
Api/NoteInterface.php|-
Api/Both.php|api
view/frontend/helper.php|-
etc/config.php|-
.cache/Dump.php|-
rector.php|-
registration.php|-
Service/readme.md|-'
while IFS='|' read -r f kind; do mkdir -p "m/$(dirname "$f")"; echo '<?php' > "m/$f"; done <<< "$LIST"
# The test of the other Price: a name alone does not count, the place does.
mkdir -p m/Test/Unit/Service/Sub; echo '<?php' > m/Test/Unit/Service/Sub/PriceTest.php

mkdir -p m/Test/Integration/Setup/Patch/Data m/Test/Unit/Setup/Patch/Data
echo '<?php' > m/Test/Integration/Setup/Patch/Data/AddMoreTest.php
echo '<?php' > m/Test/Unit/Setup/Patch/Data/AddOldTest.php
printf '<?php\n/** The class that stores notes. */\ninterface NoteInterface\n{\n}\n' > m/Api/NoteInterface.php
printf '<?php\ninterface A {}\nfinal class Both implements A {}\n' > m/Api/Both.php

run m/
[ "$rc" = 0 ] || fail "exit $rc: $(cat err)"
LIST="$LIST" python3 -I - <<'PY' || fail "wrong list: $(cat out)"
import json, os
got = json.load(open('out'))['untested']
want = sorted(tuple(x.split('|')) for x in os.environ['LIST'].splitlines() if not x.endswith('|-'))
assert sorted((x['source'], x['type']) for x in got) == want, want
suite = lambda x: 'Integration' if x['type'] == 'setup' else 'Unit'
assert all(x['expected_test'] == f"Test/{suite(x)}/{x['source'][:-4]}Test.php" for x in got)
PY
run; [ "$rc" = 2 ] || fail "no path: exit $rc"
run nowhere; [ "$rc" = 2 ] && [ ! -s out ] || fail "a missing path: exit $rc"
PATH="$WORK/nopy" bash "$SCRIPT" m >out 2>err; rc=$?
[ "$rc" = 3 ] && [ ! -s out ] || fail "without python3: exit $rc, printed $(cat out)"

[ "$FAIL" = 0 ] && echo "PASS: coverage-gap lists each class without a test once"
exit "$FAIL"
