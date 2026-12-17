#!/usr/bin/env bash
# runtime-checks.sh — runtime probes for indexer / cache / queue / Redis.
#
# Inputs:
#   MAGENTO_CLI   (default: from CONTEXT_FILE)
#   CONTEXT_FILE  (default: .claude/.cache/context.json)
#   REDIS_CLI     (optional, default: redis-cli). When the host has none, PHP behind the runner asks
#                 the Redis server of the default cache in app/etc/env.php
#   RUNNER, RUNNER_KIND, MAGENTO_ROOT   (default: from CONTEXT_FILE) for that Redis probe
#
# Output: JSON ARRAY of finding objects (same schema as static-perf.sh), so that
# build-findings.sh can merge runtime results the same way it merges static ones.
# Probe raw text is attached to each finding's evidence/description so the LLM pass
# can interpret it. When a probe tool is absent, the array is empty (no findings) —
# build-findings.sh records "didn't run" separately via stderr.
#
# Exits: 0 ok; 2 python3 not found, so no probe ran.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../context/scripts/lib/common.sh
source "${SCRIPT_DIR}/../../context/scripts/lib/common.sh"
m2_handle_help "$@"

command -v python3 >/dev/null 2>&1 || m2_usage_error "python3 not found: the runtime probes did NOT run"

m2_context_default MAGENTO_CLI

REDIS_CLI="${REDIS_CLI:-redis-cli}"

# Indexer status
IDX_OUT=""
if [ -n "${MAGENTO_CLI:-}" ]; then
    IDX_OUT="$(eval "$MAGENTO_CLI indexer:status" 2>/dev/null || true)"
fi

CACHE_OUT=""
if [ -n "${MAGENTO_CLI:-}" ]; then
    CACHE_OUT="$(eval "$MAGENTO_CLI cache:status" 2>/dev/null || true)"
fi

QUEUE_OUT=""
if [ -n "${MAGENTO_CLI:-}" ]; then
    QUEUE_OUT="$(eval "$MAGENTO_CLI queue:consumers:list" 2>/dev/null || true)"
fi

# Redis: redis-cli of the host when there is one. Else PHP asks the server that app/etc/env.php names
# for the default cache, through the runner: in a container stack the cache is a service that only the
# PHP container reaches by name, and the PHP image has the redis extension more often than redis-cli.
REDIS_OUT=""
if command -v "$REDIS_CLI" >/dev/null 2>&1; then
    REDIS_OUT="$($REDIS_CLI INFO stats 2>/dev/null | head -c 2000 || true)"
else
    m2_context_default RUNNER
    m2_context_default RUNNER_KIND
    m2_context_default MAGENTO_ROOT
    case "${RUNNER_KIND:-}" in
        bare|docker-compose|docker-exec|custom)
            # shellcheck disable=SC2206  # RUNNER is a command prefix that word-splits into argv
            redis_argv=($RUNNER php -r '
                $e = @include $argv[1];
                $o = is_array($e) ? ($e["cache"]["frontend"]["default"]["backend_options"] ?? null) : null;
                if (!is_array($o) || empty($o["server"])) { fwrite(STDERR, "no Redis cache in app/etc/env.php"); exit(3); }
                if (!class_exists("Redis")) { fwrite(STDERR, "PHP has no redis extension"); exit(4); }
                try {
                    $r = new Redis();
                    $r->connect((string) $o["server"], (int) ($o["port"] ?? 6379), 3.0);
                    if (!empty($o["password"])) { $r->auth((string) $o["password"]); }
                    // The two counters of the hit rate first: the caller keeps a limited number of lines.
                    $i = (array) $r->info("stats");
                    $first = array_intersect_key($i, ["keyspace_hits" => 1, "keyspace_misses" => 1]);
                    foreach ($first + array_slice(array_diff_key($i, $first), 0, 24, true) as $k => $v) { echo $k, ":", $v, "\n"; }
                } catch (Throwable $t) { fwrite(STDERR, "Redis did not answer: " . get_class($t)); exit(5); }
            ' "$(m2_runner_path "${MAGENTO_ROOT:-.}/app/etc/env.php")")
            redis_err="$(mktemp "${TMPDIR:-/tmp}/runtime-redis.XXXXXX")"
            REDIS_OUT="$("${redis_argv[@]}" </dev/null 2>"$redis_err" | head -c 2000 || true)"
            if [ -z "$REDIS_OUT" ]; then
                m2_skip "runtime-redis: ${REDIS_CLI} is not on the host, and PHP gave no Redis stats: $(head -c 200 "$redis_err" | tr '\n' ' ')"
            fi
            rm -f "$redis_err" ;;
        *) m2_skip "runtime-redis: ${REDIS_CLI} is not on the host and the context has no PHP runner" ;;
    esac
fi

IDX_OUT="$IDX_OUT" CACHE_OUT="$CACHE_OUT" QUEUE_OUT="$QUEUE_OUT" REDIS_OUT="$REDIS_OUT" python3 -I <<'PY'
import json
import os
import sys

# Each probe that produced output becomes one finding carrying the raw probe text.
# Severity is intentionally `info` and confidence `candidate`: this is unparsed
# evidence the LLM pass must interpret and calibrate against the shared severity
# scale (see references/severity-perf.md). Probes whose tool was absent emit no
# finding; build-findings.sh reports that separately so "didn't run" is observable.
PROBES = [
    ('runtime-indexer', 'indexer', 'IDX_OUT',
     'Indexer status snapshot (interpret manually)',
     '`{magento_cli} indexer:status` output. Flag any index in "invalid" or '
     'stuck "processing"; recommend reindex and review update mode.'),
    ('runtime-cache', 'cache', 'CACHE_OUT',
     'Cache type status snapshot (interpret manually)',
     '`{magento_cli} cache:status` output. Flag disabled cache types that should '
     'be enabled in production (full_page, block_html, config).'),
    ('runtime-queue', 'queue', 'QUEUE_OUT',
     'Queue consumers snapshot (interpret manually)',
     '`{magento_cli} queue:consumers:list` output. Cross-check against declared '
     'queue_consumer.xml consumers; flag declared-but-unregistered consumers.'),
    ('runtime-redis', 'cache', 'REDIS_OUT',
     'Redis stats snapshot (interpret manually)',
     'Redis `INFO stats` output. Compute keyspace_hits / (hits+misses); flag '
     'a low hit ratio on a warm cache.'),
]

out = []
fid = 1
for pid, category, env_key, title, recommendation in PROBES:
    raw = os.environ.get(env_key, '')
    lines = raw.splitlines()[-30:]
    if not lines:
        # Tool absent or probe produced nothing — not a finding. Note on stderr so a
        # caller can tell an empty probe ("didn't run") from a clean probe ("found
        # nothing"). build-findings.sh aggregates these into scanner_errors.
        print(f'SKIP: runtime-checks: {pid}: no output (probe tool unavailable or returned nothing)',
              file=sys.stderr)
        continue
    out.append({
        'id': f'perf-audit-runtime-{fid:03d}',
        'severity': 'info',
        'confidence': 'candidate',
        'category': category,
        'subcategory': pid,
        'title': title,
        'description': '\n'.join(lines),
        'evidence': [{'file': '(runtime probe)', 'line': 0,
                      'snippet': (lines[-1] if lines else '')[:200]}],
        'recommendation': recommendation,
        'verification': 'Re-run runtime-checks.sh after remediation; the probe '
                        'snapshot should reflect the corrected state.'
    })
    fid += 1

print(json.dumps(out, indent=2))
PY
