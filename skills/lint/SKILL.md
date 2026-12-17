---
name: lint
version: 1.5.1
description: >-
  Run phpcs (Magento2), phpstan, phpmd, php-cs-fixer and rector over a Magento 2 module or diff,
  apply the safe fixes, list the rest. Use for 'fix coding-standard violations', 'make this pass
  CI'. For a quality review without fixes use review.
---

# Magento 2 Static Analysis

Action skill — runs the project's static-analysis toolchain, applies safe auto-fixes,
and reports residual violations as ranked findings. Unlike `review`
(read-only, architecture-focused), this skill **modifies files** to green the CI gate.

## Core Rules

- **Probe tools via `{ctx.tools}`.** Skip any tool not present. NEVER install anything.
- **Fixers run ONLY after the Phase-2 approval gate.** No file is touched until the user
  approves the fix plan. The gate follows `context/references/approval-gate.md`.
- **Safe transforms only.** `phpcbf` and `php-cs-fixer` are the only auto-applied fixers.
  They are purely mechanical and cannot change observable behaviour.
- **Rector is PROPOSED, not auto-applied.** It runs with `--dry-run` in Phase 2 only. Its proposals are listed for the
  developer, who applies them by hand.
- **Re-run after fixing.** After applying fixes, the analysis gate re-runs and reports
  the residual (manual-only) violations.
- **NEVER edit `vendor/`.** All fixers exclude the `vendor/` directory unconditionally.
- **Coding style.** The gate is `phpcs --standard=Magento2`.
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture `{ctx}` — especially `{ctx.tools}` (which tools are
available) and `{ctx.runner}` (Docker vs bare PHP prefix). Abort with a clear error if
no PHP environment is found (`runner_kind` is `null`).

### Phase 1 — Scope

Determine which files to analyse. Three modes:

| Mode | Trigger |
|------|---------|
| Module | `--module=Acme_OrderExport` or a bare module name / path |
| Diff | `--diff[=<ref>]` (default `origin/main`) — analyse only changed files |
| Explicit files | One or more file paths passed directly |

For module scope the target is the path on the host, `{ctx.magento_root}/app/code/{Vendor}/{Module}`. The scripts
turn it into the path a container runner needs, and the findings name files by the host path again.
Exclude `vendor/`, `generated/`, `var/`, `pub/static/` unconditionally — **anchored at the scan
target** (`<target>/vendor/*`, …), never as free-floating `*/var/*` globs: those match the whole install root, the scanners
check 0 files and the pass reads as clean. The scripts below do this themselves.

### Phase 2 — Analysis Pass + Fix Plan (APPROVAL GATE)

Run every available tool in **read-only / dry-run mode**:

```bash
TARGET_PATH=<path> SCOPE=<module|site|diff> RUNNER="{ctx.runner}" TOOLS_FILE=<temp file> \
bash ${CLAUDE_SKILL_DIR}/scripts/run-analysis.sh
```

Run every script of this skill from the project root. It looks for the tools behind `{ctx.runner}`, where `vendor/` is.
It prints the path of a JSON file with the findings, writes the status of each scanner to `TOOLS_FILE`, and warns on stderr
about a scanner that checked nothing. It also runs the
**surface-invariant** rules (`category: surface`), which need no external tool: they find a surface that is incomplete as a
set, such as a queue topic without a publisher. To explain one, run `bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/explain-rule.sh <subcategory>`. None is
auto-fixable.

Present the fix plan in the form `approval-gate.md` gives, and also show:

- Total violations found per tool
- Which violations are **auto-fixable** (phpcbf, php-cs-fixer); unsure: `references/autofix-safety.md`
- Which violations are **manual-only** (phpstan level errors, phpmd, risky rector, and every
  `surface` finding)
- Estimated residual count after auto-fix
- Every warning of the script: a scanner that degraded checked **nothing**, which is not the same as finding nothing.
- The `tools` status of each scanner — `executed`, `unavailable`, `skipped` or `degraded`. Only an
  `executed` scanner stands behind a zero count; phpcs is `degraded` when its report lists 0 files
  for a target that has PHP files.

**WAIT for the approval before changing any file.** This gate is mandatory, and `--yes` does not
open it.

With `--dry-run` the run asks for no approval and skips Phases 3 and 4. Print the fix plan, the fixer
commands from `DRY_RUN=1 ${CLAUDE_SKILL_DIR}/scripts/apply-fixes.sh`, and the changes they would make:
the same arguments with `phpcs --report=diff` in place of `phpcbf`, and with `--dry-run` added to
`php-cs-fixer fix`. Title the Phase 5 report `Dry run`.

### Phase 3 — Apply Safe Fixes

`TARGET_PATH=<approved path> RUNNER="{ctx.runner}" bash ${CLAUDE_SKILL_DIR}/scripts/apply-fixes.sh` prints the counts before and
after as JSON. It:

1. Runs `phpcbf --standard=Magento2` over the scope (auto-fixes PHPCS style violations).
2. Runs `php-cs-fixer fix` with safe rules if the tool is available.
3. Captures before/after violation counts.
4. Never touches files outside the approved scope; never touches `vendor/`.

### Phase 4 — Verify

Run the Phase 2 command again on the same scope. Report:

- Residual violation count (manual-only findings that remain after auto-fix)
- Delta: violations resolved by auto-fix vs still open
- Confirmation that no new violations were introduced by the fixers
- Confirmation that `vendor/` was not touched

### Phase 5 — Report

1. **JSON and SARIF**, by the script. It scans again, so fixed violations are not in it:

   ```bash
   TARGET_MODULE=<Vendor_Module> TARGET_PATH=<path> SCOPE=<module|site|diff> RUNNER="{ctx.runner}" \
   DOCS_ROOT=<output_root> bash ${CLAUDE_SKILL_DIR}/scripts/build-findings.sh > /dev/null
   ```

   It prints the saved path on stderr: `INFO: emit-json: wrote {path}`. Exit 0: saved, findings or not.
2. **Markdown**, written by you under the printed base name. Sections: scope summary, auto-fix summary (before/after
   counts), residual findings by severity and tool, proposed rector rules (manual action needed), skipped tools.

## Inputs

```
/lint [--module=<Vendor>_<Module>] [--diff[=<ref>]] [--scope=module|site] [--dry-run]
      [--docs-root=<path>] [<files>...]
```

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.
Deprecated: `--diff <ref>`, use `--diff=<ref>`. Start the reply with `WARN: … is deprecated, use …`.

### Tool environment

| Var | Purpose |
|-----|---------|
| `PHPSTAN_CONFIG` | Config passed as `-c`. Auto-discovered nearest-first: `{TARGET_PATH}/phpstan.neon`, then `phpstan-devpath.neon`/`phpstan.neon` beside the target's parent, then the Magento root, then the cwd. **Without a config phpstan loads no bootstrap and no autoloader**, so every framework class reads as unknown — the pass then emits confident false positives that are indistinguishable from real ones. When nothing is found the run still happens, with a warning in `scanner_errors`. |
| `PHPSTAN_MEMORY_LIMIT` | Default `2G`. php.ini's usual 128M makes phpstan crash on a Magento codebase and return an empty, apparently-clean result. |
| `RECTOR_FORCE` | `1` runs rector even on a pairing known to be broken. |

**Rector 1.x is skipped on PHP ≥ 8.5**, where it never prints valid JSON. Rector ^2.5 runs there, and needs
`phpstan/phpstan ^2.2`.

## Outputs

```
{output_root}/quality/{Vendor}_{Module}-quality-{date}.{json,sarif,md}   # module
{output_root}/quality/quality-{scope}-{date}.{json,sarif,md}             # site or diff
```
`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/tool-matrix.md` — Phase 2, to run one tool by hand.
- `references/surface-invariants.md` — only when the surface scan is degraded, or to add a rule.
- `references/autofix-safety.md` — Phase 2, when it is unclear whether a transform is safe.
- `references/ci-integration.md` — only when the user wants this as a CI gate.

## Scripts

In `${CLAUDE_SKILL_DIR}/scripts/`: `run-analysis.sh` (Phases 2 and 4), `apply-fixes.sh` (Phase 3), `build-findings.sh`
(Phase 5). `surface-invariants.sh` runs inside `run-analysis.sh` for one module; for a site or diff run, run it per changed
module.

## Acceptance Criteria

- No file changed before the user approved the fix plan, and none at all with `--dry-run`.
- Only `phpcbf` and `php-cs-fixer` changed files, all inside the approved scope and none under
  `vendor/`. Rector proposals are listed, not applied.
- The analysis re-ran after the fixes, and the report gives the before and after counts.
- Every scanner that was `unavailable`, `skipped` or `degraded` is named. None reads as a clean
  result.
- Markdown, JSON and SARIF exist under `{output_root}/quality/`. The JSON has `outputKind=quality`
  and holds residual findings only.

## Related Skills

| Skill | Relationship |
|-------|-------------|
| `review` | Architecture/quality review WITHOUT fixing — use when you want findings, not fixes |
| `context` | Supplies `{ctx.tools}`, `{ctx.runner}`, `{ctx.magento_root}` |
| `fix` | For defects found during analysis that require RCA rather than a style fix |
| `security` | Deeper security scan beyond coding-standard enforcement |
