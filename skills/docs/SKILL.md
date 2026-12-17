---
name: docs
version: 1.4.2
description: >-
  Generate or refresh a Magento 2 module's documentation from its code: README, developer and user
  guides, REST/GraphQL reference, CHANGELOG scaffold, OpenAPI, `.http` file, Postman collection.
  Use for 'document this module'. Never modifies source. To judge the code use review.
---

# Magento 2 Docs Generate

Extracts a module's public surface from its own code and XML, then renders documentation from it: Markdown for people,
and OpenAPI/`.http`/Postman for machines when the module declares REST routes.

## Core Rules

- **NEVER invent facts.** Every documented item is extracted from a real file on disk.
  Each entry in the generated docs cites its source file path.
- **`@api` marks the public contract.** Only classes and interfaces annotated `@api`
  appear in the API Surface section.
- **OMIT empty surfaces.** If a surface (events, plugins, REST routes, etc.) has no
  entries, that section is omitted entirely. No empty tables; no placeholder text.
- **Never modifies source.** This skill never writes or modifies `.php`, `.xml`,
  `.phtml`, `.less`, `.js`, `.graphqls`, or any file outside `{module}/docs/`,
  `{module}/README.md`, `{module}/CHANGELOG.md`, and `{output_root}/docs-generated/`.
  Within `{module}/docs/` it writes only `.md`, `.yaml`, `.json`, and `.http` files.
- **No secrets, ever.** The API description artifacts are generated from static source
  and never from a live API, and the Phase 4 gate blocks any file that would carry a
  credential, a personal identifier, or a concrete hostname. The skill never generates
  `docs/api/http-client.private.env.json`, the JetBrains token store.
- **`{module}/docs/api/`, never `{module}/api/`.** Every module with a REST surface
  already has `{module}/Api/`. On a case-insensitive filesystem (macOS, Windows) both are one directory, and
  writing to it breaks autoloading for the whole module.
- **Illustrative examples only.** JSON example blocks are generated from real DTO or
  GraphQL field types (names and types extracted from the schema). Every such block must
  carry the caption `> Example — illustrative, generated from the schema` immediately
  before the fenced block. Examples never assert actual runtime data or behaviour.
- **No screenshot embeds.** Image embeds (`![]()`) are never written. Instead, include
  a "Screenshots to capture" appendix that lists navigation paths and suggested
  `docs/screenshots/<name>.png` filenames so a human can supply the images later.
- **Mermaid from facts only.** Every Mermaid diagram is generated strictly from extracted
  facts (surfaces, dependencies, routes). No edges, nodes, or labels may be invented. Recipes: `references/doc-diagrams.md`.
- **Derived error models.** Error envelopes and HTTP status mappings are derived from
  Magento conventions (REST: `{"message":"…","parameters":{}}` envelope + standard HTTP
  codes; GraphQL: `errors[].message` + `extensions.category`). They are never invented.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.
- **Source of truth.** Derive output only from the target module's own code, the templates and the references. Never read
  other modules under `app/code`, `vendor/` or Magento core to learn how something is done. Fetch the official Adobe
  docs only when uncertain.
- **Output budget.** Follow `context/references/output-budget.md` — targeted reads, summary-first test/lint output, long logs to files.
- **After a context compaction,** re-read the reference for the phase in progress before continuing.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Hard-stop with a clear message if:

- `{ctx.magento_root}` is unresolved (cannot locate module files without it).
- The target module directory does not exist under
  `{ctx.magento_root}/app/code/{Vendor}/{Module}` (and is not found in `vendor/`).

### Phase 1 — Scope

Resolve the module (`--module=Vendor_Module` or from the request) and which docs to produce. Default: every applicable doc; omit `user-guide` with no user surface, `api-reference`/`openapi`/`http-client`/`postman` with no REST routes, `graphql-reference` with no GraphQL operations. `http-client.env.json` is emitted iff `{slug}.http` is; GraphQL has no derivative artifact.
**Read `references/phase1-scope.md` before starting this phase.**

### Phase 2 — Extract Surface and Plan (APPROVAL GATE)

```bash
TARGET_PATH=<module path> bash ${CLAUDE_SKILL_DIR}/scripts/extract-surface.sh
```

It changes nothing and prints the path of a surface JSON: which surfaces exist, their entries and source files. The file
is temporary; remove it when the run is done. `references/surface-extraction.md` has the command that counts the entries,
and names the one recipe file to read for an entry that looks wrong or missing.

From the surface JSON, present the **doc plan** to the user:

- Which docs will be written and why.
- Which surfaces were found: events: N, plugins: N, REST routes: N, api_methods: N,
  GraphQL ops: N, user surface: yes/no (breakdown: admin_config/admin_ui/storefront/emails).
- Which surfaces are absent and will be omitted.
- Which of the new docs (`developer-guide`, `user-guide`, `api-reference`,
  `graphql-reference`) will be produced or omitted, with the reason for each omission.
- Which API description artifacts (`openapi`, `http-client`, `postman`) will be
  produced, with their target paths — or the reason they are omitted.
- **Every entry in the surface JSON's `rest_warnings`, as a WARNING**, one per line, in
  the form `WARNING  {file}:{line} — \`{annotation}\`` followed by the recorded message.
  These are bare `array`/`mixed` annotations in the `Api/` graph that the routes reach. They are a warning, not a stop,
  but they must be loud: one of them takes `GET /rest/<store>/schema` down with HTTP 500 for **every** service of the
  installation, not only this module. A person or `lint` fixes them; this skill never changes source.

**Wait for approval before writing any files**, per `context/references/approval-gate.md`.

`--dry-run` ends the run here, without asking. The doc plan then marks each file as created or
changed. No file is written, and the surface JSON is removed.

### Phase 3 — Render

**Read `references/phase3-render.md` before starting this phase.** Fill the chosen templates with extracted facts; every
technical-reference table row carries its source file path. `references/doc-structure.md` names the file with the section
order and example rules of each document: read only those of this run. A `SearchCriteriaInterface` parameter: `references/search-criteria-params.md`. CHANGELOG:
`context/references/changelog-format.md`.

API description artifacts (OpenAPI / HTTP client / Postman) are **never composed by hand**:

```bash
TARGET_PATH=<module path> SURFACE_FILE=<surface.json> FORMATS=<openapi,http-client,postman> \
bash ${CLAUDE_SKILL_DIR}/scripts/emit-api-artifacts.sh
```

It writes below `{module}/docs/api/`, runs the secret and privacy gate on its own files, and prints a JSON report:
written, blocked with the reason, `rest_warnings`. Exit 0: clean, 3: a file was blocked, 1: hard error, 2: missing input.

### Phase 4 — Verify

**Read `references/phase4-verify.md` before starting this phase.** Before saving any file: no unsubstituted `{tokens}`,
links resolve, no empty or placeholder sections, JSON/YAML/Mermaid blocks valid, no `![]` embeds, nothing written outside
the paths in the Core Rules.

#### Secret and privacy gate (blocking)

`emit-api-artifacts.sh` enforces this for its files. **Any hit blocks the write of that file and is reported**; the other
files still ship. Confirm that the reported `blocked` list is empty and that the gate was not skipped. Hold the Markdown
files to the same list:

1. No `bearer <8+ characters>`, and no `api_key`, `secret` or `password` followed by `:` or `=` and a value.
2. No JWT (`eyJ….`).
3. No AWS key (`AKIA`/`ASIA` + 16 characters), no `X-Amz-Signature=` or `X-Amz-Credential=`: a presigned URL **is** a
   credential.
4. Every variable named `*token*`, `*secret*`, `*key*`, `*password*` or `*credential*` has an empty value.
5. `servers[].url` and `baseUrl` hold only the `{host}` template or `magento.test`. No production, client or private host.
6. No `_postman_exported_by` or `_postman_exported_using` key, and no email address anywhere.
7. No `docs/api/http-client.private.env.json`.
8. No `{module}/api/` (lowercase) directory.
9. Examples derive only from schema types. Never read `var/log/`, `.env`, `app/etc/env.php`, `auth.json` or a live HTTP
   response to build them. This is the main rule: real data can only appear when the input was widened.

### Phase 5 — Report

Write the run report to `{output_root}/docs-generated/{Vendor}_{Module}-docs-{date}.md` (approval, paths, omissions with reasons, surface inventory, skipped examples, API artifacts, blocked artifacts, `rest_warnings`, skill version). **Required follow-up** when a `.http` file was written: add `docs/api/http-client.private.env.json` to the module `.gitignore` before committing.
**Read `references/phase5-report.md` before starting this phase.**

## Inputs

```
/docs --module=Acme_OrderExport
/docs --module=Acme_OrderExport --dry-run
/docs --module=Acme_OrderExport --docs=readme,technical-reference,developer-guide,user-guide,api-reference,graphql-reference,changelog
/docs --module=Acme_OrderExport --docs=openapi,http-client,postman
/docs --module=Acme_OrderExport --docs-root=<path>
```

A bare `<Vendor>_<Module>` argument works too. Shared flags and old spellings:
`context/references/cli-contract.md`. This skill takes no `--yes`.

`--docs` accepts `openapi`, `http-client` and `postman` alongside the Markdown values.
The default is every applicable doc, so a module with REST routes gets all three.

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

## Outputs

Written INSIDE the documented module:

```
{module}/README.md
{module}/docs/technical-reference.md
{module}/docs/developer-guide.md
{module}/docs/user-guide.md          (conditional — only when a user surface exists)
{module}/docs/api-reference.md       (conditional — only when REST routes exist)
{module}/docs/graphql-reference.md   (conditional — only when GraphQL operations exist)
{module}/CHANGELOG.md
```

API description artifacts, all under `{module}/docs/api/` and all conditional on a
non-empty `rest_routes` surface (never `{module}/api/` — see the Core Rules):

```
{module}/docs/
├── api-reference.md                              (prose, for humans)
└── api/
    ├── openapi.yaml                              OpenAPI 3.1
    ├── {slug}.http                               JetBrains HTTP Client
    ├── http-client.env.json                      public env — NO secret values
    └── postman/
        ├── {slug}.postman_collection.json        Collection v2.1
        └── {slug}.postman_environment.json       placeholders only
```

`{module}/docs/api/http-client.private.env.json` is **never** generated — see the
Core Rules and the Phase 5 follow-up.

Run report (project root, NOT inside the module):

```
{output_root}/docs-generated/{Vendor}_{Module}-docs-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

Phase 1 `references/phase1-scope.md`; Phase 3 `references/phase3-render.md`, `references/doc-structure.md`; Phase 4
`references/phase4-verify.md`; Phase 5 `references/phase5-report.md`. Only when the case comes up:

- `references/surface-extraction.md` — Phase 2. It leads to `surface-php.md`, `surface-xml.md`, `surface-rest.md`,
  `surface-graphql.md` and `surface-user.md`, for a surface that looks wrong.
- `references/doc-readme.md`, `doc-technical-reference.md`, `doc-developer-guide.md`, `doc-user-guide.md`,
  `doc-api-reference.md`, `doc-graphql-reference.md` — Phase 3, only for a document of this run, with `doc-examples.md`
  and `doc-diagrams.md` where `doc-structure.md` says so.
- `references/doc-api-artifacts.md` — Phase 3, an API artifact that was blocked or looks wrong.
- `references/search-criteria-params.md` — Phase 3, a `SearchCriteriaInterface` route parameter.
- `context/references/placeholder-schema.md` — a template token with an unclear meaning.
- `context/references/source-of-truth.md` — only when it is unclear whether a module may be read.

## Templates

`templates/` has one file per document: `readme.md`, `technical-reference.md`, `developer-guide.md`, `user-guide.md`,
`api-reference.md`, `graphql-reference.md`, `changelog-scaffold.md`. `references/phase3-render.md` says which file each one
becomes. `emit-api-artifacts.sh` fills the OpenAPI, HTTP client and Postman templates.

## Scripts

In `${CLAUDE_SKILL_DIR}/scripts/`: `extract-surface.sh` (Phase 2) and `emit-api-artifacts.sh` (Phase 3).

## Acceptance Criteria

- Every documented item cites the source file it was extracted from.
- No file was written before the user approved the doc plan. `--dry-run` wrote none.
- No source file changed, and nothing was written outside `{module}/docs/`, `{module}/README.md`,
  `{module}/CHANGELOG.md` and `{output_root}/docs-generated/`.
- No written file holds an unsubstituted `{token}`, an empty section or an image embed.
- `{module}/api/` and `docs/api/http-client.private.env.json` were not created.
- The run report exists. It names each omitted doc with its reason and each blocked artifact.

## Related Skills

| Skill | Relationship |
|-------|-------------|
| `context` | Supplies `{ctx.magento_root}`, `{ctx.docs_root}` |
| `review` | Architecture/quality review — use when you want findings, not documentation |
| `module-create` | Scaffolds the module whose docs this skill generates |
| `release` | Consumes `CHANGELOG.md`; run after docs are in place |
| `test-generate` | Owns the `webapi.xml` ↔ `openapi.yaml` parity test — a PHPUnit `.php` file, which this skill may not write |
| `lint` | Fixes the bare `array`/`mixed` annotations this skill only warns about |
