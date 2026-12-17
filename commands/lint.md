---
description: Run the static-analysis gate (phpcs, phpstan, phpmd, php-cs-fixer, rector) and apply safe auto-fixes for a Magento 2 module (lint).
argument-hint: "[--module=<Vendor>_<Module>] [--diff[=<ref>]] [--dry-run] [--scope=module|site] [--docs-root=<path>] [<files>...]"
disable-model-invocation: true
---
Use the `magento2-tools:lint` skill, forwarding these arguments verbatim: $ARGUMENTS

Do not bypass the Phase-2 approval gate before auto-fixes are applied; the skill's normal flow applies.
