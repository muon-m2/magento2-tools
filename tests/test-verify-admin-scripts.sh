#!/usr/bin/env bash
# verify-form.sh and verify-listing.sh name every invalid file, and never say OK about nothing:
# a wrong module path used to print "OK: form XML well-formed and PHP lints clean".
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v php >/dev/null 2>&1 && command -v xmllint >/dev/null 2>&1 || { echo "skip: php or xmllint not on PATH"; exit 77; }

ROOT="${ROOT:-$PWD}"
. tests/lib/no-python-path.sh
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $1"; FAIL=1; }

for kind in form listing; do
    run() { bash "$ROOT/skills/admin-$kind/scripts/verify-$kind.sh" "$@" >"$WORK/out" 2>"$WORK/err" </dev/null; }

    mod="$WORK/$kind/Acme/Faq"
    mkdir -p "$mod/view/adminhtml/ui_component" "$mod/Controller/Adminhtml/Faq" "$mod/Service"
    echo "<$kind/>" > "$mod/view/adminhtml/ui_component/faq_$kind.xml"
    echo '<?php class Index {}' > "$mod/Controller/Adminhtml/Faq/Index.php"
    echo '<?php class Out of scope {' > "$mod/Service/Other.php"

    run "$mod" Faq || fail "$kind: a valid module exits $?"
    [ "$(cat "$WORK/out")" = "OK: $kind XML well-formed and PHP lints clean (Faq)" ] || fail "$kind: said $(cat "$WORK/out")"

    echo '<broken>' > "$mod/view/adminhtml/ui_component/post_$kind.xml"
    echo '<?php class Save {' > "$mod/Controller/Adminhtml/Faq/Save.php"
    echo '<?php class Edit {' > "$mod/Controller/Adminhtml/Faq/Edit.php"
    run "$mod"; [ $? -eq 1 ] || fail "$kind: invalid files do not exit 1"
    for f in "XML INVALID: $mod/view/adminhtml/ui_component/post_$kind.xml" \
             "PHP INVALID: $mod/Controller/Adminhtml/Faq/Save.php" "PHP INVALID: $mod/Controller/Adminhtml/Faq/Edit.php"; do
        grep -qxF "$f" "$WORK/out" || fail "$kind: no line '$f'"
    done
    [ "$(grep -c INVALID "$WORK/out")" = 3 ] || fail "$kind: reports other files too: $(grep INVALID "$WORK/out")"
    grep -q '^    .*[Pp]arse error' "$WORK/out" || fail "$kind: PHP's message is not shown"
    grep -q '^OK' "$WORK/out" && fail "$kind: says OK next to the errors"

    # a missing tool: the files it should check are not called good
    make_no_python_path "$WORK/noxml-$kind"
    cp -R "$mod" "$WORK/$kind/one"; rm "$WORK/$kind/one/view/adminhtml/ui_component/post_$kind.xml" "$WORK/$kind/one/Controller/Adminhtml/Faq/"{Save,Edit}.php
    ln -sf "$(command -v xargs)" "$WORK/noxml-$kind/xargs"
    PATH="$WORK/noxml-$kind" run "$WORK/$kind/one" || fail "$kind: without xmllint, good files: exit $?"
    grep -q '^skip: xmllint' "$WORK/out" || fail "$kind: does not say that xmllint is missing: $(cat "$WORK/out")"
    grep '^OK' "$WORK/out" | grep XML >/dev/null && fail "$kind: calls the XML good without xmllint: $(cat "$WORK/out")"
    rm "$WORK/noxml-$kind/php"
    PATH="$WORK/noxml-$kind" run "$WORK/$kind/one"; [ $? -eq 2 ] || fail "$kind: no tool at all: no exit 2"
    grep -q '^OK' "$WORK/out" && fail "$kind: says OK although nothing was checked"

    run "$WORK/nowhere"; [ $? -eq 2 ] || fail "$kind: a path that does not exist does not exit 2"
    mkdir -p "$WORK/empty"
    run "$WORK/empty"; [ $? -eq 1 ] || fail "$kind: a module without a $kind passes"
    [ ! -s "$WORK/out" ] || fail "$kind: an empty module prints $(cat "$WORK/out")"
done

[ "$FAIL" = 0 ] && echo "PASS: verify-form.sh and verify-listing.sh"
exit "$FAIL"
