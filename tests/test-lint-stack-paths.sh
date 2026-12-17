#!/usr/bin/env bash
# lint on a docker-magento project: the tools live in the container only and work in the Magento root.
#
# The scripts used to look for vendor/bin on the host (none, or an old copy that bin/setup left), and
# passed the host path with the src/ prefix to the tool in the container. Every scanner then read as
# "unavailable", or scanned a path that does not exist there. Now the runner is asked for the tools, the
# target goes without the root prefix, phpstan's config is found where phpstan runs, and a finding names
# the file as the host has it. A container that works in the project root keeps the path it was given.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

SCRIPTS="$PWD/skills/lint/scripts"
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
WORK="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
# shellcheck source=lib/stack-skill-fixture.sh
source tests/lib/stack-skill-fixture.sh
stack_fixture "$WORK"
stack_php_stub

# --- the tools, in the container only ------------------------------------------------------------
cat > "$BOX/vendor/bin/phpcs" <<'STUB'
#!/usr/bin/env python3
"""One ERROR per PHP file that holds BAD. Lists every file it scanned, like the real JSON report."""
import json, os, sys
targets = [a for a in sys.argv[1:] if not a.startswith('-')]
with open(os.environ['BOX'] + '/phpcs.args', 'a') as fh:
    fh.write(' '.join(sys.argv[1:]) + '\n')
files, errors = {}, 0
for target in targets:
    if not os.path.exists(target):
        print('ERROR: The file "%s" does not exist.' % target)
        sys.exit(3)
    for directory, _dirs, names in os.walk(os.path.realpath(target)):
        for name in names:
            if not name.endswith('.php'):
                continue
            full = os.path.join(directory, name)
            bad = 'BAD' in open(full).read()
            errors += bad
            files[full] = {'errors': int(bad), 'warnings': 0, 'messages': [{
                'message': 'stub: BAD', 'source': 'Stub.Bad', 'severity': 5, 'fixable': True,
                'type': 'ERROR', 'line': 2, 'column': 1}] if bad else []}
print(json.dumps({'totals': {'errors': errors, 'warnings': 0, 'fixable': errors}, 'files': files}))
sys.exit(1 if errors else 0)
STUB
cat > "$BOX/vendor/bin/phpcbf" <<'STUB'
#!/usr/bin/env python3
import os, sys
target = [a for a in sys.argv[1:] if not a.startswith('-')][0]
fixed = 0
for directory, _dirs, names in os.walk(target):
    for name in names:
        full = os.path.join(directory, name)
        text = open(full).read()
        if name.endswith('.php') and 'BAD' in text:
            open(full, 'w').write(text.replace('BAD', 'GOOD'))
            fixed += 1
sys.exit(1 if fixed else 0)
STUB
cat > "$BOX/vendor/bin/phpstan" <<'STUB'
#!/usr/bin/env python3
import json, os, sys
with open(os.environ['BOX'] + '/phpstan.args', 'w') as fh:
    fh.write(' '.join(sys.argv[1:]) + '\n')
target = os.path.realpath(sys.argv[-1])
print(json.dumps({'totals': {'errors': 0, 'file_errors': 1}, 'errors': [], 'files': {
    target + '/Model/Thing.php': {'errors': 1, 'messages': [{'message': 'stub: type', 'line': 3, 'ignorable': True}]}}}))
sys.exit(1)
STUB
chmod +x "$BOX/vendor/bin/"*
# phpstan's config is in the Magento root, which the host does not share.
echo 'parameters: {level: 1}' > "$BOX/phpstan.neon"

MOD_HOST="src/app/code/Acme/Foo"
mkdir -p "$BOX/app/code/Acme/Foo/Model" "$BOX/app/code/Acme/Foo/etc"
printf '<?php\nBAD\n' > "$BOX/app/code/Acme/Foo/Model/Thing.php"
printf '<?php\n' > "$BOX/app/code/Acme/Foo/registration.php"
printf '<?xml version="1.0"?>\n<config><module name="Acme_Foo"/></config>\n' > "$BOX/app/code/Acme/Foo/etc/module.xml"

analyse() { # analyse <label> [VAR=value…]
    local label="$1"; shift
    : > "$BOX_LOG"; rm -f "$BOX/phpcs.args" "$BOX/phpstan.args"
    (cd "$SHOP" && env "$@" TARGET_PATH="$MOD_HOST" SCOPE=module FINDINGS_FILE="$WORK/$label.json" \
        TOOLS_FILE="$WORK/$label.tools.json" TMPDIR="$WORK" bash "$SCRIPTS/run-analysis.sh") \
        >"$WORK/$label.out" 2>"$WORK/$label.err" </dev/null
}
# The expression is one of this file's own literals.
value() { python3 -I -c 'import json, sys; print(eval(sys.argv[2], {"d": json.load(open(sys.argv[1]))}))' "$@" 2>&1; }

# 1. No vendor/ on the host at all.
analyse plain RUNNER=bin/clinotty || fail "run-analysis failed: $(cat "$WORK/plain.err")"
[ "$(value "$WORK/plain.tools.json" 'd["phpcs"] + " " + d["phpstan"]')" = "executed executed" ] \
    || fail "phpcs and phpstan, which only the container has, did not run: $(cat "$WORK/plain.tools.json" "$WORK/plain.err")"
grep -q -- ' app/code/Acme/Foo$' "$BOX/phpcs.args" 2>/dev/null \
    || fail "phpcs did not get the path without the root prefix: $(cat "$BOX/phpcs.args" 2>&1)"
grep -q -- "--ignore=$BOX/app/code/Acme/Foo/vendor/" "$BOX/phpcs.args" 2>/dev/null \
    || fail "the exclude patterns are not anchored at the container's realpath: $(cat "$BOX/phpcs.args" 2>&1)"
grep -q -- '-c ./phpstan.neon app/code/Acme/Foo$' "$BOX/phpstan.args" 2>/dev/null \
    || fail "phpstan did not get the config of the container's Magento root: $(cat "$BOX/phpstan.args" 2>&1)"
[ "$(value "$WORK/plain.json" 'sorted({e["file"] for f in d for e in f["evidence"] if f["id"].startswith(("quality-phpcs", "quality-phpstan"))})')" \
    = "['$MOD_HOST/Model/Thing.php']" ] \
    || fail "findings do not name the file as the host has it: $(value "$WORK/plain.json" '[f["evidence"] for f in d]')"
grep -q 'did not answer\|no config found' "$WORK/plain.err" && fail "unexpected warning: $(cat "$WORK/plain.err")"

# 2. An old copy of vendor/ on the host, as bin/setup leaves it: never used, never looked at.
mkdir -p "$SHOP/src/vendor/bin"
printf '#!/usr/bin/env bash\necho "HOST COPY RAN" >> "%s/host-copy.log"\nexit 1\n' "$WORK" > "$SHOP/src/vendor/bin/phpcs"
chmod +x "$SHOP/src/vendor/bin/phpcs"
analyse stale RUNNER=bin/clinotty
[ "$(value "$WORK/stale.tools.json" 'd["phpcs"]')" = executed ] || fail "with an old host vendor/, phpcs: $(cat "$WORK/stale.tools.json")"
[ -e "$WORK/host-copy.log" ] && fail "the host's old vendor/bin/phpcs was run"
grep -q '^src/vendor' "$BOX_LOG" && fail "a host path of vendor/ reached the container: $(grep '^src/vendor' "$BOX_LOG")"

# 3. The stack is down: say so, and call nothing clean.
analyse down RUNNER="$WORK/no-such-runner"
grep -q 'the runner did not answer' "$WORK/down.err" || fail "a runner that is down is not reported: $(cat "$WORK/down.err")"
[ "$(value "$WORK/down.tools.json" 'd["phpcs"]')" = unavailable ] || fail "a runner that is down: phpcs is $(cat "$WORK/down.tools.json")"

# 4. The fixers: found in the container, given the same path, and the fix is on the host.
(cd "$SHOP" && TARGET_PATH="$MOD_HOST" RUNNER=bin/clinotty bash "$SCRIPTS/apply-fixes.sh") >"$WORK/fix.json" 2>"$WORK/fix.err" </dev/null \
    || fail "apply-fixes failed: $(cat "$WORK/fix.err")"
[ "$(value "$WORK/fix.json" '(d["before"], d["after"], d["resolved"])')" = "(1, 0, 1)" ] \
    || fail "apply-fixes counts: $(cat "$WORK/fix.json" "$WORK/fix.err")"
grep -q GOOD "$SHOP/$MOD_HOST/Model/Thing.php" || fail "the fix did not reach the host file"
[ -s "$SYNC_LOG" ] && fail "a shared path was copied: $(cat "$SYNC_LOG")"

# 5. A target that the container does not share: copied in before the fix and back after it.
mkdir -p "$SHOP/src/extra/Acme/Bar" "$BOX/extra/Acme/Bar"
printf '<?php\nBAD // host\n' > "$SHOP/src/extra/Acme/Bar/New.php"
printf '<?php\n// old copy\n' > "$BOX/extra/Acme/Bar/New.php"
(cd "$SHOP" && TARGET_PATH=src/extra/Acme/Bar RUNNER=bin/clinotty bash "$SCRIPTS/apply-fixes.sh") >"$WORK/fix2.json" 2>"$WORK/fix2.err" </dev/null \
    || fail "apply-fixes on a path that is not shared failed: $(cat "$WORK/fix2.err")"
[ "$(tr '\n' ' ' < "$SYNC_LOG")" = "to extra/Acme/Bar from extra/Acme/Bar " ] || fail "expected a copy in and a copy back, got: $(cat "$SYNC_LOG")"
grep -q 'GOOD // host' "$SHOP/src/extra/Acme/Bar/New.php" || fail "the host file of a path that is not shared was not fixed: $(cat "$SHOP/src/extra/Acme/Bar/New.php")"
(cd "$SHOP" && TARGET_PATH=src/extra/Acme/Bar RUNNER=bin/clinotty FINDINGS_FILE="$WORK/x.json" bash "$SCRIPTS/run-analysis.sh") >/dev/null 2>"$WORK/x.err" </dev/null
grep -q 'is not shared with the container' "$WORK/x.err" || fail "analysing a path that is not shared gives no warning"

# 6. An ordinary container that works in the project root: the path it was given, the tools under src/.
PLAIN="$WORK/plain"
mkdir -p "$PLAIN/src/app/code/Acme/Foo/Model" "$PLAIN/src/vendor/bin" "$PLAIN/.claude/.cache"
printf '<?php\nBAD\n' > "$PLAIN/src/app/code/Acme/Foo/Model/Thing.php"
cp "$BOX/vendor/bin/phpcs" "$PLAIN/src/vendor/bin/phpcs"
printf '#!/usr/bin/env bash\ncat >/dev/null\nPATH="%s:$PATH" exec "$@"\n' "$BOX_BIN" > "$PLAIN/runner"
chmod +x "$PLAIN/runner"
plain_run() {
    rm -f "$BOX/phpcs.args"
    (cd "$PLAIN" && TARGET_PATH=src/app/code/Acme/Foo RUNNER=./runner TOOLS_FILE="$WORK/p.tools.json" FINDINGS_FILE="$WORK/p.json" \
        bash "$SCRIPTS/run-analysis.sh") >/dev/null 2>"$WORK/p.err" </dev/null
    grep -q -- ' src/app/code/Acme/Foo$' "$BOX/phpcs.args" 2>/dev/null || fail "$1: phpcs got $(cat "$BOX/phpcs.args" 2>&1) $(cat "$WORK/p.err")"
    [ "$(value "$WORK/p.tools.json" 'd["phpcs"]')" = executed ] || fail "$1: phpcs is $(cat "$WORK/p.tools.json")"
}
plain_run "no context"
echo '{"runner": "./runner", "runner_kind": "docker-compose", "magento_root": "src"}' > "$PLAIN/.claude/.cache/context.json"
plain_run "a container that works in the project root"

[ "$FAIL" = 0 ] && echo "PASS: lint finds its tools behind the runner, gives them runner paths and reports host paths"
exit "$FAIL"
