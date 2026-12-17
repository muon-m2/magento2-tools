---
description: Check the plugin setup — why a tool is missing, which runner is used, whether overrides and hooks work (context). Use when explicitly asked to check the setup.
argument-hint: "[--json] [--baseline | --check]"
disable-model-invocation: true
---
Run the doctor script of the `magento2-tools:context` skill from the project root. Do not start the skill itself.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/doctor.sh"
```

Arguments of the user: $ARGUMENTS
Add `--json`, `--baseline` or `--check` to the command only if it is in that line. Anything else: say that doctor does not know it.

Show the page as it is printed, then name the one or two problems to solve first. Do not install or change anything: each line marked `->` is for the user to decide. Exit 1 with `--check` means a new problem, exit 2 that the check did not run.
