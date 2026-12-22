---
name: context
version: 1.19.0
description: >-
  Resolve the Magento 2 project context once: vendor prefix, edition, Magento and PHP version,
  runner (Docker or bare PHP), Magento CLI, theme, quality tools. Library skill: the other
  magento2-tools skills call it. Use it directly only to ask what the project context is.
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
bash "${CLAUDE_SKILL_DIR}/scripts/context-summary.sh"
```

Exit 0: resolved, also when some values are `null`. Exit 1: nothing was resolved, so do not go on with guesses.
Without `python3` it prints the whole document.

| Field | Reference |
|-------|-----------|
| `vendor` | `references/vendor-resolution.md` |
| `runner`, `runner_kind`, `magento_cli`, `composer`, `stack`, `stack_profile` | `references/runner-detection.md` |
| `edition`, `*_version`, `*_constraint` | `references/version-resolution.md` |
| `theme.*` | `references/theme-detection.md` |
| `tools.*` | `references/tool-probe.md`; why one is missing: run `scripts/doctor.sh` |

Reading the values:

- `magento_root` locates `app/code` and `app/etc`. `docs_root` is beside it, at the project root: never join the two.
- `runner=""` is bare host PHP and is valid. `runner_kind=null` means that no PHP environment was found.
- Run `runner` and `magento_cli` from the project root, without `cd`. A container runner works in the Magento root:
  give it paths relative to that root, without `{magento_root}/`. Bare PHP gets paths from the project root.
- `stack` set (docker-magento): work from `stack_profile`, never from the name. Unless `synced_paths` is `["."]`,
  only those paths are shared with the container: `vendor/` and `bin/magento` are then only there (a copy on the
  host may be old), so ask the runner whether a file exists; copy what you write elsewhere with `sync_to`, and get back with `sync_from` what a command
  made there. Xdebug is only in `xdebug_runner`. A stack that is down gives `runner_kind=null`: start it with `start`.
- `magento_version` is the Magento base that APIs and advisories compare with; `distribution_version` is the
  release that is installed. They differ on Mage-OS.
- `theme.frontend` comes with its source in brackets: "unverified" means installed, not proven active.

Other fields, and the whole document: `references/context-schema.md`.

## Reusing the context

Resolve once per conversation. A skill whose Phase 0 needs the context takes the summary that is already there,
runs nothing, and does not print it again. This also holds when one skill calls another.

Run the command again only when:

- **an input changed** since the summary: `composer.lock`, `composer.json`, `CLAUDE.md`, `.claude/m2.json` or a
  Compose file of the stack, by an edit, a Composer command, a branch switch or the user; or `M2_MAGENTO_ROOT` or
  `M2_PHP_CONTAINER`;
- **it is another project:** the path in the first line is not the current project root;
- **the summary is gone**, for example after a compaction, or is older than 24 hours;
- **a value proved wrong**, such as a runner that does not answer or a tool installed since. These are
  not part of the cache key: use `--no-cache`.

In doubt, run it: with nothing changed it answers from the cache.

A subagent does not see the conversation. Put the values it needs in its brief.
Scripts do not reuse a summary: they call `resolve-context.sh` or read the JSON file.

## Cache Invalidation

The resolver returns the cached document only when its `cacheKey` matches: the sha256 of `composer.lock`,
`composer.json`, `CLAUDE.md`, `.claude/m2.json` and the Compose files of a recognised stack, and the values of
`M2_MAGENTO_ROOT` and `M2_PHP_CONTAINER`.
A lifetime (default 24h; `M2_CACHE_TTL` seconds, `0` disables) bounds how long a key match can serve a stale
*runner*, since runner availability is not part of the key. `--no-cache`, or deleting
`.claude/.cache/context.json`, forces a refresh.

## Inputs

- `--no-cache`: resolve again even when the cache is still valid.
- `M2_MAGENTO_ROOT`, `M2_PHP_CONTAINER`: environment overrides for layout and container.
- `M2_CACHE_TTL`: cache lifetime in seconds, `0` disables the limit.
- `.claude/m2.json` and the project `CLAUDE.md`: committed overrides and hints.

## Outputs

- The summary, printed. The full JSON, saved to `.claude/.cache/context.json`.
- `.claude/.cache/wiring.json`, the index of the project's wiring XML, only from the wiring scripts below.

## Reference Files

For this skill: the table in Workflow, and `references/context-schema.md` for the fields.

The rest is shared. The skill or phase that needs one names it; do not read them here.

| Topic | File in `references/` |
|-------|------|
| Names, PHP style, module hygiene, tokens | `naming.md`, `php-coding-style.md`, `module-hygiene.md`, `placeholder-schema.md` |
| Findings | `finding-shape.md` to write one, `findings-schema.md` for emitters, `severity.md`, `fix-routing.md` |
| Artifacts | `artifact-layout.md`, `run-report.md`, `run-manifest.md`, `run-resume.md`, `changelog-format.md`, `skill-versioning.md` |
| Running a skill | `shared-rules.md`, `source-of-truth.md`, `cli-contract.md`, `approval-gate.md`, `execution-modes.md`, `process-skills.md`, `hyva-skills.md`, `output-budget.md` |
| Tests | `tdd-discipline.md`, `runtime-test-tooling.md` |

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/context-summary.sh [--no-cache]` — resolves the context and prints the summary.
- `${CLAUDE_SKILL_DIR}/scripts/resolve-context.sh` — prints the whole JSON to stdout, for scripts.
- `${CLAUDE_SKILL_DIR}/scripts/wiring-query.sh --class='<class>'` — who touches a class, with `file:line`: plugins,
  preferences, arguments, observers. Also `--event=`, `--table=`, `--route=`, `--handle=`, `--topic=`, `--module=`.
- `${CLAUDE_SKILL_DIR}/scripts/task-brief.sh <Vendor_Module> [<class>…]` — one page about a module for a subagent's brief
  (`references/execution-modes.md`, "Subagent dispatch").
- `${CLAUDE_SKILL_DIR}/scripts/explain-rule.sh <rule-id>` — the rule behind a finding: reason, example and owner.
  `--list [prefix]` lists the ids.
- `${CLAUDE_SKILL_DIR}/scripts/theme-preset.sh` — stack, build command and conventions of the storefront theme, with
  the corrections from `.claude/m2/themes/`. Run it, do not read `themes/*.json`.
- `${CLAUDE_SKILL_DIR}/scripts/build-wiring.sh` — builds the index those two use. They update it themselves: run it only
  for the full list of files that could not be read.
- `${CLAUDE_SKILL_DIR}/scripts/doctor.sh [--json] [--baseline | --check]` — one page about the setup: why a tool is
  missing, why this runner, whether overrides and hooks work. Show it as it is. Read `references/doctor.md` only for CI
  or to explain a line.
- `${CLAUDE_SKILL_DIR}/scripts/magerun.sh <command>` — one of four read-only magerun2 commands (`--list`). Never call
  magerun2 in another way.
- `${CLAUDE_SKILL_DIR}/scripts/skill-version.sh <skill>…` — fills `{skill_versions}` in report templates.
- `${CLAUDE_SKILL_DIR}/scripts/run-manifest.sh` — writes a run manifest, lists unfinished runs and checks what changed.
- `${CLAUDE_SKILL_DIR}/scripts/lib/common.sh` — logging, `--help` and version lookup for all scripts.

## Acceptance Criteria

- The summary is in the conversation, and the document it was made from is in `.claude/.cache/context.json`.
- Every value that could not be resolved is `null`. None is guessed.
- Every resolved value names its origin in `resolution_source`.
- A cached document is returned only when its `cacheKey` matches and it is within the lifetime.
- Nothing is written outside `.claude/.cache/`, except the file of `doctor.sh --baseline`.

## Related Skills

- Every other skill in this pack reads its project facts from here.
- `debug` (snapshot mode): the health of a running instance. This skill reports only its setup.
