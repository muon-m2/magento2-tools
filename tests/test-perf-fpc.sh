#!/usr/bin/env bash
# perf-audit finds what keeps public pages out of the full-page cache: cacheable="false" in layout XML,
# no-cache headers in PHP, and pages that a running store does not serve from the cache.
# Also the bug found with it: a module below vendor/ or Test/ was never scanned, and the result was "clean".
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

ROOT="$PWD"
S="$ROOT/skills/perf-audit/scripts"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
cd "$WORK" || exit 1
mkdir "$WORK/cwd"

# scan <path>… — findings as lines "severity subcategory file:line[,line…]" in $WORK/got
scan() {
    bash "$S/static-perf.sh" "$@" > "$WORK/out" 2> "$WORK/err" || fail "static-perf.sh $*: exit $?"
    show "$WORK/out"
}
show() {
    python3 -I - "$1" > "$WORK/got" <<'PY' || fail "unreadable findings in $1"
import json, sys
doc = json.load(open(sys.argv[1]))
for f in doc if isinstance(doc, list) else doc['findings']:
    e = f['evidence']
    print(f['severity'], f['subcategory'], e[0]['file'] + ':' + ','.join(str(x['line']) for x in e))
PY
}
has()  { grep -qxF -- "$1" "$WORK/got" || { fail "$2: no '$1' in:"; sed 's/^/    /' "$WORK/got"; }; }
hasnt() { grep -qF -- "$1" "$WORK/got" && { fail "$2: unexpected '$1' in:"; sed 's/^/    /' "$WORK/got"; }; return 0; }
said() { grep -qF -- "$1" "$WORK/err" || { fail "$2: stderr has no '$1':"; sed 's/^/    /' "$WORK/err"; }; }

# layout <file> [<xml>] — default body: one uncacheable block on line 3
BLOCK='<block class="Acme\Note\Block\Note" name="acme.note" cacheable="false"/>'
layout() {
    mkdir -p "$(dirname "$1")"
    printf '<page>\n<body>\n%s\n</body>\n</page>\n' "${2:-$BLOCK}" > "$1"
}

# --- layout: severity by handle
M=app/code/Acme/Note
L=$M/view/frontend/layout
for h in default default_head_blocks hyva_default breeze_default catalog_product_view catalog_product_view_type_simple \
    hyva_catalog_category_view cms_index_index cms_page_view_id_about catalogsearch_result_index contact_index_index \
    acme_note_index_index customer_logged_in \
    checkout_cart_index hyva_checkout_index_index onestep_checkout_index customer_account_login sales_order_view \
    wishlist_index_index catalog_product_compare_index multishipping_checkout_billing sales_email_order_items \
    review_customer_index; do
    layout "$L/$h.xml"
done
scan "$M"
P='fpc_layout_uncacheable view/frontend/layout'
for h in default default_head_blocks hyva_default breeze_default; do has "critical $P/$h.xml:3" layout; done
for h in catalog_product_view catalog_product_view_type_simple hyva_catalog_category_view cms_index_index \
    cms_page_view_id_about catalogsearch_result_index; do has "high $P/$h.xml:3" layout; done
for h in contact_index_index acme_note_index_index customer_logged_in; do has "medium $P/$h.xml:3" layout; done
[ "$(wc -l < "$WORK/got" | tr -d ' ')" = 13 ] || { fail "layout: expected 13 findings, private pages give none:"; cat "$WORK/got"; }
rm -rf "$L"

# --- layout: what counts
layout "$L/default.xml" '<!-- never use <block cacheable="false"/> here -->'
layout "$L/cms_index_index.xml" '<referenceBlock name="a" cacheable="false"/><block name="b" cacheable="0"/>'
layout "$L/cms_page_view.xml" '<!-- @perf-audit-ignore reason="shown to staff only" -->
<block name="a" cacheable="false"/>'
layout "$L/catalog_category_view.xml" '<!-- @perf-audit-ignore reason="shown to staff only" -->
<block name="a" cacheable="false"/>
<block name="b" cacheable="false">
<block name="c"
  cacheable="false"/></block>'
layout "$L/catalog_product_view.xml" '<!-- @perf-audit-ignore --><block name="a" cacheable="false"/>'
layout "$L/acme_note_list.xml" "<update handle=\"customer_account\"/>$BLOCK"
layout "$M/view/adminhtml/layout/default.xml"
layout "$M/etc/default.xml"
printf '<page><block cacheable="false"></page>\n' > "$L/broken_page.xml"
scan "$M"
has "high $P/catalog_category_view.xml:5,6" "one finding per file, without the justified block"
has "high $P/catalog_product_view.xml:3" "an ignore without a reason"
[ "$(wc -l < "$WORK/got" | tr -d ' ')" = 2 ] || { fail "layout: expected 2 findings:"; cat "$WORK/got"; }
said 'broken_page.xml' "a layout file that cannot be parsed"
said 'WARN' "a layout file that cannot be parsed"
said 'NOT scanned' "a layout file that cannot be parsed"
rm -rf "$M"

# an admin theme in a package of its own
A=vendor/acme/theme-admin
layout "$A/Magento_Backend/layout/default.xml"
printf "<?php\nComponentRegistrar::register(ComponentRegistrar::THEME, 'adminhtml/Acme/backend', __DIR__);\n" > "$A/registration.php"
scan "$A"; hasnt fpc_ "an admin theme"
rm -rf vendor

# --- PHP
php() { mkdir -p "$(dirname "$M/$1")"; printf '<?php\nclass X %s\n{\n%s\n}\n' "${3:-}" "$2" > "$M/$1"; }
CALL='public function execute() { $this->response->setNoCacheHeaders(); }'
php Block/Note.php "$CALL"
php ViewModel/Note.php 'function a($r) { $r->setHeader("Cache-Control", "no-store, no-cache", true); }'
php Observer/Note.php "function a() { header('Cache-Control: no-cache'); }"
php Plugin/Note.php 'function afterGetName($s, $r) { $this->r->setNoCacheHeaders();
 $this->r->setHeader("cache-control", "no-store"); }'
php Controller/Plugin/Note.php 'function afterExecute($s, $r) { $this->r->setNoCacheHeaders(); }'
php Model/Watcher.php "$CALL" 'implements ObserverInterface'
php Controller/Index/Index.php "$CALL"
php Controller/Block/Index.php "$CALL"
php Block/Adminhtml/Note.php "$CALL"
php Model/Note.php "$CALL"
php Block/Comment.php '// do not call $this->response->setNoCacheHeaders();'
php Block/Remote.php 'function a() { $this->curl->addHeader("Cache-Control", "no-cache"); }'
php Block/Pragma.php 'function a($r) { $r->setHeader("Pragma", "no-cache"); }'
php Block/Reason.php '// @perf-audit-ignore reason="only on the preview page"
function a($r) { $r->setNoCacheHeaders(); }'
scan "$M"
for f in Block/Note.php:4 ViewModel/Note.php:4 Observer/Note.php:4 Plugin/Note.php:4,5 Controller/Plugin/Note.php:4 Model/Watcher.php:4; do
    has "high fpc_nocache_header $f" php
done
[ "$(grep -c fpc_ "$WORK/got")" = 6 ] || { fail "php: expected 6 findings:"; cat "$WORK/got"; }
rm -rf "$M"

# --- scope: the path below the scanned directory decides, not the path to it
N='function around'
for t in src/vendor/acme/order-note src/app/code/Acme/Test "Test/it's a checkout/app/code/Acme/Note" app/code/Acme/Note; do
    for d in Model vendor/x Test/Unit; do
        mkdir -p "$t/$d"; printf '<?php\nclass A { %sGet($s, $p) {} }\n' "$N" > "$t/$d/A.php"
    done
    for target in "$t" "$WORK/$t" "$t/"; do
        scan "$target"
        [ "$(cat "$WORK/got")" = "medium around_plugin Model/A.php:2" ] \
            || { fail "scope: $target: expected Model/A.php only:"; cat "$WORK/got"; }
    done
    (cd "$t" && bash "$S/static-perf.sh" .) > "$WORK/out" 2>/dev/null; show "$WORK/out"
    has "medium around_plugin Model/A.php:2" "scope: . in $t"
done
# What a wider scan leaves out, although it is a module, is named.
touch src/app/code/Acme/Test/registration.php
ln -s "$WORK/src/vendor/acme/order-note" src/app/code/Acme/Linked
scan src/app/code
said 'Acme/Test' "a module with the name Test"; said 'Acme/Linked' "a linked module"
printf '<?php\n// caf\351\nclass B { %sGet($s, $p) {} }\n' "$N" > app/code/Acme/Note/Model/B.php
scan app/code/Acme/Note; has "medium around_plugin Model/B.php:3" "a file that is not UTF-8"
# A class may live in a directory named Test. Only what is below such a directory is test code.
mkdir -p app/code/Acme/Note/Controller/Test; cp app/code/Acme/Note/Model/A.php app/code/Acme/Note/Controller/Test/
scan app/code/Acme/Note; has "medium around_plugin Controller/Test/A.php:2" "a production class in Test/"
rm -rf src app Test

# --- site scope includes app/design
layout src/app/code/Acme/Note/view/frontend/layout/default.xml
layout src/app/design/frontend/Acme/shop/Magento_Theme/layout/default.xml
layout src/app/design/adminhtml/Acme/back/Magento_Theme/layout/default.xml
# build <ENV=value…> — run build-findings.sh, findings in got, scanner_errors in err
build() {
    rm -rf docs
    env TARGET_MODULE=site TARGET_PATH=. SCOPE=site SCAN_ROOT=src/app/code DOCS_ROOT=docs REDIS_CLI=no-such-redis \
        "$@" bash "$S/build-findings.sh" > "$WORK/out" 2> "$WORK/log" || fail "build-findings.sh $*: exit $?"
    show "$WORK/out"
    python3 -I - "$WORK/out" > "$WORK/err" <<'PY'
import json, sys
doc = json.load(open(sys.argv[1]))
for e in doc['scanner_errors']: print(e['scanner'], '|', e['stderr'])
ids = [f['id'] for f in doc['findings']]
if len(set(ids)) != len(ids): print('DUPLICATE IDS', ids)
PY
    grep DUPLICATE "$WORK/err" && fail "build-findings.sh: finding ids repeat"
}
build
has "critical fpc_layout_uncacheable Acme/Note/view/frontend/layout/default.xml:3" "site scope"
has "critical fpc_layout_uncacheable src/app/design/frontend/Acme/shop/Magento_Theme/layout/default.xml:3" "site scope"
[ "$(grep -c fpc_ "$WORK/got")" = 2 ] || { fail "site scope: expected 2 findings:"; cat "$WORK/got"; }
build SCOPE=module TARGET_MODULE=Acme_Note TARGET_PATH=src/app/code/Acme/Note
[ "$(wc -l < "$WORK/got" | tr -d ' ')" = 1 ] || fail "module scope: scans more than the module"

# --- live check, with a stub in place of curl
BIN="$WORK/bin"; mkdir "$BIN"
cat > "$BIN/curl" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CURL_LOG"
url="${!#}"
n="$(grep -cF -- "$url" "$CURL_LOG")"
head() { printf 'HTTP/1.1 %s X\r\nServer: x\r\n%s\r\n' "$1" "${2:+x-magento-cache-debug: $2$'\r\n'}"; }
case "$url" in
    *two-hits*)  if [ "$n" -ge 2 ]; then head 200 HIT; else head 200 MISS; fi ;;
    */hit*)      head 200 HIT ;;
    *late-hit*)  if [ "$n" -ge 2 ]; then head 200 HIT; else head 200 UNCACHEABLE; fi ;;
    *uncacheable*) printf 'HTTP/1.1 200 Connection established\r\n\r\n'; head 200 UNCACHEABLE ;;
    *miss*)      head 200 MISS ;;
    *plain*)     head 200 ;;
    *moved*)     head 301 MISS ;;
    *gone*)      head 404 HIT ;;
    *tls*)       echo "curl: secret-in-message" >&2; exit 60 ;;
    *)           exit 7 ;;
esac
SH
chmod +x "$BIN/curl"
export CURL_LOG="$WORK/curl.log"
probe() { : > "$CURL_LOG"; PATH="$BIN:$PATH" bash "$S/fpc-probe.sh" "$@" > "$WORK/out" 2> "$WORK/err"; rc=$?
    [ "$rc" = 0 ] || fail "fpc-probe.sh $*: exit $rc"; show "$WORK/out"; }
calls() { wc -l < "$CURL_LOG" | tr -d ' '; }
none() { [ ! -s "$WORK/got" ] || { fail "$1: unexpected finding:"; cat "$WORK/got"; }; }
H=https://shop.example.com

probe "$H/hit"; none HIT; [ "$(calls)" = 1 ] || fail "HIT: $(calls) requests, expected 1"
[ ! -s "$WORK/err" ] || fail "HIT: a message: $(cat "$WORK/err")"
probe "$H/two-hits"; none "MISS, then HIT"; [ "$(calls)" = 2 ] || fail "MISS, then HIT: $(calls) requests"
probe "$H/late-hit"; none "UNCACHEABLE, then HIT"
probe "$H/uncacheable"; has "high fpc_live_uncacheable (live check):0" UNCACHEABLE
probe "$H/miss"; has "medium fpc_live_miss (live check):0" MISS; [ "$(calls)" = 3 ] || fail "MISS: $(calls) requests"
for word in 'switched off' flush Vary; do grep -q "$word" "$WORK/out" || fail "MISS: the text does not name '$word'"; done
for page in plain moved gone tls refused; do
    probe "$H/$page"; none "$page"; said "$H/$page" "$page"; said 'NOT' "$page"
done
grep -q 'secret-in-message' "$WORK/err" && fail "a curl message is passed on"
probe "$H/tls"; said FPC_INSECURE "a certificate that is not trusted"

# how curl is called
probe "$H/hit?a={1,2}"
args="$(cat "$CURL_LOG")"
case "$args" in '-q '*) ;; *) fail "curl reads ~/.curlrc: $args" ;; esac
case "$args" in *" -- $H/hit?a={1,2}") ;; *) fail "the URL is not the argument after --: $args" ;; esac
for opt in --globoff --max-time '--proto =http,https' '-o /dev/null'; do
    case "$args" in *"$opt"*) ;; *) fail "curl without $opt: $args" ;; esac
done
grep -qE -- '(^| )(-L|--location|-k|--insecure|-b|--cookie)( |$)' "$CURL_LOG" && fail "curl: $args"
FPC_INSECURE=1 probe "$H/hit"; grep -qE -- '(^| )(-k|--insecure)( |$)' "$CURL_LOG" || fail "FPC_INSECURE=1 has no effect"

# secrets, and text that a shell or a terminal would act on
probe "https://joe:pa55word@shop.example.com/miss?token=s3cret&page=2&bare5ecret#fr4gment" "https://joe:pa55word@shop.example.com/moved?token=s3cret"
for s in joe pa55word s3cret bare5ecret fr4gment; do
    grep -q "$s" "$WORK/out" "$WORK/err" && fail "'$s' of the URL is printed"
done
grep -q 'shop.example.com/miss?token=' "$WORK/out" || fail "the report does not say which page it was"
probe "$H/miss\$(touch $WORK/pwned)\`touch $WORK/pwned\`;touch $WORK/pwned"
[ ! -e "$WORK/pwned" ] || fail "text in the URL was executed"
for bad in "file:///etc/passwd" "ftp://joe:pa55word@x/" "-K/etc/passwd" "https://" "shop.example.com" \
    "https://joe:pa55word@x:port/" $'https://shop.example.com/\e[31mhit'; do
    probe "$bad"; none "$bad"; [ "$(calls)" = 0 ] || fail "$bad: was requested"
    said 'NOT' "$bad"
    grep -qE "pa55word|$(printf '\033')" "$WORK/err" && fail "$bad: printed as it is"
done

# several pages in one argument, at most 10, each once
probe "$H/miss1,$H/hit,$H/miss1,$H/miss,2"
[ "$(grep -c miss "$WORK/got")" = 2 ] || { fail "a list of pages:"; cat "$WORK/got" "$CURL_LOG"; }
probe "$(for i in 1 2 3 4 5 6 7 8 9 10 11 12; do printf '%s/hit%s,' "$H" "$i"; done)"
[ "$(calls)" = 10 ] || fail "12 pages: $(calls) requests, expected 10"; said 'NOT' "12 pages"; said '2 ' "12 pages"

# without curl, without pages
source "$ROOT/tests/lib/no-python-path.sh"
make_no_python_path "$WORK/nocurl"; ln -s "$(command -v python3)" "$WORK/nocurl/python3"
PATH="$WORK/nocurl" bash "$S/fpc-probe.sh" "$H/hit" > "$WORK/out" 2> "$WORK/err" || fail "without curl: exit $?"
[ "$(cat "$WORK/out")" = "[]" ] || fail "without curl: $(cat "$WORK/out")"
said 'SKIP' "without curl"; said 'NOT' "without curl"
bash "$S/fpc-probe.sh" > "$WORK/out" 2> "$WORK/err"; [ "$?" = 2 ] || fail "no page: exit is not 2"

# build-findings.sh: only with --runtime and --url
: > "$CURL_LOG"
build PATH="$BIN:$PATH" INCLUDE_RUNTIME=1
said 'fpc-probe | SKIP' "--runtime without --url"; said 'NOT' "--runtime without --url"
build PATH="$BIN:$PATH" FPC_URLS="$H/miss"
said 'fpc-probe | ' "--url without --runtime"; hasnt fpc_live "--url without --runtime"
[ "$(calls)" = 0 ] || fail "the store was asked without --runtime and --url"
build PATH="$BIN:$PATH" INCLUDE_RUNTIME=1 FPC_URLS="$H/miss,$H/uncacheable"
has "medium fpc_live_miss (live check):0" "--runtime --url"
has "high fpc_live_uncacheable (live check):0" "--runtime --url"
grep -q '^fpc-probe' "$WORK/err" && fail "a check that ran is listed as a scanner error"

[ "$FAIL" = 0 ] || exit 1
echo "PASS: perf-audit finds what keeps pages out of the full-page cache"
