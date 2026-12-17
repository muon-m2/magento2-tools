#!/usr/bin/env bash
# A scan that leaves something out must not read as clean. What is skipped is decided by the path inside
# the target: the target itself may be a module named Test, lie below Test/, or be a link. What is left
# out although it could hold findings is named on stderr. perf-audit has its own cases in test-perf-fpc.sh.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

S="$PWD/skills"
WORK="$(mktemp -d)"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
cd "$WORK" || exit 1

# run <command…> — stdout in out, stderr in err, code in rc
run() { "$@" > "$WORK/out" 2> "$WORK/err" </dev/null; rc=$?; }
out()   { grep -qF -- "$1" "$WORK/out" || { fail "$2: no '$1' in:"; head -20 "$WORK/out" | sed 's/^/    /'; }; }
noout() { grep -qF -- "$1" "$WORK/out" && { fail "$2: unexpected '$1'"; grep -F -- "$1" "$WORK/out" | head -3; }; return 0; }
err()   { grep -qF -- "$1" "$WORK/err" || { fail "$2: stderr has no '$1':"; head -20 "$WORK/err" | sed 's/^/    /'; }; }
noerr() { grep -qF -- "$1" "$WORK/err" && { fail "$2: stderr has '$1'"; head -5 "$WORK/err"; }; return 0; }

# module <dir> — the same module, wherever it lies
module() {
    mkdir -p "$1"/{etc,Model,Api,Service,Controller/Adminhtml/Test,Test/Unit,view/frontend/templates/test}
    printf '<?php\n// registration\n' > "$1/registration.php"
    printf '<config><module name="Acme_Note"/></config>\n' > "$1/etc/module.xml"
    printf '<?php\nclass A { function a() { var_dump(__("From Model")); } }\n' > "$1/Model/A.php"
    printf '<?php\nclass OrderHelper { const Q = "SELECT a FROM b"; }\n' > "$1/Model/OrderHelper.php"
    printf '<?php\nclass Send { function a() { return __("From Controller"); } }\n' > "$1/Controller/Adminhtml/Test/Send.php"
    printf '<?php\nclass ATest { function a() { echo __("From Test"); } }\n' > "$1/Test/Unit/ATest.php"
    printf '<img src="x.png">\n' > "$1/view/frontend/templates/a.phtml"
    printf '<img src="x.png">\n' > "$1/view/frontend/templates/test/b.phtml"
}
PLACES=("app/code/Acme/Note" "app/code/Acme/Test" "Test/it's here/Acme/Note" "link")
for p in "${PLACES[@]}"; do [ "$p" = link ] || module "$p"; done
ln -s "$WORK/app/code/Acme/Note" link

for p in "${PLACES[@]}" "$WORK/app/code/Acme/Test" "$WORK/Test/it's here/Acme/Note/"; do
    run bash "$S/test-generate/scripts/coverage-gap.sh" "$p"
    out '"Model/A.php"' "coverage-gap $p"; out '"Controller/Adminhtml/Test/Send.php"' "coverage-gap $p"
    noout 'Test/Unit/ATest.php' "coverage-gap $p"

    run bash "$S/i18n/scripts/extract.sh" "$p"
    out 'From Model' "i18n $p"; out 'From Controller' "i18n $p"; noout 'From Test' "i18n $p"

    run bash "$S/module-create/scripts/verify-created.sh" "$p"
    [ "$rc" = 1 ] || fail "verify-created $p: exit $rc"
    out 'Missing declare(strict_types=1): Model/A.php' "verify-created $p"
    out 'Missing declare(strict_types=1): Controller/Adminhtml/Test/Send.php' "verify-created $p"
    noout 'strict_types=1): Test/' "verify-created $p"
    grep -E 'Helper\* or|Forbidden|raw SQL' "$WORK/out" | grep -q 'ATest.php' && fail "verify-created $p: test code"
    grep 'Helper\* or' "$WORK/out" | grep -q 'Model/OrderHelper.php' || fail "verify-created $p: class names"
    grep 'Forbidden constructs' "$WORK/out" | grep -q 'Model/A.php' || fail "verify-created $p: forbidden constructs"
    grep 'raw SQL' "$WORK/out" | grep -q 'Model/OrderHelper.php' || fail "verify-created $p: raw SQL"

    run bash "$S/a11y-audit/scripts/scan-templates.sh" "$p"
    out 'templates/a.phtml' "a11y $p"; out 'templates/test/b.phtml' "a11y $p"
done
printf '<?php\nparse error here(\n' > app/code/Acme/Note/Model/Broken.php
if command -v php >/dev/null 2>&1; then
    run bash "$S/module-create/scripts/verify-created.sh" link
    out 'PHP syntax error: Model/Broken.php' "verify-created on a link"
fi
rm app/code/Acme/Note/Model/Broken.php

# the other scripts that list the files of a module with find
run bash "$S/context/scripts/add-license-headers.sh" --check --all link Acme
out 'no header: Model/A.php' "license headers on a link"
run bash "$S/review/scripts/discover-module.sh" link; noout 'php: 0' "discover-module on a link"
printf '<?php\nparse error here(\n' > app/code/Acme/Note/Controller/Adminhtml/Broken.php
if command -v php >/dev/null 2>&1; then
    run bash "$S/review/scripts/collect-evidence.sh" link; out 'Errors parsing' "collect-evidence on a link"
    for s in admin-form/scripts/verify-form.sh admin-listing/scripts/verify-listing.sh; do
        run bash "$S/$s" link; [ "$rc" != 0 ] || fail "$s: a broken controller passes when the module is a link"
    done
fi
rm app/code/Acme/Note/Controller/Adminhtml/Broken.php

# --- a site scan
printf '<img src="x.png">\n' > app/code/Acme/Test/Test/Unit/c.phtml
mkdir -p app/code/Acme/Note/view/frontend/web/js/vendor
printf '<img src="x.png">\n' > app/code/Acme/Note/view/frontend/web/js/vendor/v.html
ln -s "$WORK/Test/it's here/Acme/Note" app/code/Acme/Linked
run bash "$S/a11y-audit/scripts/scan-templates.sh" app/code
out 'Acme/Note/view/frontend/templates/a.phtml' "a11y site"; out 'Acme/Test/view/frontend/templates/a.phtml' "a11y site"
noout 'Unit/c.phtml' "a11y site"; noout 'vendor/v.html' "a11y site"
err 'WARN: scan-templates: ' "a11y site"; err 'app/code/Acme/Linked' "a11y site"; err 'js/vendor' "a11y site"
run bash "$S/i18n/scripts/extract.sh" app/code; err 'app/code/Acme/Linked' "i18n site"

# --- marketplace: a production class in a directory named Test needs a header too
run env TARGET_PATH=app/code/Acme/Note bash "$S/marketplace/scripts/check-readiness.sh"
out 'Adminhtml/Test/Send.php' "marketplace"; noout 'Unit/ATest.php' "marketplace"

# --- secret-scan, with each scanner absent
source "$S/../tests/lib/no-python-path.sh"
make_no_python_path "$WORK/plain"; ln -s "$(command -v python3)" "$WORK/plain/python3"
KEY="sk_live_""abcdefghijklmnopqrstuvwx"
secret() { mkdir -p "$(dirname "$1")"; printf "<?php\n\$k = '%s';\n" "$KEY" > "$1"; }
mkdir -p shop/src/app/etc
for f in pub/static/frontend/a.js var/log/a.log generated/code/a.php vendor/acme/a/a.php pub/index.php \
    app/code/Acme/Note/pub/static/b.php app/code/Acme/Note/var/b.php app/code/Acme/Note/Model/b.php; do
    secret "shop/src/$f"
done
ln -s "$WORK/app/code/Acme/Note" shop/src/app/code/Acme/Linked
scan() { run env PATH="$WORK/plain" bash "$S/security/scripts/secret-scan.sh" "$1"; [ "$rc" = 0 ] || fail "secret-scan $1: exit $rc"; }
for p in shop shop/src "$WORK/shop/src"; do
    scan "$p"
    for f in pub/index.php Note/pub/static/b.php Note/var/b.php Note/Model/b.php; do out "$f" "secret-scan $p"; done
    for d in pub/static var generated vendor; do
        noout "src/$d/" "secret-scan $p"
        grep 'INFO: secret-scan: ' "$WORK/err" | grep -qF "src/$d" || { fail "secret-scan $p: $d is not named"; cat "$WORK/err"; }
    done
    err 'WARN: secret-scan: ' "secret-scan $p"; err 'Acme/Linked' "secret-scan $p"
done
scan shop/src/pub; out pub/index.php "secret-scan pub"; noout pub/static "secret-scan pub"
scan shop/src/vendor/acme/a; out a.php "secret-scan of a package below vendor/"
scan shop/src/var; out a.log "secret-scan of var/ itself"
scan shop/src/app/code/Acme/Note/Model/b.php; out Model/b.php "secret-scan of one file"
scan shop/src/app/code/Acme/Note; noerr INFO "secret-scan with nothing left out"
# a scanner that is installed does not follow links either
cp -R "$WORK/plain" "$WORK/leaks"
printf '#!/usr/bin/env bash\nfor a in "$@"; do case "$a" in --report-path=*) echo "[]" > "${a#*=}" ;; esac; done\n' > "$WORK/leaks/gitleaks"
chmod +x "$WORK/leaks/gitleaks"
run env PATH="$WORK/leaks" bash "$S/security/scripts/secret-scan.sh" shop/src
err 'Acme/Linked' "secret-scan with gitleaks"

# --- apply-fixes: the word in a name is fine, everything below a real vendor/ is refused
mkdir -p src/app/code/Acme/{vendorportal,Note} src/vendor/acme/mod src/app/code/Acme/Deep/vendor/x packages/mod
ln -s "$WORK/src/vendor/acme/mod" src/app/code/Acme/InVendor
ln -s "$WORK/packages/mod" src/vendor/acme/path-repo
ln -s "$WORK/src/vendor" libs
mkdir linked-vendor; ln -s "$WORK/packages" linked-vendor/vendor
printf '#!/usr/bin/env bash\necho "$*" >> "%s"\n' "$WORK/fixer.log" > fixer; chmod +x fixer
fix() { : > "$WORK/fixer.log"; run env TARGET_PATH="$1" PHPCBF="$WORK/fixer" PHP_CS_FIXER="$WORK/fixer" "${@:2}" bash "$S/lint/scripts/apply-fixes.sh"; }
for t in src/app/code/Acme/vendorportal "$WORK/src/app/code/Acme/vendorportal" src/app/code/Acme/Note; do
    fix "$t"; [ "$rc" = 0 ] && [ -s fixer.log ] || { fail "apply-fixes $t: exit $rc"; cat err; }
done
for t in src/vendor src/vendor/ src/vendor/acme/mod "$WORK/src/vendor/acme/mod" ./src/app/../vendor/acme/mod src/app/code/Acme/InVendor \
    libs/acme/mod linked-vendor src/vendor/acme/path-repo src/app/code/Acme; do
    fix "$t"; [ "$rc" = 2 ] || fail "apply-fixes $t: exit $rc, expected 2"
    [ ! -s fixer.log ] || fail "apply-fixes $t: a fixer ran"
    err 'refusing' "apply-fixes $t"; err vendor "apply-fixes $t"
done
(cd src/vendor/acme/mod && env TARGET_PATH=. PHPCBF="$WORK/fixer" bash "$S/lint/scripts/apply-fixes.sh") >/dev/null 2>&1
[ "$?" = 2 ] || fail "apply-fixes . inside vendor/: not refused"
# the path as a container sees it
printf '#!/usr/bin/env bash\nif [ "$1" = php ]; then printf /app/vendor/acme/mod; else "$@"; fi\n' > runner; chmod +x runner
fix src/app/code/Acme/Note RUNNER="$WORK/runner"; [ "$rc" = 2 ] && [ ! -s fixer.log ] || fail "apply-fixes: vendor/ in the container: exit $rc"
# a vendor/ further down is left out, and named
fix src/app/code/Acme/Deep; [ "$rc" = 0 ] || fail "apply-fixes Deep: exit $rc"
mkdir -p tree/src/vendor/acme/mod tree/src/app; fix tree
grep -q -- "--ignore=.*$WORK/tree/src/vendor/\*" fixer.log || { fail "apply-fixes tree: src/vendor is not left out"; cat fixer.log; }
err 'tree/src/vendor' "apply-fixes tree"

[ "$FAIL" = 0 ] || exit 1
echo "PASS: skips depend on the path inside the target, and what is left out is named"
