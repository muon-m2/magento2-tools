---
description: Release a Magento 2 module — version bump, changelog, tag, publish (release)
argument-hint: "[--version=X.Y.Z] [--no-publish] [--no-github-release] [--dry-run] [--docs-root=<path>] --module=<Vendor>_<Module>"
disable-model-invocation: true
---
Use the `magento2-tools:release` skill, forwarding these arguments verbatim: $ARGUMENTS

Do not bypass the release confirmation gate; the skill waits for an explicit "release".
