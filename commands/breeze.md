---
description: Check, adapt or theme for Swissup Breeze (breeze-compat)
argument-hint: "[check|adapt|theme] [--module=<Vendor>_<Module>]"
disable-model-invocation: true
---
Pick one skill from the request and forward these arguments verbatim, without the leading word: $ARGUMENTS

- `check`, or no word: is a module compatible with Breeze → `magento2-tools:breeze-compat`
- `adapt`: build the companion module that makes it compatible → `magento2-tools:breeze-adapt`
- `theme`: create a Breeze child theme → `magento2-tools:breeze-theme`
