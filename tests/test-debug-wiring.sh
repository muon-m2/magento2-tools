#!/usr/bin/env bash
# The trace and di modes of debug answer from the wiring index. The commands are run here as debug/SKILL.md
# writes them, against a project whose answers are known: tests/lib/wiring-fixture.sh.
#
# The scripts that these modes used before had three gaps, each a wrong "nothing found": they did not search
# src/vendor, they skipped packages that Composer links into vendor/, and they answered with an empty result
# when there was no Magento root.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }
ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
# shellcheck source=lib/wiring-fixture.sh
source "$ROOT/tests/lib/wiring-fixture.sh"
SKILL="$ROOT/skills/debug/SKILL.md"

# command_of <mode> <option>: the line of the mode's bash block that has the option.
command_of() {
    awk -v mode="### \`$1\`" '$0==mode{m=1;next} m&&/^##/{exit} m&&/^```bash/{b=1;next} b&&/^```/{b=0} m&&b' "$SKILL" \
        | grep -F -- "$2" | head -1
}
# ask <expected exit code> <mode> <option> <value>: runs that line with the value in place of its placeholder
ask() {
    local want="$1" cmd rc; cmd="$(command_of "$2" "$3")"
    if [ -z "$cmd" ]; then fail "debug $2 shows no command with $3"; : > "$WORK/out"; return; fi
    cmd="$(CMD="$cmd" OPT="$3" VALUE="$4" python3 -I -c '
import os, re
cmd, opt = os.environ["CMD"], os.environ["OPT"]
print(re.sub(re.escape(opt) + r"(\x27[^\x27]*\x27|\S+)", lambda m: opt + "\x27" + os.environ["VALUE"] + "\x27", cmd))')"
    CLAUDE_PLUGIN_ROOT="$ROOT" bash -c "$cmd" > "$WORK/out" 2> "$WORK/err"; rc=$?
    [ "$rc" = "$want" ] || { fail "debug $2 $3$4 exits $rc, expected $want"; sed 's/^/    /' "$WORK/err"; }
}
has() { grep -qF -- "$1" "$WORK/out" || { fail "$2: missing $1"; sed 's/^/    /' "$WORK/out"; }; }

# answers <label>: the three kinds of question, each with core, project and linked modules
answers() {
    ask 0 di --class= 'Magento\Catalog\Model\Thing'
    has 'core_first: Magento\Catalog\Plugin\First sortOrder=10' "$1"
    has 'linked: Acme\Linked\Plugin sortOrder=30' "$1"
    has '=> everywhere: disabled' "$1"
    has '$logger = Acme\Logger (object)' "$1"
    ask 0 di --class= 'Magento\Catalog\Api\ThingInterface'
    has 'Acme\Audit\Model\Thing [global] used' "$1"
    ask 0 trace --class= 'Magento\Catalog\Model\Thing::getPrice'
    has 'shop_price: Acme\Shop\Plugin\PricePlugin sortOrder=15' "$1"
    ask 0 trace --event= thing_save_after
    has 'shop_log: Acme\Shop\Observer\Log' "$1"
    has 'shop_old: Acme\Shop\Observer\Old disabled=true' "$1"
}
make_wiring_project "$WORK/p"
cd "$WORK/p" || exit 1
answers 'Magento in the project root'

# An index that is damaged counts as none.
for junk in '' '[]' '{"files":{"a":1}}' '{"code":'; do
    printf '%s' "$junk" > .claude/.cache/wiring.json
    ask 0 trace --event= thing_save_after; has 'shop_log' "a damaged index ($junk)"
done

# Magento in src/: core and Composer packages are in src/vendor.
mkdir "$WORK/outer"; mv "$WORK/p" "$WORK/outer/src"; rm -rf "$WORK/outer/src/.claude"; cd "$WORK/outer" || exit 1
answers 'Magento in src/'

# No Magento root is an error with a message, not "nothing found".
mkdir "$WORK/empty"; cd "$WORK/empty" || exit 1
ask 2 di --class= 'Magento\Catalog\Model\Thing'
grep -q 'no Magento root' "$WORK/err" || fail "no message about the missing root"
ask 2 trace --event= thing_save_after

# A file that cannot be read is named, with exit code 1.
break_wiring_project "$WORK/outer/src"; cd "$WORK/outer" || exit 1
ask 1 di --class= 'Magento\Catalog\Model\Thing'
has 'INCOMPLETE: 2 not fully read' 'unreadable files'

# The references send the reader to the same commands, not to a grep that misses src/vendor and links.
cd "$ROOT" || exit 1
for ref in di-graph-walk event-catalog; do
    grep -q 'wiring-query\.sh' "skills/debug/references/$ref.md" || fail "$ref.md does not name wiring-query.sh"
    grep -nE 'grep -rE?.*(di|events|<type|<event)' "skills/debug/references/$ref.md" && fail "$ref.md still searches with grep"
done

[ "$FAIL" = 0 ] || exit 1
echo "PASS: debug trace and di answer from the wiring index, in every layout"
