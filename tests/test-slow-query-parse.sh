#!/usr/bin/env bash
# debug/scripts/slow-query-parse.sh: queries that differ only in their values are one group, the groups are
# sorted by total time, and a file that is not a slow log is an error and not "no slow queries".
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v python3 >/dev/null 2>&1 || { echo "SKIP: python3 not found"; exit 77; }

SCRIPT="$PWD/skills/debug/scripts/slow-query-parse.sh"
. tests/lib/no-python-path.sh
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
make_no_python_path "$WORK/nopy"
cd "$WORK" || exit 1
FAIL=0
fail() { echo "FAIL: $*"; FAIL=1; }
run() { bash "$SCRIPT" "$@" >out 2>err </dev/null; rc=$?; }

HEADER='/usr/sbin/mysqld, Version: 8.0.36 (MySQL Community Server - GPL). started with:
Tcp port: 3306  Unix socket: /var/run/mysqld/mysqld.sock
Time                 Id Command    Argument'
entry() { # entry <seconds> <query…>
    printf '# Time: 2026-07-01T10:00:00.000000Z\n# User@Host: shop[shop] @ app [172.18.0.5]  Id: 9\n'
    printf '# Query_time: %s  Lock_time: 0.000010 Rows_sent: 1  Rows_examined: 900\n' "$1"; shift
    printf 'SET timestamp=1782900000;\n'; printf '%s\n' "$@"
}
{
    printf '%s\n' "$HEADER"
    entry 1.5 "SELECT * FROM quote" "WHERE id = 7 AND code = 'abc';"
    printf '%s\n' "$HEADER"   # the server was restarted
    entry 9.25 "use shop;" "UPDATE big SET a = 1;"
    entry 2.5 "SELECT * FROM quote" "WHERE id = 8 AND code = 'xyz';"
} > slow.log
run slow.log
[ "$rc" = 0 ] || fail "exit $rc: $(cat err)"
python3 -I - <<'PY' || fail "wrong groups: $(cat out)"
import json
d = json.load(open('out'))
assert (d['total_distinct_queries'], d['total_logged']) == (2, 3), d
first, second = d['top_20_by_total_time']
assert first['signature'] == 'UPDATE big SET a = ?;' and first['total_time_seconds'] == 9.25, first
assert second['signature'] == 'SELECT * FROM quote WHERE id = ? AND code = ?;', second
assert (second['count'], second['total_time_seconds'], second['avg_time_seconds'], second['max_time_seconds']) == (2, 4.0, 2.0, 2.5), second
PY

# a log without an entry is good news, another file is not
printf '%s\n' "$HEADER" > fresh.log
for f in fresh.log empty.log; do
    [ -e "$f" ] || : > "$f"
    run "$f"
    [ "$rc" = 0 ] && grep -q '"total_logged": 0' out || fail "$f: exit $rc, $(cat out err)"
done
echo '[2026-07-01T10:00:00+00:00] main.ERROR: boom; [] []' > system.log
run system.log
[ "$rc" = 2 ] && [ ! -s out ] && grep -q 'not a MySQL slow query log' err || fail "another file reads as a slow log: exit $rc, $(cat out err)"

run; [ "$rc" = 2 ] || fail "no argument: exit $rc"
run none.log; [ "$rc" = 2 ] || fail "a missing file: exit $rc"
PATH="$WORK/nopy" bash "$SCRIPT" slow.log >out 2>err; rc=$?
[ "$rc" = 3 ] && [ ! -s out ] || fail "without python3: exit $rc, printed $(cat out)"

[ "$FAIL" = 0 ] && echo "PASS: slow-query-parse groups queries and refuses another file"
exit "$FAIL"
