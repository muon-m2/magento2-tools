#!/usr/bin/env bash
# i18n extract on a docker-magento project: the Magento CLI runs in the container, in the Magento root.
#
# extract.sh gave the CLI the host path of the module (src/app/code/…), which does not exist there, so
# i18n:collect-phrases failed on every project with a src/ root and the regex scan quietly took over.
# The CLI now gets the path without the root prefix, writes to var/ and the result is read on the host.
# Where the container does not share var/, the file is copied out with the stack's own tool.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

SCRIPT="$PWD/skills/i18n/scripts/extract.sh"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
# shellcheck source=lib/stack-skill-fixture.sh
source tests/lib/stack-skill-fixture.sh
stack_fixture "$WORK"

# bin/magento, in the container only. Like the real one it needs the directory to exist where it runs.
cat > "$BOX/bin/magento" <<'STUB'
#!/usr/bin/env bash
[ "$1" = i18n:collect-phrases ] && [ "$3" = -o ] || exit 1
[ -d "$2" ] || { echo "Specified path doesn't exist"; exit 1; }
printf '"From the CLI","From the CLI"\n' > "$4"
echo 'Dictionary successfully processed.'
STUB
chmod +x "$BOX/bin/magento"
mkdir -p "$BOX/app/code/Acme/Foo/Model"
printf "<?php\n__('From the scan');\n" > "$BOX/app/code/Acme/Foo/Model/Thing.php"

extract() { (cd "$SHOP" && bash "$SCRIPT" src/app/code/Acme/Foo "$@") 2>"$WORK/err" </dev/null; }

# 1. var/ is shared: the CLI's result reaches the host, to stdout and to a file.
[ "$(extract)" = '"From the CLI","From the CLI"' ] || fail "the CLI's phrases were not used: $(cat "$WORK/err")"
grep -q '^bin/magento i18n:collect-phrases app/code/Acme/Foo -o var/' "$BOX_LOG" \
    || fail "the CLI did not get paths relative to the Magento root: $(cat "$BOX_LOG")"
extract "$WORK/out.csv"
[ "$(cat "$WORK/out.csv" 2>&1)" = '"From the CLI","From the CLI"' ] || fail "the output file on the host: $(cat "$WORK/out.csv" 2>&1)"
[ -z "$(ls -A "$BOX/var")" ] || fail "extract left $(ls -A "$BOX/var") in var/"

# 2. A list of modules on stdin: the runner must not eat it.
seen="$(printf 'one\ntwo\n' | while read -r name; do
    (cd "$SHOP" && bash "$SCRIPT" src/app/code/Acme/Foo >/dev/null 2>&1); echo "$name"; done | tr '\n' ' ')"
[ "$seen" = "one two " ] || fail "extract read the caller's stdin, the loop saw: $seen"

# 3. var/ is not shared: the file is copied out, and removed from the container.
rm "$SHOP/src/var"; mkdir "$SHOP/src/var"
python3 -I - "$SHOP/.claude/.cache/context.json" <<'PY'
import json, sys
ctx = json.load(open(sys.argv[1]))
ctx['stack_profile']['synced_paths'] = ['app/code']
json.dump(ctx, open(sys.argv[1], 'w'))
PY
[ "$(extract)" = '"From the CLI","From the CLI"' ] || fail "var/ not shared: the CLI's phrases were not copied out: $(cat "$WORK/err")"
grep -q '^from var/\.i18n-extract' "$SYNC_LOG" || fail "var/ not shared: no copy from the container: $(cat "$SYNC_LOG")"
[ -z "$(ls -A "$BOX/var")$(ls -A "$SHOP/src/var")" ] || fail "var/ not shared: files were left behind"

# 4. The CLI fails: the scan of the host's files takes over, and says so.
printf '#!/usr/bin/env bash\nexit 1\n' > "$BOX/bin/magento"
[ "$(extract | tr -d '\r')" = '"From the scan",""' ] || fail "the regex scan did not take over: $(cat "$WORK/err")"
grep -q 'using the regex scan' "$WORK/err" || fail "a CLI that failed is not mentioned: $(cat "$WORK/err")"

[ "$FAIL" = 0 ] && echo "PASS: i18n extract gives the CLI runner paths and reads its result on the host"
exit "$FAIL"
