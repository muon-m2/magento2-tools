# README Structure

Rendered from `templates/readme.md`. Target file: `{module}/README.md`.

## Required sections (always present)

1. **Module name heading** — `# {Vendor}_{Module}`
2. **Description** — one paragraph from `{MODULE_DESCRIPTION}`.
3. **Requirements** — Magento version, PHP version (from composer.json `require`).
4. **Installation** — `bin/magento module:enable {Vendor}_{Module}` +
   `bin/magento setup:upgrade` + `bin/magento cache:flush`, plus the conditional
   declarative-schema whitelist step described immediately below.

   **Conditional whitelist step:** the Installation section additionally includes, after
   `setup:upgrade`, `bin/magento setup:db-declaration:generate-whitelist
   --module-name={Vendor}_{Module}` when the module declares a `db_schema.xml`
   (declarative schema) surface. Omitted entirely — no paragraph, no command — when the
   module has no `db_schema.xml`, following the same "omit when the surface is absent"
   rule as the Features/Configuration/Public API sections below.

## Documentation link (always present)

5. **Documentation** — a single "Full technical reference" link to
   `docs/technical-reference.md` covering all surfaces (API, events, plugins, REST,
   GraphQL, DB schema, extension attributes, config paths). The README stays concise;
   per-surface detail lives in the technical reference.

## Closing sections (always present)

6. **Dependencies** — `{DEPENDENCIES_LIST}` from `composer.json require`.

## Richer sections (conditional — each omitted, heading and all, when its surface is absent)

Rendered between **Dependencies** and **Documentation** in `templates/readme.md`. These were
consolidated from module-create's README template so that docs-generate is the single owner
of every module README; each follows the skill's existing "OMIT empty surfaces" rule — never
render an empty table or a placeholder row.

| Section | Heading | Token | Derived from | Omit when |
|---------|---------|-------|---------------|-----------|
| Features | `## Features` | `{FEATURES_LIST}` | `module.xml` + the module's declared surfaces (a bulleted summary of what the module does, derived from its API/config/CLI/queue/GraphQL/REST surfaces) | The module has no summarizable surface (rare — a stub module) |
| Configuration | `## Configuration` | `{CONFIG_TABLE}` | `etc/adminhtml/system.xml` (Field / Description / Default columns) | `etc/adminhtml/system.xml` has no fields (no admin configuration) |
| Public API | `## Public API` | `{PUBLIC_API_TABLE}` | `@api`-annotated interfaces under `Api/` (Interface / Description columns) | The module declares no `@api` interfaces |
| Known Limitations | `## Known Limitations` | `{KNOWN_LIMITATIONS}` | Extractor- or user-supplied notes on intentional constraints or out-of-scope behavior | No limitations are supplied — never invented by the generator |
