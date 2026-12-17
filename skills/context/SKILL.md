---
name: context
version: 1.16.1
description: >-
  Resolve Magento 2 project context — vendor prefix, edition, Magento version, PHP version,
  shell runner (Docker vs bare PHP), Magento CLI, active theme, and available quality tools.
  Use this skill from every other magento2-* skill to capture a single source of truth for
  project context. Emits a JSON document; caches to .claude/.cache/context.json
  keyed by composer.lock hash. Library skill — consumed by other skills, rarely invoked
  directly by humans.
---

# Magento 2 Context Resolver

Library skill consumed by every skill in this pack. Resolves the project's Magento 2 context once, saves it as
JSON to `.claude/.cache/context.json`, and prints a short summary.

## Core Rules

- **Resolution priority order**: explicit `CLAUDE.md` hint → file/composer probe → tool probe
  → ask the user. Never guess silently.
- **Honest gaps.** If a tool is missing, the field is `null` — never invent a path. The summary shows `null`.
- **Print the summary, not the document.** Run the command below as it is. Do not print the JSON file, and
  do not read the scripts. One field that the summary lacks: read that field from the JSON file.
- **Document the source.** Every resolved value records *where it came from* in
  `resolution_source` so future skills can dispute a wrong value with evidence.
- **Artifact location is the project root.** All `.docs/` artifacts produced by any
  skill in this pack (reviews, audits, blueprints, plans, reports, i18n, deploy logs)
  are written under `{project_root}/.docs/`, where `{project_root}` is the working
  directory the session runs from — the directory that contains `{magento_root}`.
  Never write `.docs/` under `{magento_root}`, `app/code`, or any module directory,
  even if a step changes the shell's cwd. When `magento_root` is `"src"`, `.docs/`
  is a sibling of `src/`, not `src/.docs/`.
  The output root is overridable per run via the `--docs-root=<path>` argument
  (scripts read it as the `DOCS_ROOT` env var); orchestrators such as
  `feature` use it to collect a whole run's artifacts under one
  folder. The category layout, filename scheme, and `--docs-root` recipe are defined
  once in `references/artifact-layout.md`.

## Workflow

1. If the summary is already in the conversation, apply **Reusing the context** below. Usually nothing more is needed.
2. Run the command below from the project root. It resolves, or answers from the cache, and prints the summary.
3. Use the values as `{ctx.<field>}`. Do not resolve any of them again in another way.
4. A field is `null` or looks wrong: read the one reference that covers it, and `resolution_source` in the JSON
   file. If the run needs the value, ask the user, or stop and say what is missing.

```bash
set -o pipefail
bash "${CLAUDE_SKILL_DIR}/scripts/resolve-context.sh" | python3 -I -c '
import json, os, sys
try: c = json.load(sys.stdin)
except ValueError: sys.exit("FAIL: the resolver printed no JSON: the context is not resolved")
def get(k):
    v = c
    for p in k.split("."): v = (v or {}).get(p)
    return v
show = lambda k: k + "=" + json.dumps(get(k), ensure_ascii=False)
tools, why = c["tools"], c["resolution_source"]
print("Context resolved", c["resolvedAt"], "for", os.getcwd(), "- full JSON: .claude/.cache/context.json")
for line in ("vendor vendor_lower magento_root module_dir docs_root execution_mode",
             "edition magento_version distribution_version b2b_version",
             "php_version php_constraint framework_constraint", "runner runner_kind magento_cli composer"):
    print(*map(show, line.split()))
print(show("theme.frontend"), "(%s)" % (get("theme.frontend_source") or "no source"), show("theme.adminhtml"))
print("theme.breeze:", json.dumps({k: v for k, v in (get("theme.breeze") or {}).items() if k in ("installed", "active", "parent")}))
print("tools:", *(k + "=" + v for k, v in tools.items() if v))
print("tools null:", ", ".join(k for k, v in tools.items() if not v) or "none")
for k, v in why.items():
    if v and get(k) is None: print(k, "is null:", v)
'
```

Without `python3`, run `resolve-context.sh` alone: it prints the whole document.

| Field | Reference |
|-------|-----------|
| `vendor` | `references/vendor-resolution.md` |
| `runner`, `runner_kind`, `magento_cli`, `composer` | `references/runner-detection.md` |
| `edition`, `*_version`, `*_constraint` | `references/version-resolution.md` |
| `theme.*` | `references/theme-detection.md` |
| `tools.*` | `references/tool-probe.md` |

Reading the values:

- `magento_root` locates `app/code` and `app/etc`. `docs_root` is beside it, at the project root: never join the two.
- `runner=""` is bare host PHP and is valid. `runner_kind=null` means that no PHP environment was found.
- `magento_version` is the Magento base that APIs and advisories compare with; `distribution_version` is the
  release that is installed. They differ on Mage-OS.
- `theme.frontend` comes with its source in brackets: "unverified" means installed, not proven active.

Other fields, and the whole document: `references/context-schema.md`.

## Reusing the context

Resolve once per conversation. A skill whose Phase 0 needs the context takes the summary that is already there,
runs nothing, and does not print it again. This also holds when one skill calls another.

Run the command again only when:

- **an input changed** since the summary: `composer.lock`, `composer.json`, `CLAUDE.md` or `.claude/m2.json`, by an
  edit, a Composer command, a branch switch or the user; or `M2_MAGENTO_ROOT` or `M2_PHP_CONTAINER`;
- **it is another project:** the path in the first line is not the current project root;
- **the summary is gone**, for example after a compaction, or is older than 24 hours;
- **a value proved wrong**, such as a runner that does not answer or a tool installed since. These are
  not part of the cache key: use `--no-cache`.

In doubt, run it: with nothing changed it answers from the cache.

A subagent does not see the conversation. Put the values it needs in its brief.
Scripts do not reuse a summary: they call `resolve-context.sh` or read the JSON file.

## Cache Invalidation

The resolver returns the cached document only when its `cacheKey` matches: the sha256 of `composer.lock`,
`composer.json`, `CLAUDE.md` and `.claude/m2.json`, and the values of `M2_MAGENTO_ROOT` and `M2_PHP_CONTAINER`.
A lifetime (default 24h; `M2_CACHE_TTL` seconds, `0` disables) bounds how long a key match can serve a stale
*runner*, since runner availability is not part of the key. `--no-cache`, or deleting
`.claude/.cache/context.json`, forces a refresh.

## Inputs

- `--no-cache`: resolve again even when the cache is still valid.
- `M2_MAGENTO_ROOT`, `M2_PHP_CONTAINER`: environment overrides for layout and container.
- `M2_CACHE_TTL`: cache lifetime in seconds, `0` disables the limit.
- `.claude/m2.json` and the project `CLAUDE.md`: committed overrides and hints.

## Outputs

- The summary, printed. The full JSON, saved to `.claude/.cache/context.json`. No other file.

## Reference Files

For this skill: the table in Workflow, and `references/context-schema.md` for the fields.

The rest is shared. The skill or phase that needs one names it; do not read them here.

| Topic | File in `references/` |
|-------|------|
| Names, PHP style, module hygiene, tokens | `naming.md`, `php-coding-style.md`, `module-hygiene.md`, `placeholder-schema.md` |
| Findings | `finding-shape.md` to write one, `findings-schema.md` for emitters, `severity.md`, `fix-routing.md` |
| Artifacts | `artifact-layout.md`, `run-report.md`, `run-manifest.md`, `changelog-format.md`, `skill-versioning.md` |
| Running a skill | `cli-contract.md`, `approval-gate.md`, `execution-modes.md`, `process-skills.md`, `output-budget.md`, `source-of-truth.md` |
| Tests | `tdd-discipline.md`, `runtime-test-tooling.md` |

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/resolve-context.sh` — prints the whole JSON to stdout, for scripts.
- `${CLAUDE_SKILL_DIR}/scripts/probe-tools.sh` — reusable tool-probe helper.
- `${CLAUDE_SKILL_DIR}/scripts/skill-version.sh <skill>…` — fills `{skill_versions}` in report templates.
- `${CLAUDE_SKILL_DIR}/scripts/run-manifest.sh` — creates and appends to a run manifest.
- `${CLAUDE_SKILL_DIR}/scripts/lib/common.sh` — logging, `--help` and version lookup for all scripts.

## Acceptance Criteria

- The summary is in the conversation, and the document it was made from is in `.claude/.cache/context.json`.
- Every value that could not be resolved is `null`. None is guessed.
- Every resolved value names its origin in `resolution_source`.
- A cached document is returned only when its `cacheKey` matches and it is within the lifetime.
- Nothing is written outside `.claude/.cache/`.

## Related Skills

- Every other skill in this pack reads its project facts from here.
- `debug` (snapshot mode): the health of a running instance. This skill reports only its setup.
