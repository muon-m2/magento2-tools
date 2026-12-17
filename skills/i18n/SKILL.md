---
name: i18n
version: 1.4.1
description: >-
  Manage translations of Magento 2 modules: extract translatable phrases, add a locale, sync the
  i18n CSV files with the code, check placeholders, optionally machine-translate. For
  documentation use docs.
---

# Magento 2 i18n

Translation extraction + merge for a module.

## Core Rules

- **Never overwrite existing translations.** Sync adds new phrases, preserves existing
  values. Removed phrases move to `<locale>.obsolete.csv`, NOT deleted.
- **Placeholder consistency.** `%1`, `%2` count in source must match each target locale.
  Mismatches surface as findings.
- **CSV validity always.** Output CSVs are UTF-8 and parseable by Magento's translation
  loader.
- **Dry run.** `--dry-run` merges and validates copies in a temp directory, prints the diff per locale
  and leaves every CSV in the module as it was. It calls no translation provider; it lists the phrases
  it would send.
- **Magento CLI preferred.** Use `bin/magento i18n:collect-phrases` when available;
  regex fallback otherwise.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture Magento CLI availability.

### Phase 1 — Scope

Ask:

- Modules to extract from (default: all custom modules under `{vendor_lower}/`).
- Target locale(s) (default: `en_US` + all existing locale CSVs).
- Behaviour for missing translations:
    - Leave empty (default)
    - Copy English string
    - Machine-translate (requires API key in env; read `references/machine-translation.md` first)

### Phase 2 — Extract

From the project root: `bash ${CLAUDE_SKILL_DIR}/scripts/extract.sh <module-path> <output-csv>`, with the module's
path on the host (`{ctx.magento_root}/app/code/{Vendor}/{Module}`) and an output file on the host. It runs
`{ctx.magento_cli} i18n:collect-phrases` when there is a CLI, with the path as the runner sees it, and brings the
result to the host. Do not call the CLI yourself: behind a container runner the host path does not exist and `-o`
writes inside the container. Without a CLI, or when it fails, the script does a regex scan for:

- `__('text')` and `__("text")` in PHP
- `<label translate="true">text</label>` in XML
- `<item name="..." translate="true">text</item>` in XML
- `$t('text')` in JS
- `data-bind="i18n: 'text'"` in HTML

When a phrase is missing, read `references/extraction-patterns.md`.

### Phase 3 — Merge

Run `bash ${CLAUDE_SKILL_DIR}/scripts/merge-csv.sh <fresh.csv> <locale.csv>` for each target locale. The script
guarantees:

- Existing translations are preserved byte-for-byte.
- New phrases are appended at the end with empty translation columns.
- Phrases no longer in the fresh extraction are moved to `<locale>.obsolete.csv` next
  to the locale file. Obsolete phrases are NOT commented in-line — Magento's translation
  loader does not tolerate comments inside the CSV.

### Phase 4 — Validate

`bash ${CLAUDE_SKILL_DIR}/scripts/validate-csv.sh <locale.csv>` per locale. Read `references/csv-format.md` or
`references/placeholder-rules.md` only for a reported error. It checks:

- Placeholder consistency: `%1` count in source must match target.
- Character encoding (UTF-8).
- CSV well-formedness (correct quoting, no embedded newlines in unquoted fields).

### Phase 5 — Report

`{output_root}/i18n/{Vendor}_{Module}-i18n-{date}.md`:

- Phrases added per locale
- Translations missing per locale
- Placeholder mismatches per locale (if any)
- CSV validation results

## Inputs

```
/i18n [--module=<Vendor>_<Module>] [--locales=en_US,de_DE,fr_FR] [--dry-run] [--docs-root=<path>]
      [--machine-translate [--provider=deepl|google|openai|ollama]] [--no-machine-translate]
```

A bare `<Vendor>_<Module>` argument works too. Shared flags and old spellings:
`context/references/cli-contract.md`. This skill takes no `--yes`.

`--docs-root=<path>` — where reports go, see `{output_root}` in Outputs.

## Outputs

```
{ctx.magento_root}/app/code/{Vendor}/{Module}/i18n/{locale}.csv (updated)

{output_root}/i18n/{Vendor}_{Module}-i18n-{date}.md
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/extraction-patterns.md` — Phase 2, a missing phrase: all translatable patterns + extraction regex.
- `references/csv-format.md` — Phase 4, a format error: Magento CSV format rules.
- `references/placeholder-rules.md` — Phase 4, a placeholder error: `%1` `%2` etc. consistency.
- `references/machine-translation.md` — Phase 1, only for machine translation: provider integration (DeepL, Google, OpenAI).

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/extract.sh` — Magento CLI wrapper or regex fallback.
- `${CLAUDE_SKILL_DIR}/scripts/merge-csv.sh` — deterministic merge: preserves translations, appends new
  phrases, separates obsolete phrases to `<locale>.obsolete.csv`.
- `${CLAUDE_SKILL_DIR}/scripts/validate-csv.sh` — CSV well-formedness + placeholder check.

## Acceptance Criteria

- Existing translations are never overwritten.
- Phrases removed from code are written to `<locale>.obsolete.csv`, not commented
  in-line, and not deleted.
- Placeholder mismatches between source and any locale are surfaced as findings.
- `--dry-run` changed no CSV and wrote no `.obsolete.csv` in the module.
- CSV files are valid (parseable by Magento's translation loader).

## Related Skills

| Phase | Skill              |
|-------|--------------------|
| 0     | `context` |
