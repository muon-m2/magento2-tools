---
name: module-create
version: 1.12.0
description: >-
  Create a new Magento 2 module, extension or package under the project's vendor namespace, empty
  or with tables, repository, admin grid, API. Use to create, scaffold or build a module. One surface
  for an existing module: admin-form, graphql, eav-attribute and the like; a feature: feature.
---

# Magento 2 Module Create

Create Magento 2 modules surface-by-surface. Every file generated must pass the `review`
checklist with zero post-creation fixes required.

## Core Rules

- **Never guess.** If module name, purpose, or surfaces are ambiguous, ask before generating any files.
- **Surface-driven.** Create only files required by explicitly declared surfaces. Do not create empty
  placeholder directories or stub files for undeclared surfaces.
- **Use a template for every file.** `references/surfaces.md` names the one for each, in this skill's `templates/` or in
  another skill's. Never invent file content from prose, only fill in what is specific to the module.
- **Compliance-first.** Every generated file satisfies all applicable review categories on creation.
  No compliance TODOs remain after the skill completes.
- **Verify before done.** Run available static tools after generation. Do not mark creation complete if
  any PHP file fails `php -l` or any XML file fails `xmllint`.
- **Generate surfaces in order.** When surfaces are independent, follow:
  `core` → `persistence` → `service_contracts` → `admin_config` → `admin_ui` → `frontend_ui`
  → `rest_api` → `graphql` → `cron` → `queue` → `extensions`.
- **Document before report (required).** Step 6 generates the documentation set and delegates it **in full to `docs`**;
  Step 7 may not start until it is on disk and current. This skill writes none of those documents by hand.
- **Run record.** Keep the run manifest as `context/references/run-manifest.md` §"Use in a skill" says. Read that section
  in Phase 0.
- **Shared rules.** Read `context/references/shared-rules.md` before Phase 1, once per conversation. Run scripts,
  do not read them. Open a reference at the phase that names it, not before.
- **Source of truth.** Generate from the templates and references, with the overrides in `.claude/m2/` first. Never
  read other modules under `app/code`, `vendor/` or Magento core to learn how something is done. Only the target
  and the contract of a declared dependency may be read.
- **Dry run.** `--dry-run` asks for no approval, writes no project file and calls no other skill. It prints the files
  with their diffs, and the commands.
- **After a context compaction,** re-read the reference for the phase in progress before continuing.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`).
Use `{ctx.vendor}` for `{Vendor}`, `{ctx.php_constraint}` for the composer.json `php` value,
`{ctx.framework_constraint}` for `magento/framework`, and `{ctx.runner}`/`{ctx.magento_cli}`
for any tool invocations; never resolve these a second time. A vendor in `--module=` wins over `{ctx.vendor}`. With neither, ask the
user for the vendor prefix.
If `{ctx.php_constraint}` is null and the project has no `src/composer.json`, ask the user.

### Step 1 — Resolve module identity

- Read `$ARGUMENTS`. If empty: ask *"What is the module name (PascalCase, e.g. `OrderExport`) and
  which surfaces does it need?"* and wait.
- Split `{Vendor}_{ModuleName}`; without a vendor part use the one from Phase 0.
- Validate `{ModuleName}`: PascalCase, letters only, 2–50 characters. Reject anything else.
- Set `{module_lower}` = ModuleName converted to snake_case (see
  `context/references/naming.md`).
- Resolve the target path: `{ctx.module_dir}/{Vendor}/{ModuleName}`
  (typically `{ctx.magento_root}/app/code/{Vendor}/{ModuleName}`). Abort if the directory already exists
  unless `--mode=augment` is set.
- Map the user's description to surfaces using `references/surfaces.md`.
- Present a **module profile** — vendor, name, path, surfaces, estimated file count — and confirm
  before proceeding for multi-surface modules. Single-surface requests may proceed without
  confirmation.

### Step 2 — Build creation plan

- For each declared surface, list the exact files to create using `references/surfaces.md`.
- Shared files created regardless of surfaces: `registration.php`, `etc/module.xml`, `composer.json`,
  `etc/di.xml`, `README.md`, `CHANGELOG.md`, `LICENSE.txt`, `.gitignore`.
- `README.md` starts as a **minimal stub**: `# {ModuleName}` and one sentence about the module. Step 6 replaces it.
- Auto-add `i18n/en_US.csv` when any UI surface (`admin_ui`, `frontend_ui`) is declared.
- Auto-add a minimal MFTF smoke test under `Test/Mftf/` (`templates/mftf-test.xml`, plus
  `templates/mftf-actiongroup.xml` for UI surfaces) when any UI surface (`admin_ui`, `frontend_ui`)
  is declared.
- Auto-add `Test/Unit/` for all non-vendor modules.
- Gather open questions about entity names, service method signatures, or config paths.
  Ask them all at once — do not interrupt mid-generation.
- For modules with ≥ 3 surfaces or ≥ 20 estimated PHP files: present the full plan and ask for
  confirmation before generating.

### Step 3 — Create directory structure

- From the workspace root:
  `MODULE_DIR={ctx.module_dir} bash ${CLAUDE_SKILL_DIR}/scripts/create-dirs.sh {Vendor} {ModuleName} {surface...}`, with
  `--augment` for an existing module. It prints one summary line.
- Verify exit code 0 before proceeding.
- If the script is unavailable: use the `Bash` tool with `mkdir -p` for each surface's directory
  list from `references/surfaces.md`. Report unavailability; do not abort.

### Step 4 — Generate implementation files

- Work surface by surface in the order from the "Generate surfaces in order" Core Rule, with the template that `references/surfaces.md` names for each file. Apply
  `references/naming-conventions.md` and `references/composer-metadata.md`; PHPDoc on every public method.
- No `ObjectManager::getInstance()`, no `echo`/`print`/`die()`/`exit()`/`var_dump()`/`eval()`/`@`; do not hand-write the copyright header (Step 5 stamps it).
- **Read `references/workflow-surfaces.md` before starting this step.** When a template seems to be
  missing, read `references/template-inventory.md`; `references/phpdoc-rules.md` settles a PHPDoc question.

### Step 5 — Verify compliance

- **Stamp copyright headers (required, run first):**
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {module_path} {Vendor}`. It stamps every new
  `.php` file that lacks the header. If the script is unavailable, add the block by hand (`context/references/module-hygiene.md`).
- Run `php -l` on every generated PHP file. Fix syntax errors before proceeding.
- Run `xmllint --noout` on every generated XML file. Fix well-formedness errors before proceeding.
- Run `composer validate --no-check-publish` on the generated `composer.json`.
- **Run the creation gate:** `${CLAUDE_SKILL_DIR}/scripts/verify-created.sh {module_path}`. It prints every
  ⚠/✗ and a tally for the required files, the composer metadata and the copyright headers. Any ✗ is blocking: fix it and
  run the script again before Step 6.
- Run available quality tools opportunistically (phpcs, phpstan) from `{ctx.tools}`. Unavailable tools are
  reported, not treated as failures.
- Do NOT run `bin/magento setup:di:compile`, `setup:upgrade`, or
  `setup:db-declaration:generate-whitelist` automatically — offer them as next steps.
- Record all results: pass / fail / skipped per check.

### Step 6 — Generate documentation (required)

- **Read `references/documentation-guide.md` before starting this step.**
- Delegate the **full module doc set** to `docs` for the created module:
  ```
  Skill: docs
  Args: --module={Vendor}_{ModuleName}
  ```
- Write the API payload examples and other artifacts the guide asks for.
- **`--mode=augment`:** re-run the delegation so every doc reflects the augmented surfaces —
  never leave a doc describing the pre-augment module.
- Run its completeness checklist. Do not proceed to Step 7
  until every required artifact for the current mode exists on disk.

### Step 7 — Report and offer next steps

- Save the run report (shape: `context/references/run-report.md`) to
  `{output_root}/modules/{Vendor}_{ModuleName}-module-{date}.md` and print it.
- Add the creation checklist status from `references/creation-checklist.md`
  (all 12 categories, each marked ✓ compliant / ⚠ partial / ✗ gap).
- Offer next steps in priority order:
    1. Fill in implementation TODOs (list specific files and what to add).
    2. When persistence surface declared — generate schema whitelist:
       `{ctx.magento_cli} setup:db-declaration:generate-whitelist --module-name={Vendor}_{ModuleName}`
    3. Run the `deploy` skill to enable and deploy.
    4. Run the `review` skill on `{Vendor}/{ModuleName}` to confirm the
       full quality gate (PHPCS, PHPStan, PHPUnit) and all 12 review categories pass.
    5. **Marketplace preflight (when the module is bound for Adobe Marketplace/EQP):** run the
       `marketplace` skill for a readiness verdict before
       packaging/`release`.

## Quick Create Mode

Runs with `--quick`, or with one of the deprecated words listed in Inputs.

Creates only the **core** surface files:
`registration.php`, `etc/module.xml`, `composer.json`, `etc/di.xml`, `README.md`, `CHANGELOG.md`,
`LICENSE.txt`, `.gitignore`. The copyright-header stamp (Step 5) still runs.

Does not create interfaces, models, controllers, templates, or tests. All files must still fully comply
with Categories 1, 2, and 3 of the review checklist.

Documentation (Step 6) is reduced to `README.md` + `CHANGELOG.md` + `docs/technical-reference.md`.

The report lists all skipped surfaces and states:
*"Run `/module-create --module={Vendor}_{ModuleName} {surface} --mode=augment` to add a surface when
ready."*

## Surface-to-File Mapping

Load `references/surfaces.md` when building the creation plan. Do not assume surface contents from memory.

| Surface             | Common trigger phrases                                                   |
|---------------------|--------------------------------------------------------------------------|
| `core`              | Always included                                                          |
| `persistence`       | database, table, entity, model, resource model, CRUD, schema, store data |
| `service_contracts` | service, contract, repository, API interface, business logic             |
| `admin_config`      | configuration, settings, system.xml, admin config, store settings        |
| `admin_ui`          | admin grid, admin form, admin panel, backend, adminhtml                  |
| `frontend_ui`       | storefront, frontend, customer-facing, block, template, page             |
| `rest_api`          | REST, web API, endpoint, webapi.xml                                      |
| `graphql`           | GraphQL, resolver, query, mutation                                       |
| `cron`              | cron, scheduled task, recurring job                                      |
| `queue`             | message queue, consumer, async, RabbitMQ                                 |

When the user's description is ambiguous, ask about surfaces explicitly before building the plan.

## Optional Parallel Create

Parallel agent creation requires explicit user authorization. With ≥ 4 surfaces or ≥ 30 estimated PHP files, offer it and
wait for a yes/no answer. Read `references/parallel-create.md` before spawning agents.

## Inputs

```
/module-create --module={Vendor}_{ModuleName} [{surface}…] [--quick] [--mode=augment] [--dry-run] [--docs-root=<path>]
               [--parent=<run id>]
```

- `--module=` — `Vendor_Module`, or `ModuleName` when the vendor comes from the context. A bare name
  means the same. Asked for when missing.
- `{surface}` — a name from the table above, or a description that maps to one.
- `--quick` — Quick Create Mode.
- The bare words `quick`, `minimal`, `skeleton`, `bare`, `scaffold only` are deprecated: use `--quick`. Warn: `WARN: quick is deprecated`.
- `--mode=augment` — add surfaces to an existing module.
- `--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.
- Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

The module under `{ctx.module_dir}/{Vendor}/{ModuleName}/`, with its documentation set, and the
run report `{output_root}/modules/{Vendor}_{ModuleName}-module-{date}.md`.

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/surfaces.md` — Steps 1–3: files, templates and directories per surface, and the integration rules.
- `references/workflow-surfaces.md` — Step 4: generation rules per file type.
- `references/template-inventory.md` — Step 4, only when a template seems to be missing.
- `references/naming-conventions.md`, `references/composer-metadata.md` — Step 4.
- `references/phpdoc-rules.md` — Step 4, for a PHPDoc question.
- `references/documentation-guide.md` — Step 6; `references/docs-format.md` points to the format that `docs` owns.
- `references/creation-checklist.md` — Step 7: the 12 categories.
- `references/parallel-create.md` — only for a parallel create.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

`templates/` holds only what no other skill owns. The rest are in `admin-form`, `admin-listing`, `webapi`, `graphql`,
`message-queue`, `cli-command`, `eav-attribute` and `frontend`. `references/surfaces.md` gives the path of each, as
`{skill}/templates/{file}` from the plugin's `skills/` directory.

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/create-dirs.sh` — creates the directories of the declared surfaces.
- `${CLAUDE_SKILL_DIR}/scripts/verify-created.sh` — the Step 5 creation gate.

## Acceptance Criteria

- Files exist for every declared surface and for no other.
- An existing module was not touched unless `--mode=augment` was set.
- `verify-created.sh` reports no ✗, and every PHP and XML file passed its lint.
- Every documentation artifact required for the mode was on disk before the report.
- The report shows all 12 checklist categories and each check that was skipped.
- No `setup:*` command was run. They are offered as next steps.

## Related Skills

| Skill | For |
|---|---|
| `context` | Phase 0 |
| `docs` | Step 6 documentation set |
| `deploy`, `review`, `marketplace` | Step 7 next steps |
| `admin-form`, `graphql`, `eav-attribute` | One such surface on its own |
