# Slow Query Patterns

## Reading the MySQL Slow Log

The slow-log path is configurable and varies across MySQL/MariaDB and Docker images — never
assume `/var/log/mysql/slow.log`. Resolve the real path first, then read it:

```bash
# {sql}: the MySQL client where it reaches the database, with the connection of app/etc/env.php
# (db.connection.default: host, username, password, dbname). Read that file on the host.
#   container runner:  {ctx.runner} env MYSQL_PWD=<password> mysql -h <host> -u <username> <dbname>
#   bare PHP:          MYSQL_PWD=<password> mysql -h <host> -u <username> <dbname>
# Resolve the configured path (and confirm logging is on).
SLOW_LOG=$({sql} -N -e "SHOW VARIABLES LIKE 'slow_query_log_file'" </dev/null | awk '{print $2}')
{sql} -N -e "SHOW VARIABLES LIKE 'slow_query_log'" </dev/null   # ON/OFF
{sql} -N -e "SHOW VARIABLES LIKE 'log_output'" </dev/null       # FILE or TABLE
```

The client runs behind `{ctx.runner}` because, in a container stack, the DB host name resolves only
there and the host may have no client. Run it from the project root. Never guess the user or the
password, and never `mysql` without `-h`: in the PHP container there is no local server.

The log **file** is on the database server, not in the PHP container, so `{ctx.runner} cat` does not
find it. A name without a directory is in the data directory of the server (`SELECT @@datadir`):

```bash
# {db}: the Compose service of the database: {ctx.stack_profile.db_service} when the context has it,
# else the service that runs MySQL or MariaDB in the Compose file. Bare PHP: read the file directly.
docker compose exec -T {db} cat "$SLOW_LOG" > {output_root}/debug/slow.log
```

With `log_output=TABLE` there is no file: `{sql} -e "SELECT start_time, query_time, rows_examined,
sql_text FROM mysql.slow_log ORDER BY query_time DESC LIMIT 50"`. Logging OFF: say so and stop; turning
it on changes server state, so ask first.

Or via `mysqldumpslow` if the database service has it (pass the resolved path):

```bash
docker compose exec -T {db} mysqldumpslow -s t -t 20 "$SLOW_LOG"
```

Reports queries by total time, in descending order.

## Grouping by Signature

The parser replaces literal values with `?`:

```sql
SELECT * FROM catalog_product_entity WHERE entity_id = 12345 AND store_id = 1
-->
SELECT * FROM catalog_product_entity WHERE entity_id = ? AND store_id = ?
```

Group queries with the same signature; report:

- count
- total time
- average time
- max time
- sample full query

## Index Suggestions

For each slow query signature, inspect:

```sql
EXPLAIN <query>;
```

Common findings:

| Symptom                       | Recommendation                                          |
|-------------------------------|---------------------------------------------------------|
| `type: ALL` (full table scan) | Add index on the WHERE column(s)                        |
| `key: NULL`                   | Add index covering WHERE + ORDER BY                     |
| `Extra: Using temporary`      | Consider whether ORDER BY can use the same index        |
| `Extra: Using filesort`       | Index column ordering may be wrong                      |
| `rows: > 100000`              | Query likely needs a different shape, not just an index |

## Magento-Specific Slow Patterns

| Pattern                                     | Fix                                                   |
|---------------------------------------------|-------------------------------------------------------|
| `WHERE entity_id IN (1,2,3,...50K)`         | Chunk the IN list to ≤ 500                            |
| `LEFT JOIN catalog_product_index_*`         | Verify the right index table for store/customer group |
| `ORDER BY rand()`                           | Replace with deterministic ordering                   |
| `WHERE updated_at > NOW() - INTERVAL N DAY` | Add index on `updated_at`                             |
| EAV multi-attribute filter                  | Use flat tables or `catalog_product_index_*`          |

## Slow Query Finding Format

```json
{
  "id": "debug-2026-05-24-slow-001",
  "severity": "medium",
  "category": "slow_query",
  "title": "Slow query: catalog_product_entity full scan (4.2s)",
  "evidence": [
    { "file": "var/log/mysql/slow.log", "line": 1, "snippet": "SELECT ... FROM catalog_product_entity WHERE ..." }
  ],
  "recommendation": "Add an index on (store_id, status) — EXPLAIN shows full table scan.",
  "verification": "Re-run after index; EXPLAIN should show type=ref or type=range, key=new_index."
}
```

## Limitations

- Slow log requires `long_query_time` configuration; default is often 10s, which misses
  the 1-5s queries that matter.
- Slow log only captures queries; not in-PHP processing time.
- A query that's "fast" but called 10K times per request is invisible in slow log —
  use Blackfire for those.
