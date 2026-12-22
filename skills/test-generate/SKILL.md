---
name: test-generate
version: 1.4.0
description: >-
  Generate tests for an existing Magento 2 module: unit, integration, REST/GraphQL API, JavaScript
  (Jasmine), MFTF. Use when tests are missing or coverage is below a target. Asks before it
  writes. The test for a bug belongs to fix.
---

# Magento 2 Test Generate

Fill the test gap for an existing module. Five test types covered:

| Test type          | When generated                                                                    |
|--------------------|-----------------------------------------------------------------------------------|
| Unit               | For every `Api/`, `Service/`, `Model/`, `Plugin/`, `Observer/`, `Resolver/` class |
| Integration        | For `persistence` modules (schema, repository, data patch round-trips)            |
| API (REST/GraphQL) | For modules declaring `webapi.xml` or `schema.graphqls`                           |
| JS (Jasmine)       | For modules with KO components or RequireJS modules                               |
| MFTF               | For admin UI flows (grid + form CRUD)                                             |

## Core Rules

- **Discovery first.** Before generating, scan the module to know exactly what's missing.
  Do not overwrite existing tests unless `--overwrite` is set.
- **Real assertions only.** Every generated test must contain at least one real assertion.
  Empty stubs and `markTestIncomplete()` calls are forbidden.
- **Static-check every file.** Run `php -l` on every PHP test file, `xmllint` on every
  MFTF file, `node --check` on every JS test before reporting done.
- **No source modification.** This skill is purely additive. If a source class is
  genuinely untestable as written, surface it as a finding and recommend
  `fix` or a refactor task — do not refactor source.
- **Type-safe mocks.** Use `MockObject&InterfaceName` typing on every mock property.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.
- **Source of truth.** Derive output only from the target module's own code, the templates and the references. Never read
  other modules under `app/code`, `vendor/` or Magento core to learn how something is done. Fetch the official Adobe
  docs only when uncertain.
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture vendor, runner, tools (phpunit, node, mftf).

### Phase 1 — Discovery

Per module, `bash ${CLAUDE_SKILL_DIR}/scripts/coverage-gap.sh <module-path>` prints the gaps as JSON. Identify:

- Source classes lacking tests, with their type. A setup patch needs an integration test. Pure data containers
  and constants-only classes need none (`references/test-types.md`)
- Coverage gap from latest Clover/JUnit reports (if present in `var/log/`)
- Surfaces warranting non-unit tests (persistence → integration, rest_api/graphql → API,
  frontend_ui with RequireJS or KO → Jasmine, admin_ui → MFTF)
- Storefront on Hyva (`{ctx.theme.frontend}` or its chain): Alpine templates have no Jasmine test. When the project has
  Playwright and the session lists `hyva-playwright-test`, plan browser tests with it, type `playwright`, in the
  project's own Playwright directory. Otherwise list those templates as uncovered with the reason. Never install Playwright

Read `references/test-types.md` when the type is not clear, and `references/coverage-rules.md` with `--target-coverage`.
Produce a **test plan**: each missing test by type with the source it targets.

### Phase 2 — Approval (APPROVAL GATE)

Present the test plan and wait for approval, per `context/references/approval-gate.md`. The user can
restrict via `--types=unit,api`.

`--dry-run` ends the run here, without asking. The plan then lists each test file it would create, or
replace under `--overwrite`.

### Phase 3 — Generate

For each missing test, use the matching template from `templates/`. Read the reference of a test type before its first
test, and only for the types in the approved plan.

#### Unit — `references/unit-test-patterns.md`

- Mock all constructor dependencies with `createMock()` + `MockObject&Interface`.
- For each public method: at least one happy-path test + one error-path test.
- For methods with significant branches: one test per branch.

#### Integration — `references/integration-patterns.md`

- Schema test: tables exist, columns match.
- Repository test: save → get → list → delete round-trip.
- Data patch test: run patch in isolated DB; assert seeded rows.

#### REST API — `references/api-test-patterns.md`

- Per route in `webapi.xml`: 200 (auth'd happy path) + 401 (unauth) + 400 (bad input).

#### GraphQL — `references/api-test-patterns.md`

- Per query/mutation: positive shape + auth fail + input error.

#### Jasmine — `references/js-test-patterns.md`

- For each KO component / RequireJS module: instantiation test + at least one public-API
  test.

#### MFTF — `references/mftf-patterns.md`

- For each admin grid: list-render + add-new + edit + delete flows.

#### Playwright, Hyva only — `context/references/hyva-skills.md`

- `hyva-playwright-test` gives the selectors and waits. Approval, assertions and report stay with this skill. Per Alpine
  component: it renders, and its main interaction changes what the shopper sees.

### Phase 4 — Verify

- `php -l` on every PHP test file.
- `node --check` on every JS test file.
- `xmllint --noout` on every MFTF XML file.
- Playwright: `npx playwright test --list` on the new files; run them only against a local store.
- Read `references/running-tests.md` before the first run: paths behind the runner, the config of each suite, what
  to do in a container that shares only part of the project.
- Run unit tests via `{ctx.runner} vendor/bin/phpunit {paths}`. Fix failures.
- Run integration and API tests when their config is there. If not, say so: never call a test passed that did not run.
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module} {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).

### Phase 5 — Report

Write to `{output_root}/tests/{Vendor}_{Module}-coverage-{date}.md`:

- Approval of the test plan
- Tests generated (count per type)
- Source classes now covered
- Source classes still uncovered (with reason)
- Updated coverage % (if measurable)
- Skill versions

## Inputs

```
/test-generate --module=<Vendor>_<Module> [--types=unit,integration,api,js,mftf,playwright] [--target-coverage=80]
               [--missing-only] [--overwrite] [--dry-run] [--docs-root=<path>]
```

A bare `<Vendor>_<Module>` argument works too. Shared flags and old spellings:
`context/references/cli-contract.md`. This skill takes no `--yes`.

| Flag                | Default        | Meaning                                     |
|---------------------|----------------|---------------------------------------------|
| `--types`           | all applicable | Restrict to specific test types             |
| `--target-coverage` | 80             | Abort if generated tests can't reach target |
| `--missing-only`    | on             | Generate only for classes without any test  |
| `--overwrite`       | off            | Re-generate even where tests exist          |
| `--dry-run`         | off            | Stop after the test plan; write nothing     |
| `--docs-root`       | unset          | Where reports go, see `{output_root}` in Outputs |

## Outputs

```
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Unit/...
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Integration/...
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Api/...
{ctx.magento_root}/app/code/{Vendor}/{Module}/view/.../web/js/test/...
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Mftf/...

{output_root}/tests/{Vendor}_{Module}-coverage-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/test-types.md` — when each type is required.
- `references/unit-test-patterns.md` — per source-class-type unit test template.
- `references/integration-patterns.md` — DB fixtures, isolation, annotations.
- `references/api-test-patterns.md` — REST + GraphQL fixtures.
- `references/js-test-patterns.md` — Jasmine + RequireJS + KO patterns.
- `references/mftf-patterns.md` — MFTF section/page/test structure.
- `references/coverage-rules.md` — 80% target, exceptions, exemptions.
- `references/running-tests.md` — Phase 4: test paths behind the runner, suite configs, coverage command.
- `context/references/hyva-skills.md` — only when Playwright tests for a Hyva storefront are planned.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

Templates reuse the test skeletons created in `module-create/templates/`
(test-controller.php, test-observer.php, test-plugin.php, test-resolver.php,
test-repository.php). Plus this skill's additions:

- `templates/test-service.php`
- `templates/test-integration-schema.php`
- `templates/test-integration-repository.php` (legacy `@magento*` annotations; for Magento < 2.4.5)
- `templates/test-integration-repository-attributes.php` (attribute-first `#[DataFixture]` / `#[DbIsolation]` /
  `#[AppArea]`; preferred on Magento 2.4.5+)
- `templates/test-integration-data-patch.php`
- `templates/test-api-rest.php`
- `templates/test-api-graphql.php`
- `templates/test-js-ko.js`
- `templates/test-mftf-listing.xml`
- `templates/test-mftf-form.xml`

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/coverage-gap.sh` — find untested source classes and surface them by type.

## Acceptance Criteria

- No test was written before the user approved the plan. `--dry-run` wrote none.
- Every generated test contains at least one real assertion.
- Every PHP test passes `php -l`; JS passes `node --check`; XML passes `xmllint`.
- Unit tests pass when run against the current module code.
- Tests are placed at the correct path mirroring source.

## Related Skills

| Phase    | Skill                                                                                               |
|----------|-----------------------------------------------------------------------------------------------------|
| 0        | `context`                                                                                  |
| (caller) | `feature` Phase 6, `fix` Phase 4, `upgrade` Phase 5 |
