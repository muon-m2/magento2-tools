---
name: webapi
version: 1.1.0
description: >-
  Add a Magento 2 REST API for an existing entity: webapi.xml, service contract, repository,
  SearchCriteria, auth scope per route, API tests. Use to add a REST endpoint or expose data over
  REST. For GraphQL use graphql. Without an entity model: module-create first.
---

# Magento 2 Web API Create

Contract-first REST / Web-API generation for an **existing** entity. Produces:
- `etc/webapi.xml` with CRUD routes (+ optional custom-action routes), each with an auth scope
- `Api/{Entity}RepositoryInterface` service contract (CRUD + any custom-action methods)
- `Api/Data/{Entity}Interface` + `Api/Data/{Entity}SearchResultsInterface` DTOs
- `Model/{Entity}Repository` full implementation (`SearchCriteria` via `CollectionProcessor`)
- `etc/di.xml` preferences and `etc/acl.xml` resources
- A Web-API functional test (`WebapiAbstract`) covering the GET/POST/PUT/DELETE round-trip

## Core Rules

- **Contract-first.** Decide the endpoint surface, DTO shape, and auth scope before writing the
  implementation. The `Api/` interface is the contract; everything else implements it.
- **Assumes the entity exists.** This skill operates on the model / resource-model / `db_schema`
  produced by `module-create`. If the entity model is absent, stop and run
  `module-create` first — do **not** scaffold persistence here.
- **Auth on every route.** Each route declares a `<resources>` scope. ACL-protected is the
  default; `self` for customer-scoped data; `anonymous` requires explicit justification (it
  exposes the route publicly).
- **Throw framework exceptions.** Map failures to the right framework exception so the Web API
  returns the correct HTTP status (`NoSuchEntityException` → 404, `CouldNotSaveException` → 400,
  `LocalizedException` → 400). See `references/error-handling.md`.
- **Append, don't replace.** When `etc/webapi.xml`, `di.xml`, or `acl.xml` already exist (e.g.
  module-create stubs), append/extend rather than overwrite. Report what is reused.
- **Literal `entity_id` PK.** The module-create entity uses the literal `entity_id` primary key;
  this skill matches it (not the token `{entity}_id` used by the adminhtml form/listing pairing).
- **Coding style.** PER-CS 3.0; where the Magento 2 standard differs, it wins. Gate: `phpcs --standard=Magento2`.
- **Shared rules.** Read `context/references/shared-rules.md` before Phase 1, once per conversation. Run scripts,
  do not read them. Open a reference at the phase that names it, not before.
- **Source of truth.** Generate from the templates and references, with the overrides in `.claude/m2/` first. Never
  read other modules under `app/code`, `vendor/` or Magento core to learn how something is done. Only the target
  and the contract of a declared dependency may be read.
- **Dry run.** `--dry-run` asks for no approval, writes no project file and calls no other skill. It prints the files
  with their diffs, and the commands.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture
vendor, runner, Magento root and version. Then detect the target entity:
- Locate `Model/{Entity}`, `Model/ResourceModel/{Entity}`, and any existing `Api/Data/{Entity}Interface`.
- If the entity **model is absent**, stop: instruct the user to run `module-create` first.
- Detect existing `etc/webapi.xml`, `etc/di.xml`, `etc/acl.xml`, `etc/extension_attributes.xml`,
  and any partial `Api/` surface — these are **reused/extended**, not overwritten.

### Phase 1 — Contract Plan

Ask the user:
- Entity: the existing model being exposed.
- CRUD surface: confirm the five baseline routes (always generated):
  `GET :id` → `getById`, `GET` → `getList`, `POST` → `save`, `PUT :id` → `save`,
  `DELETE :id` → `deleteById`.
- Custom actions (optional): for each — name, HTTP method, URL, service method, auth scope.
  e.g. `POST /V1/{route}/:entityId/activate → activate(int $entityId): {Entity}Interface`.
- Auth scope per route: `anonymous` | `self` | ACL-protected (default). Read `references/auth-scopes.md` before you offer
  anything but ACL.

Produce the route table.

### Phase 2 — DTO & Repository Plan (APPROVAL GATE)

For the DTO and repository, decide:
- **Data interface** fields (constants + typed getters/setters) and extension-attribute accessors
  (`references/extension-attributes.md`, when the entity has any).
- **Search-results interface** — narrowed `getItems()` returning `{Entity}Interface[]`.
- **Repository wiring** — resource model, collection factory, `CollectionProcessorInterface`,
  `SearchResultsFactory`, entity factory (read `references/search-criteria.md`).
- **Custom-action bodies** — delegate non-trivial logic to a domain service; never bury business
  logic in the repository.

Present the route table with the auth scope of each route, the DTO fields, and the files to create,
extend or reuse. State the justification of every anonymous route. Then wait for approval:
`context/references/approval-gate.md`.

### Phase 3 — Generate

Read `references/service-contracts.md` and `references/error-handling.md` first, and `references/webapi-testing.md` before
the test.

- `Api/{Entity}RepositoryInterface.php` (CRUD + custom-action signatures).
- `Api/Data/{Entity}Interface.php`, `Api/Data/{Entity}SearchResultsInterface.php`.
- `Model/{Entity}Repository.php` (full implementation), `Model/{Entity}SearchResults.php`.
- `etc/webapi.xml` (routes + per-route `<resources>`), appended if the file exists.
- `etc/di.xml` — three preferences: `{Entity}Interface` → model, `{Entity}RepositoryInterface`
  → repository, `{Entity}SearchResultsInterface` → `Model\{Entity}SearchResults`.
- `etc/acl.xml` — the resource tree the routes reference.
- `Test/Api/{Entity}RepositoryTest.php` (`WebapiAbstract` functional test).

### Phase 4 — Verify

- `php -l` on each generated `.php`; `xmllint --noout` on each generated XML.
- Stamp the license header on new PHP files:
  `${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/add-license-headers.sh {ctx.magento_root}/app/code/{Vendor}/{Module} {Vendor}`.
  A new `composer.json` requirement gets a bounded version, never `"*"` (`shared-rules.md`).
- Run `review --diff` on the module. **Gate: zero Critical/High.**
- Where a running Magento is available, suggest `setup:di:compile` as a smoke check (not required).

### Phase 5 — Report

Save the run report (shape: `context/references/run-report.md`) to
`{output_root}/webapi/{Vendor}_{Module}-webapi-{entity}-{date}.md`. Add to it:

- Endpoints added (method, URL, service method, auth scope).
- Custom actions added.
- DTO fields + extension-attribute decisions.
- Test coverage delta and the run command.
- `review` verdict.

> **Docs may now be stale.** End the report with: run `docs --module={Vendor}_{Module}` to refresh them.

## Inputs

```
/webapi [--module=<Vendor>_<Module>] [--entity=<Entity>] [--auth=anonymous|self|acl] [--dry-run] [--docs-root=<path>]
```

Interactive flow drives the rest.

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/webapi.xml                       # created or appended
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/di.xml                           # created or merged
{ctx.magento_root}/app/code/{Vendor}/{Module}/etc/acl.xml                          # created or merged
{ctx.magento_root}/app/code/{Vendor}/{Module}/Api/{Entity}RepositoryInterface.php  # new
{ctx.magento_root}/app/code/{Vendor}/{Module}/Api/Data/{Entity}Interface.php       # new
{ctx.magento_root}/app/code/{Vendor}/{Module}/Api/Data/{Entity}SearchResultsInterface.php  # new
{ctx.magento_root}/app/code/{Vendor}/{Module}/Model/{Entity}Repository.php         # new
{ctx.magento_root}/app/code/{Vendor}/{Module}/Model/{Entity}SearchResults.php      # new
{ctx.magento_root}/app/code/{Vendor}/{Module}/Test/Api/{Entity}RepositoryTest.php  # new

{output_root}/webapi/{Vendor}_{Module}-webapi-{entity}-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/service-contracts.md` — Phase 3: repository pattern, `@api`, why interfaces live in `Api/`.
- `references/search-criteria.md` — Phase 2: `CollectionProcessor`, filter/sort/pagination, `SearchResultsFactory`.
- `references/auth-scopes.md` — Phase 1, anonymous or self routes: anonymous / self / ACL scopes, integration tokens, when anonymous is OK.
- `references/error-handling.md` — Phase 3: exception → HTTP-status mapping; throw the right framework exception.
- `references/extension-attributes.md` — Phase 2, extension attributes: `extension_attributes.xml` and the generated extension interface.
- `references/webapi-testing.md` — Phase 3, the test: `WebapiAbstract`, REST vs SOAP adapters, asserting status codes.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

- `templates/service-contract-interface.php`
- `templates/data-interface.php`
- `templates/search-results-interface.php`
- `templates/search-results.php`
- `templates/repository.php`
- `templates/webapi.xml`
- `templates/di.xml`
- `templates/acl.xml`
- `templates/test-webapi-functional.php`

## Acceptance Criteria

- `webapi.xml` routes resolve to real service-contract methods; each route has a `<resources>` scope.
- The service contract is an `@api` interface under `Api/`; the DTO under `Api/Data/`.
- `getList` processes `SearchCriteria` through `CollectionProcessorInterface` (filters/sort/pagination).
- Failures throw the framework exception that maps to the correct HTTP status.
- Anonymous routes carry an explicit justification.
- The generated repository has at least one functional test (GET/POST/PUT/DELETE round-trip).
- The plan was approved before any file was written, and the run report is saved.

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| (prerequisite) | `module-create` (entity + persistence) |
| (after Phase 3) | `review --diff` |
| (after Phase 3) | `test-generate --types=api` |
| (caller) | `feature` Phase 5 (A* / API tasks) |
| (sibling) | `graphql` (GraphQL surface for the same entity) |
