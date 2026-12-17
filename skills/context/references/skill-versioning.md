# Skill Versioning

Versions live in each skill's `SKILL.md` frontmatter (`version:`) — that is the single
source of truth. The table below is GENERATED from the frontmatter by
`context/scripts/gen-versions.sh`; edit the frontmatter, then regenerate.
Every saved artefact (review report, blueprint, plan, task file, deploy report, audit
report) must record the contributing skill versions so older artefacts remain
re-interpretable when skills evolve.

Per-release change narrative lives in the repository `CHANGELOG.md` — the durable
record of what changed and why. This file records only who is at which version and
the rules for bumping.

## Current Versions

<!-- BEGIN GENERATED: versions (gen-versions.sh) -->
| Skill           | Version |
|-----------------|---------|
| a11y-audit      | 1.3.0   |
| admin-form      | 1.2.0   |
| admin-listing   | 1.2.0   |
| audit           | 1.2.0   |
| breeze-adapt    | 1.1.0   |
| breeze-compat   | 1.2.1   |
| breeze-theme    | 1.1.0   |
| cli-command     | 1.2.0   |
| context         | 1.18.1  |
| data-migration  | 1.4.1   |
| debug           | 2.0.1   |
| deploy          | 1.6.1   |
| docs            | 1.5.0   |
| eav-attribute   | 1.4.1   |
| extension-point | 1.2.1   |
| feature         | 2.17.1  |
| fix             | 1.5.1   |
| frontend        | 1.1.0   |
| graphql         | 1.1.0   |
| i18n            | 1.4.1   |
| indexer         | 1.2.0   |
| lint            | 1.5.1   |
| marketplace     | 2.0.0   |
| message-queue   | 1.2.0   |
| module-create   | 1.12.2  |
| perf-audit      | 1.4.1   |
| release         | 1.3.0   |
| remediate       | 1.1.0   |
| review          | 2.6.2   |
| security        | 2.2.1   |
| system-config   | 1.2.0   |
| test-generate   | 1.3.3   |
| triage          | 1.1.0   |
| upgrade         | 1.3.2   |
| webapi          | 1.1.1   |
| widget          | 1.1.1   |
<!-- END GENERATED: versions -->

## Header Format

Single-skill artefact:

```
Skill version: {Skill}@{Version}
```

Multi-skill artefact (preferred — explicit about every contributor):

```
Skill versions:
  - {LeadSkill}@{Version}
  - {ContributingSkillA}@{Version}
  - {ContributingSkillB}@{Version}
  - context@{Version}
  - magento2-tools@{Version}
  - run {run id}                  # only inside a recorded run
```

Fill the list with `context/scripts/skill-version.sh <lead skill> <skill>… context`. Templates
hold it as `{skill_versions}`.

## Semver Rules

| Bump  | Trigger                                                                                             |
|-------|-----------------------------------------------------------------------------------------------------|
| Major | Removed checklist categories, changed JSON schema in a backward-incompatible way, removed CLI flags |
| Minor | New checklist category, new mode, new template, new optional flag                                   |
| Patch | Bugfix only — no behaviour change to outputs                                                        |

Bumping a skill means editing its `SKILL.md` frontmatter and running `gen-versions.sh`. Nothing
else holds a version: scripts and report templates read it at run time
(`test-version-single-source.sh`).

## Why This Matters

Saved reports include the skill version that produced them. Future re-reads can detect
mismatch and either re-run with current skills or explicitly preserve historical
interpretation. The version is the contract for "this report's findings mean what those
rules meant at that time."
