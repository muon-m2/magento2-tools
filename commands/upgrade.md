---
description: Detect BC breaks, deprecations, and required changes when upgrading a Magento 2 module to a new Magento/PHP version (upgrade).
argument-hint: "--to-magento=X.Y.Z [--to-php=X.Y] [--dry-run] --module=<Vendor>_<Module>"
disable-model-invocation: true
---
Use the `magento2-tools:upgrade` skill, forwarding these arguments verbatim: $ARGUMENTS

Do not skip BC-break analysis or the plan-approval gate; the skill's normal flow applies.
