---
description: Deploy Magento 2 module(s) — pre-flight, ordered deploy, rollback (deploy)
argument-hint: "[--env=local|staging|production] [--dry-run] [--strict] --module=<Vendor>_<Module>[,…]"
disable-model-invocation: true
---
Use the `magento2-tools:deploy` skill, forwarding these arguments verbatim: $ARGUMENTS

Do not add `--yes`, `--i-know-what-im-doing`, or any other gate-bypassing flag. The skill's approval gate and production double-gate apply unchanged.
