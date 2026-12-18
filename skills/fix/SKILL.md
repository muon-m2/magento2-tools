---
name: fix
version: 1.6.0
description: >-
  Fix a Magento 2 bug end to end: reproduce, root cause, approval, minimal patch with a regression
  test. Use when the user reports a defect, error, crash, exception, unexpected behaviour or
  regression, or for one finding (`--from-finding=`). A whole report: remediate. Only looking:
  debug.
---

# Magento 2 Bug Fix

Surgical defect remediation. The user describes a bug; this skill drives reproduction,
root-cause analysis, the minimal fix, a regression test, and review.

## Core Rules

- **TDD is the preferred approach.** Implement every fix test-first (red → green → refactor): write the failing
  regression test, watch it fail for the right reason, then write the minimal production code that makes it pass. Use
  another flow only when the bug is genuinely untestable (regression-test rule below), and document why.
  The shared loop is in `context/references/tdd-discipline.md`.
- **One approval gate.** Do not change any production code until the user approves the
  root cause + proposed fix in Phase 3. A caller can hold that approval: the two exceptions in Phase 3.
- **Dry run.** `--dry-run` ends the run once the RCA is saved and shown, without asking. It creates
  no branch, test or commit, and runs a reproduction only if that changes no state
  (`references/rca-format.md` §"Dry Run").
- **Report-driven entry.** `--from-finding=<report.json>#<finding-id>` pre-fills Phases 1–2 from a diagnosed finding.
  It skips the questions, never the discipline: TDD, minimal change and the regression test still apply. A finding whose
  `confidence` is not `confirmed` must be confirmed by reading its evidence before any test
  is written. Read `references/from-finding.md` before Phase 1 in this case.
- **Minimal change.** The diff must affect only what the bug demands. No surrounding
  cleanup. No refactor. No "while we're here" edits.
- **Regression test required, with two narrow waivers.** Every bug fix produces a test that fails before the fix and
  passes after. The only exceptions: (a) a bug that is provably untestable, such as a third-party gateway outage (try a
  clock injection or a mock first, most bugs can be tested), and (b) a purely config/XML change validated by XSD
  instead. A waiver is recorded in the RCA and confirmed by the user before the fix lands.
- **No scope expansion.** If reproduction or RCA reveals additional bugs, file them as
  separate tasks rather than expanding the current fix.
- **Reproduce first.** If the bug can't be reproduced after 2 attempts, stop and report
  "cannot reproduce" with all evidence collected.
- **Never edit vendor/.** Fix in a project module via plugin/observer/preference. Editing
  `vendor/magento/` or any third-party module is forbidden.
- **Per-task commits.** Each phase that modifies files commits independently with the
  `[bug-fix]` prefix.
- **Coding style.** PER-CS 3.0; where the Magento 2 standard differs, it wins. Gate: `phpcs --standard=Magento2`.
  Do not restyle the code around the fix.
- **Do not hand over the process.** Reproduce, root cause, fix, the test-first loop and the Phase 5 review stay in this
  skill. Never route them through a generic process skill (`superpowers:systematic-debugging`,
  `superpowers:test-driven-development`), also not when it is installed. The reasons: `context/references/process-skills.md`.
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.
- **After a context compaction,** re-read the reference for the phase in progress before continuing.
- **Run record.** Keep the run manifest as `context/references/run-manifest.md` §"Use in a skill" says. Read that section
  in Phase 0.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture `{ctx.vendor}`, `{ctx.runner}`, `{ctx.magento_cli}`,
`{ctx.magento_root}`, `{ctx.tools}`. If `magento_cli` is null, reproduction Phase 2 will
be limited to static log analysis — note this up-front.

**Unfinished run.** First look for one as `context/references/run-manifest.md` §"Find an unfinished run"
says, and ask: continue, start fresh, or stop. The question
names each gate that "continue" would confirm. Nothing else carries one over.

Then ensure work happens on a dedicated branch. If the current branch is the default
(`main`) or a detached HEAD, create `bugfix/{slug}` before any commit. All per-phase
commits land on that branch; the skill never pushes.

### Phase 1 — Collect

1. Parse the user's bug description.
2. **With `--from-finding`:** ask nothing. Record the source report path and finding id in the collection notes, then go
   to step 3. Otherwise ask for what is missing of the following, in one batch, and do not interrupt later:
    - **Symptom**: visible failure?
    - **Trigger**: action that causes it?
    - **Scope**: customer-facing / admin / REST / GraphQL / cron / queue / CLI?
    - **Environment**: production / staging / local; Magento version; module list.
    - **Error**: exact error message or stack trace.
    - **First seen**: date / commit / deploy.
3. Pull relevant log files. **With `--from-finding`,** do this only when the finding's
   category is runtime-class (`controllers`, `cron`, `queue`, `api`, `graphql-auth`,
   `n_plus_one`, `slow_query`); a purely static finding has nothing in `var/log` to find.
   Start with `bash ${CLAUDE_PLUGIN_ROOT}/skills/debug/scripts/errors.sh --since=24h [--module=Vendor_Module]`: it groups
   the errors of all logs and reports, with file and line. Exit 1: it says what was not read. Then, if
   needed, in `{ctx.magento_root}`:
    - `system.log`, `exception.log`, `debug.log` in `var/log/`, and a module log the symptom names.
    - `var/report/**` — recursive, including `var/report/api/`. A report file is often the ONLY
      record of a PHP fatal. Read `references/log-targets.md` before you decode one.
4. Grep logs for the symptom signature. "The error is not in the logs" is no dead end: criticals logged as a string are
   in `system.log`, never in `exception.log`. Then read `debug/references/log-locations.md` §"What to Search When the
   Symptom Is 'No Log Entry'".

Save the initial collection notes to `{output_root}/bug-fixes/{slug}/collect.md`.

### Phase 2 — Reproduce

**With `--from-finding`:** the finding's `verification` string plus its `file:line` evidence *is* the reproduction,
and the 2-attempt rule below does **not** apply, because a static finding has no runtime recipe to attempt. Go straight
to encoding it as the failing test in Phase 4.

1. Identify the entry point (URL / CLI / cron job / queue topic).
2. Build the minimal reproduction recipe — read `references/reproduction-patterns.md` for the recipe of that entry point.
3. Run the reproduction (or hand it to the user if it requires interactive auth).
4. Capture the failure output and any new log entries.
5. If a live reproduction fails twice, do **not** give up yet: encode the defect as a failing automated test from the
   stack trace and the evidence (inject a clock, mock the third party). A failing test is a valid reproduction. Report
   "cannot reproduce" only when neither a live recipe nor a failing test can be produced.

Save the recipe to `{output_root}/bug-fixes/{slug}/reproduction.md`.

### Phase 3 — Root-Cause Analysis (APPROVAL GATE)

1. Follow the stack trace from the entry point through the module(s). Read `references/stack-trace-reading.md` when the
   trace has plugin, observer or preference frames. In `agents` mode give this path-tracing to the read-only `explorer`
   agent and work from its map; name the module and the suspect classes for its task brief (`context/references/execution-modes.md`, also for the
   order of precedence). The default is **auto** (`agents` when the context-budget hook attached a note, else `inline`). The RCA approval gate below always runs in the main conversation.
2. For each frame: is the call legitimate? Does it return the expected value?
3. Identify the first frame where behaviour diverges from intent.
4. Read the surrounding code, `git blame`, and recent commits.
5. Write the RCA per `references/rca-format.md`, from `templates/rca.md`:
    - **Defect location**: `file:line`
    - **Defect description**: what's wrong, in plain English
    - **Why**: history (last-touched commit, original intent)
    - **Proposed fix**: minimal change description (do not write code yet)
    - **Regression test plan**: which test class, what assertion
   More than one defect: read `references/deferred-bugs.md`.
6. Save RCA to `{output_root}/bug-fixes/{slug}/rca.md`.
7. Present RCA. **Wait for explicit approval**, per `context/references/approval-gate.md`.
   **Exception — invoked by `remediate`:** the RCA is still written, but the caller takes ONE approval for the whole
   batch and this skill does not ask again per finding. Invoked standalone, `--from-finding` keeps this gate.
   **Exception — invoked by `feature` from its Phase 6 smoke loop** (`--parent` is a `feature` run, and the caller
   says that the plan is approved): the RCA is still written and shown, but this skill does not ask. The approved
   plan covers the fix of what the feature broke. A fix that changes code outside the modules of that plan still asks.

### Phase 4 — Patch + Regression Test (TDD)

1. **Write the test first (RED).** Add the test under
   `{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Unit/...` (or `Test/Integration/...`
   if the bug requires DB state). Prefer appending a `testRegression{Behaviour}()` method
   to the module's existing test class for that subject; create a new file only when none
   exists, from the matching `templates/regression-test-*.php`. Read `references/regression-test-patterns.md` first
   for the location, the name and the pattern of the bug class.
2. Run the test. **Confirm it fails for the right reason** — the assertion must fail
   with the bug's symptom, not a setup error, fatal, or missing-class error. If the test
   passes before any fix, the test does not capture the bug or the RCA is wrong: stop and
   return to Phase 3 before writing any production code.
3. Apply the minimal patch (GREEN), only the code that the failing assertion needs.
4. Run the test. Confirm it passes.
5. Run the full test suite for the affected module, then the project's static checks
   (`{ctx.tools}` — PHPCS/PHPStan). Confirm no other tests broke and the patch is clean
   (REFACTOR: tidy only the lines you touched, keeping the test green).
6. **License header (required).** Run
   `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module} {Vendor}`.
   It stamps the header on every `.php` that lacks one, so also on the new test, and can be repeated. A new
   `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).
7. Commit per `references/commit-format.md`:
   ```
   [bug-fix] {Module}: {symptom}

   RCA: {output_root}/bug-fixes/{slug}/rca.md
   Files: {list}
   ```

### Phase 5 — Review

1. Invoke `review --diff` on each modified module.
2. Fix every new Critical/High finding that the patch introduced.
3. Re-run tests after each fix.
4. Commit each review-fix as `[bug-fix] {Module}: review fix - {finding}`.

### Phase 6 — Deploy (Optional)

1. If user authorizes deploy: invoke `deploy --env={target}`.
2. After deploy, re-run the original reproduction recipe. Assert success.
3. If smoke fails after deploy, follow `deploy`'s rollback recipe and report.

### Phase 7 — Report

Save report per `templates/report.md` to `{output_root}/bug-fixes/{slug}/report.md`:

- Symptom
- Reproduction recipe (path)
- Root cause (link to RCA)
- Fix description + files changed
- Regression test path
- Review findings remediated
- Deploy result (if Phase 6 ran)
- Severity: the class in `references/rca-format.md` §"Bug Classification". It never gates Phase 6

Optional: open a PR. Same shape as `feature` PR step.

## Edge Cases

A **schema** change (`db_schema.xml`) stops the fix and redirects to `feature --mode=extend`; a **data** repair stays in-skill via `data-migration`.
**Read `references/edge-cases.md` from Phase 1 onward** when the bug is in vendor or core code, spans modules, cannot be
reproduced, or needs a schema, data or config change.

## Inputs

```
/fix "<bug description>" [--module=<Vendor>_<Module>] [--dry-run] [--parent=<run id>] [flags below]
```

Shared flags and old spellings: `context/references/cli-contract.md`. This skill takes no `--yes`.

- `--dry-run` — stop after the RCA; no code, test, branch or commit.
- `--from-finding=<report.json>#<finding-id>` — take the defect from a findings document (`schemaVersion` ≥ 1.1).
- `--module=<Vendor>_<Module>` — constrain RCA to a single module.
- `--log=<path>` — additional log file beyond the defaults.
- `--no-deploy` — skip Phase 6.
- `--severity=critical|high|medium|low` — pre-classify.
- `--agents`, `--inline` — execution mode for the RCA path-tracing.
- `--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

## Outputs

```
{output_root}/bug-fixes/{slug}/          # {fingerprint-short} under --from-finding
├── collect.md      # Phase 1 evidence
├── reproduction.md # Phase 2 recipe
├── rca.md          # Phase 3 RCA
└── report.md       # Phase 7 final report
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

Plus per-task git commits per `references/commit-format.md`.

## Reference Files

- `references/from-finding.md` — before Phase 1, only with `--from-finding`.
- `references/edge-cases.md` — from Phase 1, for the cases under Edge Cases.
- `references/log-targets.md` — Phase 1, for `var/report` files and module logs.
- `references/reproduction-patterns.md` — Phase 2: HTTP, CLI, cron, queue, GraphQL recipes.
- `references/stack-trace-reading.md` — Phase 3, for a trace through plugins, observers or preferences.
- `references/rca-format.md` — Phase 3, and Phase 7 for the bug class.
- `references/deferred-bugs.md` — Phase 3, when there is more than one defect.
- `references/regression-test-patterns.md` — Phase 4: patterns by bug class.
- `references/commit-format.md` — Phase 4, before the first commit.

## Templates

- `templates/rca.md` — Phase 3.
- `templates/regression-test-unit.php`, `regression-test-integration.php`, `regression-test-controller.php` — Phase 4.
- `templates/report.md` — Phase 7.

## Acceptance Criteria

- No production code changed before the root cause and fix were approved.
- The regression test failed with the bug's symptom before the patch and passes after it, or its
  waiver is in the RCA and the user confirmed it.
- The diff holds only what the bug demands, and nothing under `vendor/`.
- The affected module's tests and static checks pass, and `review --diff` left no new Critical or
  High finding open.
- The dossier holds `collect.md`, `rca.md` and `report.md`.
- Every commit has the `[bug-fix]` prefix and sits on a non-default branch. Nothing was pushed.

## Related Skills

| Phase | Skill |
|---|---|
| 0 | `context` |
| 4 | `data-migration` (only when the fix is a data repair) |
| 5 | `review` (with `--diff`) |
| 6 | `deploy` (if user authorizes) |
| (alternative) | `debug` — when reproduction fails and you need to investigate logs/DI graph |

This skill never invokes `module-create` or `feature`.
