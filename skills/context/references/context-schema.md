# Context Document

The fields of `.claude/.cache/context.json`, which `context/scripts/resolve-context.sh` also prints. The summary
in the conversation has every field that skills use. Read this file for what a field means, or for a field
that the summary leaves out.

## Example

```json
{
  "schemaVersion": "1.0",
  "skill": "context",
  "skillVersion": "{version}",
  "resolvedAt": "2026-05-26T14:30:00Z",
  "cacheKey": "lock:sha256-...;json:sha256-...;claude:sha256-...;m2:sha256-...;env:<M2_MAGENTO_ROOT>|<M2_PHP_CONTAINER>;stack:none;doc:6",

  "vendor": "Acme",
  "vendor_lower": "acme",

  "project_root": ".",
  "magento_root": "src",
  "module_dir": "src/app/code",
  "docs_root": ".docs",
  "execution_mode": null,
  "edition": "open-source",
  "magento_version": "2.4.7-p1",
  "distribution_version": "2.4.7-p1",
  "b2b_version": null,

  "php_version": "8.2.15",
  "php_constraint": "~8.2.0",
  "framework_constraint": "103.0.7-p1",

  "runner": "docker compose exec -T -u magento php",
  "runner_kind": "docker-compose",
  "magento_cli": "docker compose exec -T -u magento php bin/magento",
  "composer": "docker compose exec -T -u magento php composer",

  "stack": null,
  "stack_profile": null,

  "theme": {
    "frontend": "hyva",
    "frontend_source": "src/composer.json:hyva-themes/* dependency (installed, active-theme unverified)",
    "chain": ["hyva"],
    "adminhtml": "Magento/backend",
    "adminhtml_source": "src/app/etc/config.php:themes[].area=adminhtml",
    "breeze": {
      "installed": false,
      "active": false,
      "parent": null,
      "packages": [],
      "source": null
    }
  },

  "tools": {
    "phpcs": "vendor/bin/phpcs",
    "phpstan": "vendor/bin/phpstan",
    "phpunit": "vendor/bin/phpunit",
    "phpmd": "vendor/bin/phpmd",
    "rector": null,
    "psalm": null,
    "php-cs-fixer": "vendor/bin/php-cs-fixer",
    "xmllint": "xmllint",
    "composer": "composer",
    "semgrep": null,
    "gitleaks": null,
    "trufflehog": null,
    "node": "node",
    "pa11y": null,
    "gh": "gh",
    "curl": "curl",
    "magerun2": "n98-magerun2",
    "headless_browser": null
  },

  "resolution_source": {
    "vendor": "CLAUDE.md:Vendor prefix",
    "runner": "docker compose ps probe (php running)",
    "magento_cli": "{runner} + bin/magento exists",
    "composer": "{runner} + composer",
    "stack": null,
    "edition": "src/composer.json:magento/product-community-edition",
    "magento_version": "src/composer.json:magento/product-community-edition",
    "distribution_version": "src/composer.json:magento/product-community-edition (mirrors magento_version)",
    "b2b_version": null,
    "php_version": "docker-compose:php -r",
    "theme.frontend": "src/composer.json:hyva-themes/* dependency",
    "theme.adminhtml": "src/app/etc/config.php:themes[].area=adminhtml"
  }
}
```

## Field reference

- `project_root` — the working directory the session runs from, expressed relative to
  itself (`.`). All `.docs/` artifacts are anchored here. It is the parent of
  `{magento_root}`; when Magento is installed at the repo root, `project_root` and
  `magento_root` coincide but `.docs/` still sits beside `app/code`, never inside it.
- `magento_root` — directory holding the Magento installation relative to
  `{project_root}` (e.g. `"src"` or `"."`). Used to locate `app/code`, `app/etc`, etc.
  Never use it to anchor `.docs/`.
- `docs_root` — resolved path to the artifact directory, `{project_root}/.docs`. Skills
  and scripts write under this path; they must not join it with `{magento_root}`.
- `runner` — command prefix that places subsequent argv inside a PHP-capable
  environment. Empty string for bare host PHP; non-empty (e.g. `docker compose exec ...`)
  for containerized projects. Downstream `${RUNNER} php -r '...'` works in both cases.
- `runner_kind` — one of `null`, `bare`, `docker-compose`, `docker-exec`, `custom`.
  Use this when you need to branch on the runner *mode* rather than its string form.
  Treat `null` as "no PHP environment detected"; `bare` is valid even though `runner`
  is empty.
- `stack` — the name of a recognised development stack, now only `docker-magento`, else `null`.
- `stack_profile` — `null` without a stack. Else what a consumer needs to work with it, so that it never
  branches on the name:

  ```json
  {
    "php_service": "phpfpm",
    "xdebug_service": "phpfpm-xdebug",
    "db_service": "db",
    "host_root": "src",
    "container_root": "/var/www/html",
    "synced_paths": ["app/code", "app/design", "app/etc", "composer.json", "composer.lock", "generated", "var"],
    "sync_to": "bin/copytocontainer",
    "sync_from": "bin/copyfromcontainer",
    "start": "bin/start",
    "xdebug_runner": "bin/docker-compose exec -T phpfpm-xdebug"
  }
  ```

  With it the runner is `bin/clinotty`, and `magento_cli` is `bin/clinotty bin/magento`. Each field, and what
  `synced_paths` means for reading and writing files: `context/references/runner-detection.md`, "Development stacks".
- `magento_version` / `distribution_version` — two different questions. `magento_version`
  is the **Magento base**: which Magento APIs exist, and what version ranges (CVE
  advisories, the BC-break matrix) compare against. `distribution_version` is **what you
  actually installed**. On the `magento/*` editions they are identical, because those
  product metapackages version in lockstep with Magento. On Mage-OS they diverge —
  Mage-OS `3.2.0` is based on Magento `2.4.9` — and the distribution version is the only
  patch-level signal, since `3.0.0`, `3.1.0` and `3.2.0` all report base `2.4.9`.
  Read `distribution_version` to answer "which release is deployed?" and `magento_version`
  to answer "which Magento is this?". Mage-OS mirrors this same split in its own API
  (`ProductMetadata::getVersion()` vs `getDistributionVersion()`). See
  `context/references/version-resolution.md`.
- `b2b_version` — installed Adobe Commerce B2B module version (`magento/extension-b2b`
  from `composer.lock`). `null` unless `edition` is `commerce` or `commerce-cloud` with the
  B2B metapackage installed.
- `theme.frontend` / `theme.adminhtml` — active theme as resolved from
  `app/etc/config.php`. `null` when no active theme can be confirmed; never silently
  defaulted to `custom`. Always read alongside `theme.frontend_source` /
  `theme.adminhtml_source` to know how the value was derived.
- `theme.chain` — the active theme and its parents, else `null`. The family comes from it: run `theme-preset.sh`.
- `theme.breeze` — Swissup Breezefront detection. `installed` is `true` when any
  `swissup/breeze-*` (or `swissup/module-breeze`) package is required in composer.
  `active` is `true` only when `theme.frontend` (or a `<parent>` in its chain)
  resolves to a Breeze theme; `parent` is that Breeze theme code (e.g.
  `Swissup/breeze-evolution`), else `null`. `packages` lists the matched composer
  packages; `source` records how the verdict was reached. The `breeze-*` skills
  refuse to run when `installed` is `false` and print the install command instead. See
  `context/references/theme-detection.md`.
- `execution_mode` — `agents`, `inline` or `auto` from `.claude/m2.json`, else `null`. See
  `context/references/execution-modes.md`.
- `cacheKey` — what the document was resolved from:
  `lock:<sha>;json:<sha>;claude:<sha>;m2:<sha>;env:<M2_MAGENTO_ROOT>|<M2_PHP_CONTAINER>;stack:<s>;doc:<n>`. `stack` is
  `none`, or the name of the stack with a short hash of each Compose file that decides its mounts and the id of its
  PHP container (`down` when it does not run): a stack that was stopped or started again resolves anew. `doc` stands for the
  plugin's own rules, raised with a new field or when the same input gives another value. The resolver returns the
  cached document only when the recomputed key is byte-identical.
- `resolution_source` — where each value came from, or why it is `null`. `theme.vendor` is there only when the
  themes in `vendor/` were not read on the host: `runner: …` with the reason, or `not read: …`.
