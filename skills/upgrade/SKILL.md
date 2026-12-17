---
name: upgrade
version: 1.3.2
description: >-
  Make a Magento 2 module work with a newer Magento, PHP or framework version: scan for
  deprecations and BC breaks, patch, test, report. Use to bump Magento or PHP support, update
  constraints, or replace deprecated APIs. Coding style only: lint.
---

# Magento 2 Module Upgrade

Bring an existing module up to a newer Magento or PHP target. The change list is
**derived** (from scans), not user-described.

## Core Rules

- **Target before scan.** Always resolve the upgrade target in Phase 1; never scan
  without a concrete target.
- **Auto-fix only known-safe Rector rules** (`references/rector-rule-sets.md`). Manual approval
  required for non-trivial rewrites.
- **Dry run.** `--dry-run` ends the run at Phase 3, after the plan is shown, without asking. It edits
  no module file, runs Rector only with its own `--dry-run`, prints that diff and saves the report. It writes no run record.
- **BC-breaks are documented, not silently fixed.** A BC-break may break callers; surface
  it in `UPGRADE.md` so the consumer knows.
- **Per-task commits.** Each Rector rule run, each manual edit, each BC-break note is its
  own commit. Reverting one shouldn't lose others.
- **Paths behind the runner.** Run `{ctx.runner}` from the project root. A container runner works in the Magento
  root: give it `app/code/{Vendor}/{Module}`, not `{ctx.magento_root}/app/code/…`, and ask it, not the host, whether a
  tool or a config is there. All rules: `context/references/stack-profile.md`.
- **Test before declare-done.** A passing test suite is the gate to Phase 7.
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.
- **Run record.** Keep the run manifest as `context/references/run-manifest.md` §"Use in a skill" says. Read that section
  in Phase 0.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture current Magento + PHP versions, framework constraint,
runner, tools (rector, phpstan, semgrep).

**Unfinished run.** First look for one as `context/references/run-manifest.md` §"Find an unfinished run"
says, and ask: continue, start fresh, or stop. The question
names each gate that "continue" would confirm. Nothing else carries one over.

### Phase 1 — Target Resolution

Determine the upgrade target from the user request:

| Phrase | Resolves to |
|--------|-------------|
| "to Magento 2.4.7" | `magento_target=2.4.7`, keep PHP target |
| "to Magento 2.5" | `magento_target=2.5.0`, may force PHP bump |
| "drop PHP 8.1" | `php_min=8.2`, keep Magento target |
| "compatibility scan" | No target; full report on current code |

State the target explicitly. Ask for clarification if multiple targets fit.

### Phase 2 — Scan

Read `references/magento-version-matrix.md` for a Magento target and `references/php-version-matrix.md` for a PHP target,
only the rows between the two versions. Run scanners in order; record what was available and what wasn't
(`references/scanner-tools.md` has the command and the fallback of each).

| Scanner                                                                                 | Purpose                                               |
|-----------------------------------------------------------------------------------------|-------------------------------------------------------|
| Adobe UCT (`vendor/bin/uct upgrade:check`, edition-gated)                               | First-party compatibility scan                        |
| Rector (core `rector/rector` + hand-listed rules)                                       | Identify rewritable deprecations                      |
| `vendor/bin/phpcs --standard=Magento2` (if `magento/magento-coding-standard` installed) | Magento-specific lints                                |
| Custom AST scan (per `references/deprecation-map.md`)                                   | Removed classes/methods per Magento version           |
| Composer constraint scan                                                                | Detect constraints incompatible with target           |
| PHPStan                                                                                 | Errors that surface only at the new PHP/Magento level |

Emit a **scan report**: each finding categorized as:
- `auto-fixable` (Rector can do it)
- `manual-fixable` (needs human/LLM intervention)
- `bc-break` (caller must update; surfaces an API change)

### Phase 3 — Plan (APPROVAL GATE)

Save the plan, which is the scan report grouped by category with one id per change, to
`{output_root}/runs/{run id}/plan.md`, so that an interrupted run can be continued. A dry run saves only its report.
Present it and wait for approval, per `context/references/approval-gate.md`.

`--yes` pre-approves the known-safe Rector rules only. Every other change in the plan still asks
here; with nothing else in the plan, the run goes on to Phase 4.

The user can opt into `--include-bc-breaks` if they want the skill to attempt automated
BC-break remediation; default is "report only."

### Phase 4 — Apply

- Auto-fixable: run Rector with the relevant rule set (`references/rector-rule-sets.md`). One commit per rule set applied.
- Manual-fixable: edit each file directly. One commit per logical change.
- BC-break: write a note in `UPGRADE.md` (template `templates/upgrade-md.md`, rules `references/bc-break-notification.md`) and
  skip the code change. Fill `{skill_versions}` with the output of
  `bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh upgrade review context`.

### Phase 5 — Test

1. Run unit tests; fix breaks introduced by changes.
2. If module has no tests: invoke `test-generate --types=unit` for the changed
   files before applying further changes.
3. Run integration tests if available; fix breaks.
4. If the module declares `webapi.xml` or `schema.graphqls`: run API tests.

### Phase 6 — Review

Invoke `review --diff` against the pre-upgrade ref. Fix Critical/High
findings.

### Phase 7 — Report

Run the emitter below first, and save the Markdown under the base name it prints:
`{output_root}/upgrades/{Vendor}_{Module}-upgrade-{from}-to-{to}-{date}.md`:
- Scope (versions, modules, scanners run)
- Findings (auto-fixed, manually-fixed, BC-breaks)
- BC-break consumer notice (paste of `UPGRADE.md`)
- Test results
- Recommended next steps

Use `templates/report.md`; fill `{skill_versions}` with the output of
`bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh upgrade review test-generate context`.

The JSON + SARIF siblings: write the findings array to a temp file, per `context/references/findings-schema.md` (category
`deprecation` / `bc_break` / `magento_compat` / `php_compat`, severity per `context/references/severity.md`), then run:

```bash
M2_RUN_ID=<run id> FINDINGS_FILE=<findings.json> TARGET_MODULE=<Vendor_Module> TARGET_PATH=<path> DOCS_ROOT=<output_root> \
OUTPUT_BASENAME=<Vendor>_<Module>-upgrade-<from>-to-<to>-<date> \
bash ${CLAUDE_SKILL_DIR}/scripts/emit-report.sh > /dev/null
```

It saves both files and prints the path on stderr.

Under `--dry-run` the three files hold the scan report, and the Markdown is titled `Dry run`.

## Inputs

```
/upgrade --module=<Vendor>_<Module>[,<Vendor>_<Module>…] --to-magento=2.4.7 --to-php=8.3 [--yes] [--dry-run]
         [--include-bc-breaks] [--no-cache] [--docs-root=<path>] [--parent=<run id>]
```

A bare `<Vendor>_<Module>[,<Module>]` argument works too. Shared flags, old spellings and the limits
of `--yes`: `context/references/cli-contract.md`.
Deprecated and still accepted: `--scan-only` (use `--dry-run`), `--auto-fix` (use `--yes`). Start the reply with `WARN: … is deprecated, use …`.

Flags:
- `--to-magento=X.Y.Z`
- `--to-php=X.Y`
- `--dry-run` — Scan, show the plan, save the report. No edits.
- `--yes` — Pre-approve the known-safe Rector rules. All other changes still ask.
- `--no-cache` — Scan again instead of using the cached scanner output.
- `--include-bc-breaks` — Attempt automated BC-break remediation.
- `--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

## Outputs

```
{output_root}/upgrades/{Vendor}_{Module}-upgrade-{from}-to-{to}-{date}.md
{output_root}/upgrades/{Vendor}_{Module}-upgrade-{from}-to-{to}-{date}.json
{output_root}/upgrades/{Vendor}_{Module}-upgrade-{from}-to-{to}-{date}.sarif
{ctx.magento_root}/app/code/{Vendor}/{Module}/UPGRADE.md   # Consumer notice (always present after upgrade)
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/magento-version-matrix.md` — Phase 2, a Magento target: known BC breaks by Magento version.
- `references/php-version-matrix.md` — Phase 2, a PHP target: known BC breaks by PHP version.
- `references/deprecation-map.md` — Phase 2: deprecated → replacement API mapping.
- `references/rector-rule-sets.md` — Phase 4: Rector sets by Magento version.
- `references/bc-break-notification.md` — Phase 4, a BC-break: how to write UPGRADE.md entries.
- `references/scanner-tools.md` — Phase 2: tool probe catalogue.

## Templates

- `templates/upgrade-md.md` — module-level UPGRADE.md
- `templates/report.md` — upgrade report

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/emit-report.sh` — saves JSON and SARIF (Phase 7).

## Acceptance Criteria

- The target was stated before any scan ran.
- No file was edited before approval at Phase 3, except by known-safe Rector rules under `--yes`.
  `--dry-run` edited nothing.
- Each Rector rule set, manual edit and BC-break note is its own commit.
- Every BC-break has a note in `UPGRADE.md`. None was changed in code unless `--include-bc-breaks`
  was set.
- The test suite passes, and the review of the diff has no open Critical or High finding.
- The Markdown report and its `.json` and `.sarif` siblings exist. The report names each scanner
  that was not available.

## Edge Cases

| Case | Behaviour |
|------|-----------|
| Module has no tests | Phase 5 invokes `test-generate` to generate a smoke test before applying changes; subsequent fixes are validated against it. |
| Rector rule set isn't available | Skip auto-fix; report all findings as manual-fixable. |
| Module composer.json constraints can't accept the target Magento version | Phase 1 stops; user must accept a multi-target strategy or narrow scope. |
| Multi-module upgrade where modules depend on each other | Order topologically; one report per module; share an UPGRADE.md preface. |

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| 5 | `test-generate` (when coverage gaps prevent safe upgrade) |
| 6 | `review --diff` |
