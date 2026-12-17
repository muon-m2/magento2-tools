# Shared Findings Schema

The JSON document around the findings, for the emitters and for consumers such as `triage` and `audit`.
Every finding-producing skill emits it: `review`, `security`, `perf-audit`, `upgrade`, `lint`, `marketplace`,
`a11y-audit`, `breeze-compat`, and `audit`, which merges the others into one document.

**To write a finding, read `finding-shape.md` instead**: the finding object, its fields, and the categories
of the skills that dispatch `reviewer`. This file does not repeat them.

## Top-Level Object

```json
{
  "schemaVersion": "1.2",
  "pluginVersion": "{version}",
  "runId": "20260526T142800Z-review-a1b2c3",
  "skill": "review",
  "skillVersion": "{version}",
  "skillVersions": [
    "review@{version}",
    "context@{version}"
  ],
  "outputKind": "review",
  "target": {
    "module": "Acme_OrderS3Export",
    "path": "src/app/code/Acme/OrderS3Export",
    "scope": "module"
  },
  "runAt": "2026-05-26T14:30:00Z",
  "mode": "full",
  "context": {
    "vendor": "Acme",
    "magento_version": "2.4.7-p1",
    "edition": "open-source",
    "php_version": "8.2.15",
    "runner": "docker compose exec -T -u magento php"
  },
  "summary": {
    "total": 12,
    "bySeverity": {
      "critical": 0,
      "high": 1,
      "medium": 4,
      "low": 5,
      "info": 2
    },
    "byCategory": {
      "security": 3,
      "performance": 2,
      "architecture": 4,
      "style": 3
    }
  },
  "findings": [
    { "...": "see finding-shape.md" }
  ],
  "skipped": [
    {
      "check": "PHPStan level 8",
      "reason": "vendor/bin/phpstan not present"
    }
  ],
  "scanner_errors": [
    {
      "scanner": "advisory-scan",
      "stderr": "composer audit produced no output (composer error or no network) — dependency advisories were NOT checked"
    }
  ],
  "tools": {
    "phpcs": "executed",
    "phpstan": "unavailable",
    "phpunit": "executed",
    "xmllint": "executed"
  }
}
```

## Fingerprint

The emitter stamps a required `fingerprint` on each finding: a 64-char sha256 over
`producer|category|subcategory|title|file|normalized-snippet`. Line number and run date
are deliberately excluded so the value survives a patch or a reformat. See
`findings-lib.sh::finding_fingerprint`.

## Top-Level Fields the Emitter Adds

| Field | Required | Notes |
|---|---|---|
| pluginVersion | Yes | Version of this plugin. `null` only when its manifest could not be read. Absent before 1.2. |
| runId | Yes | The run manifest of the run (`run-manifest.md`), from `M2_RUN_ID`. `null` when the report was made outside a recorded run. Absent before 1.2. |
| skill | Yes | `SKILL_NAME` env var; the producing skill identifier. |
| skillVersion | Yes | `SKILL_VERSION` env var. |
| skillVersions | Yes | Array of `name@version` strings — every contributor. |
| outputKind | Yes | `review` \| `security` \| `performance` \| `upgrade` \| `quality` \| `marketplace` \| `accessibility` \| `compatibility` \| `audit` \| `remediation` \| `closure`. Drives output filename + label. |
| target | Yes | `{module, path, scope}`, and `diffRef` in a diff run: the git ref it was compared with. `scope` ∈ `module` \| `site` \| `vendor` \| `diff`. |
| runAt | Yes | ISO-8601 UTC timestamp. |
| mode | Yes | `full` \| `quick` \| `diff`. |
| context | Yes | Subset of `context` JSON pinned at run time. |
| summary | Yes | Aggregated counts by severity and category. |
| findings | Yes | Array; per-skill semantics. |
| skipped | Yes | Array of skipped checks with reason. |
| scanner_errors | Yes | Array of `{scanner, stderr}`; audit reports add `dimension`. One entry per scanner that crashed or degraded. This is how "scanner found nothing" is distinguished from "scanner did not run" — a degraded scanner records here instead of silently emitting an empty findings list. Emit `[]` when every scanner ran cleanly. Asserted by `tests/test-audit-builders.sh`. |
| tools | Yes | Object mapping each CLI tool or scanner to its status: `executed`, `unavailable` (not installed), `skipped` (deliberately not run), or `degraded` (ran, but its result cannot be trusted as clean — e.g. phpcs scanned 0 files, or its output could not be parsed). A `skipped` or `degraded` scanner also records its reason in `scanner_errors`; only an `executed` one stands behind a zero finding count. |

## Per-Skill Category Vocabulary

The producers that run as scripts only. The others are in `finding-shape.md`. A new category needs a row in
`fix-routing.md`; SARIF takes it over without a change.

### upgrade

`deprecation` | `bc_break` | `magento_compat` | `php_compat` | `composer_constraint` |
`removed_class` | `removed_method`

### lint

`style` (phpcs/phpcbf/php-cs-fixer violations) | `complexity` (phpmd) |
`type` (phpstan type errors) | `dead-code` (phpmd/rector dead-code) |
`refactoring` (rector safe/review transforms) |
`surface` (cross-file completeness invariants — an individually-valid file set that is
incomplete as a surface; `subcategory` carries the rule id `SI-nn`, see
`context/scripts/explain-rule.sh` explains it)

### breeze-compat

`requirejs` (requirejs-config.js / inline require([...]) — RequireJS not loaded by Breeze) |
`mixin` (RequireJS mixins — not loaded by Breeze by default) |
`knockout` (Knockout/uiComponent/data-bind — Breeze has no Knockout) |
`jquery-widget` ($.widget / $.mage — needs a Breeze Cash widget or Better Compatibility) |
`magento-init` (data-mage-init / x-magento-init — Breeze supports these; informational) |
`assets` (ships frontend assets but no breeze_* layout / web/css/breeze adapter)

## Remediation-Cycle Output Kinds

Two `outputKind` values carry the triage → remediate → closure cycle. Both reuse the
top-level envelope above; only the additions are documented here.

### `outputKind=remediation`

Emitted by `triage` (the plan) and by `remediate` (the execution report). Each
`findings[]` entry carries the routing decision alongside the finding it came from:

```json
{
  "fingerprint": "a3f9c1…",
  "owner": "extension-point",
  "gate": "batch",
  "batch": 3,
  "routing_rationale": "security/preference-collision → extension-point",
  "status": "routable",
  "source_finding": { "id": "sec-2026-09-16-004", "producer": "security" }
}
```

| Field | Required | Notes |
|---|---|---|
| owner | Yes | Skill that owns the fix, resolved by `context/scripts/route-finding.sh`. |
| gate | Yes | `auto` \| `batch` \| `manual`; see `context/references/fix-routing.md`. |
| batch | No | 1-based sequence number of the batch this item belongs to. Absent for non-routable items. |
| routing_rationale | Yes | The matrix row that decided the owner — routing is never an ad-hoc judgement. |
| status | Yes | `routable` \| `waived` \| `verify-first` \| `unrouted`. |
| source_finding | Yes | `{id, producer}` of the finding in the source document. |

Top-level additions:

| Field | Required | Notes |
|---|---|---|
| batches | Yes | Ordered array of `{seq, owner, gate, fingerprints[]}` — the execution order `remediate` follows. |
| waived | Yes | Findings suppressed by an unexpired waiver, with reason and author. Never counted as closed. |
| verify_first | Yes | Findings whose evidence must be re-verified before any fix is attempted. |
| unrouted | Yes | Findings the matrix has no row for. Reported as data, never silently defaulted to `fix`. |

### `outputKind=closure`

Emitted by `audit --compare=<baseline.json>`. Adds one top-level `closure` object keyed by
fingerprint, plus the two deltas:

| Field | Required | Notes |
|---|---|---|
| closure | Yes | `{closed[], still_open[], waived[], regressed[], skipped[], not_comparable[]}`, each an array of fingerprints. |
| comparison | Yes | `{same_dimensions, baseline_only[], current_only[], failed_in_baseline[], failed_now[]}`: what the two audits cannot be compared on. |
| verdict_delta | Yes | `{from, to}` — the release-readiness verdict before and after. |
| score_delta | Yes | `{from, to}` — the numeric score before and after. |

Both kinds depend on `fingerprint` being stable across runs; that is what lets a decision
taken in one run (a waiver, a closure verdict) still apply in the next.

## SARIF 2.1.0 Mapping

| Schema field | SARIF field |
|---|---|
| skill | tool.driver.name |
| skillVersion | tool.driver.version |
| pluginVersion, runId | runs[].properties, under the same names |
| findings[].id | results[].ruleId |
| findings[].title | results[].message.text (first line) |
| findings[].severity (critical/high) | results[].level = "error" |
| findings[].severity (medium) | results[].level = "warning" |
| findings[].severity (low/info) | results[].level = "note" |
| findings[].evidence[0].file/line | results[].locations[0].physicalLocation |
| findings[].cwe | results[].taxa[].id (taxonomies = CWE) |

## File Naming

`artifact-layout.md` sets the path, the `{category}` and `{kind}` of each skill, and the number that a second
run of the day adds. JSON is `.json`; SARIF has the same path with the `.sarif` extension. All are
anchored under `{output_root}`, never under `{ctx.magento_root}`/`app/code`/a module dir.

## Schema Versioning

Bump `schemaVersion` when:

- Removing or renaming a required field (major: 2.0)
- Changing the semantics of an existing field (major: 2.0)
- Adding a new required field (minor: 1.1)
- Adding a new optional field (no bump)

Skills consuming the JSON must read `schemaVersion` and degrade gracefully on minor-version
mismatch (skip unknown fields). Major-version mismatch is a hard error.

### 1.1

Adds the required per-finding `fingerprint` field and the `remediation` / `closure`
`outputKind` values. A consumer reading a 1.0 document must tolerate a missing
`fingerprint` by computing it itself — `findings-lib.sh::finding_fingerprint` over the
same inputs reproduces exactly what the emitter would have stamped.

### 1.2

Adds the required top-level `pluginVersion` and `runId`. A consumer reading an older document treats both as
unknown. They take no part in the fingerprint, so closure diffs and waivers are unaffected.
