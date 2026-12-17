#!/usr/bin/env bash
# Scripts that read the project context take it from the caller's CONTEXT_FILE.
#
# Six scripts set CONTEXT_FILE to the default path themselves. A caller with the context elsewhere got
# the settings of another project, or none. tests/test-perf-runtime-checks.sh covers the seventh.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "skip: python3 not on PATH"; exit 77; }

ROOT="$PWD"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }

# No script sets it without looking at the environment first.
while IFS= read -r line; do fail "ignores the caller's CONTEXT_FILE: $line"; done \
    < <(grep -rnE '^[[:space:]]*CONTEXT_FILE=' skills/*/scripts scripts --include='*.sh' \
        | grep -vE 'CONTEXT_FILE="\$(\{CONTEXT_FILE:-|CONTEXT_FILE")')

# Two contexts: "a" at the default path, "b" where CONTEXT_FILE says. The quote in the second path:
# the old code pasted the path into Python source.
OTHER="$WORK/it's here/context.json"
mkdir -p "$WORK/cwd/.claude/.cache" "$WORK/it's here" "$WORK/cwd/vendor"
for p in a b; do
    printf '#!/usr/bin/env bash\necho "used-%s $*" | tee -a "%s/calls"\n' "$p" "$WORK" > "$WORK/cli-$p"
    chmod +x "$WORK/cli-$p"
    mkdir -p "$WORK/cwd/code-$p/Acme/Foo/etc"
    printf '<config><type name="Acme\\T"><plugin name="used-%s" type="P"/></type></config>' "$p" \
        > "$WORK/cwd/code-$p/Acme/Foo/etc/di.xml"
done
context() { printf '{"magento_cli":"%s","runner":"%s","runner_kind":"custom","module_dir":"code-%s","magento_root":"."}' \
    "$WORK/cli-$1" "$WORK/cli-$1" "$1"; }
context a > "$WORK/cwd/.claude/.cache/context.json"
context b > "$OTHER"

# check <script> [args…] — each script names the context it used in its output or in a CLI call
check() {
    local script="$1" want; shift
    for want in a b; do
        : > "$WORK/calls"
        local vars=(MODULES=Acme_Foo BASE_URL=http://127.0.0.1:1 MODULE_DIR=none)
        if [ "$want" = b ]; then vars+=("CONTEXT_FILE=$OTHER"); fi
        (cd "$WORK/cwd" && env -u CONTEXT_FILE -u MAGENTO_CLI -u RUNNER -u RUNNER_KIND "${vars[@]}" \
            PATH="$WORK/stub:$PATH" bash "$ROOT/skills/$script" "$@") >> "$WORK/calls" 2> "$WORK/err"
        grep -q "used-$want" "$WORK/calls" || { fail "$script does not use context $want"; sed 's/^/    /' "$WORK/err"; }
        if [ "$want" = a ]; then other=b; else other=a; fi
        if grep -q "used-$other" "$WORK/calls"; then fail "$script uses context $other, expected $want"; fi
    done
}
# Nothing here may reach the network or the real Composer.
mkdir -p "$WORK/stub"
for tool in curl composer docker redis-cli; do printf '#!/usr/bin/env bash\nexit 1\n' > "$WORK/stub/$tool"; done
chmod +x "$WORK/stub"/*

check deploy/scripts/preflight.sh
check deploy/scripts/smoke.sh
check debug/scripts/snapshot.sh
check debug/scripts/di-walk.sh 'Acme\T'
check debug/scripts/plugin-trace.sh '--method=Acme\T::run'
check i18n/scripts/extract.sh code-a "$WORK/phrases.csv"

[ "$FAIL" = 0 ] || exit 1
echo "PASS: the scripts honour CONTEXT_FILE"
