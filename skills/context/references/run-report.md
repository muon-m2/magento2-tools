# Run report

Every skill that changes project files saves one Markdown report. This is its shape for the
generators. Path and file name: `artifact-layout.md`, including the number a second run of the day adds
to the name. Skills with their own report template
(`deploy`, `fix`, `feature`, `remediate`, `upgrade`) use that instead.

```markdown
# {what was made}: {Vendor}_{Module}

- **Date:** {date}
- **Skills:** {skill_versions}
- **Request:** {one line}
- **Approval:** {approved / auto, per gate}
- **Overrides:** {each `.claude/m2/` file used, or "none"}

## Files

| File | Change |
|------|--------|
| `{path from the project root}` | created / merged / changed |

## Checks

| Check | Result |
|-------|--------|
| {name} | passed / failed / not run: {reason} |

## Next steps

1. {command or decision, most urgent first}

Sources: templates + references[ + docs]; no unrelated modules scanned.
```

- `{skill_versions}` is the output of `context/scripts/skill-version.sh <skill> context`: skill and plugin
  versions, and the run id inside a recorded run.
- A check that did not run is listed with its reason. Never leave it out.
- Add a section only for what the reader cannot see in the files, such as a decision taken.
- A dry run is titled `Dry run: …` and its Files table says "would be created".
- Print the same content in the conversation, with the saved path first.
