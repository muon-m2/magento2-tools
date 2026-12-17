---
name: release
version: 1.2.1
description: >-
  Release a Magento 2 module: next version from the commits, CHANGELOG, tag, push, publish,
  optional GitHub release. Use to cut a release or bump the version. To install it on an
  environment use deploy; Marketplace readiness: marketplace.
---

# Magento 2 Release

Cut a release for a Magento 2 module that lives in this repo.

## Core Rules

- **Validate first.** No release happens if pre-flight validation fails
  (`deploy --dry-run --strict --env=local`). The release MUST use `--dry-run` — never a
  state-changing deploy invocation.
- **Dry run.** `--dry-run` runs Phases 1–2, then prints the version, the CHANGELOG entry, the release
  notes and every git and `gh` command. It asks nothing and makes no change, commit or tag.
- **Semver from commits.** Detect the next version from conventional commits, then let
  the user override.
- **Module-prefixed tags.** Multi-module repos need disambiguating tags:
  `{Vendor}_{Module}-{Version}`.
- **CHANGELOG kept in sync.** Bump CHANGELOG.md per module with grouped entries.
- **Confirm before push.** Tag pushing and GitHub Release creation require explicit
  user approval.
- **Never push to main without authorization.** This skill respects the project's branch
  protection rules.
- **Run record.** Keep the run manifest as `context/references/run-manifest.md` §"Use in a skill" says. Read that section
  in Phase 0.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture `gh` CLI availability.

### Phase 1 — Determine Version

- Read current `composer.json` version.
- Read commits since last git tag matching `{Vendor}_{Module}-*` (or fall back to
  the initial commit if no prior tag). **Path-filter to this module** so commits from
  sibling modules in the same repo are excluded:
  `git log {lastTag}..HEAD -- {module_path}`.
- Classify each commit per conventional commits:
    - `feat:` → minor bump
    - `fix:` → patch bump
    - `BREAKING CHANGE:` or `feat!:` → major bump
- Propose next version. User can override with `--version=X.Y.Z`.
    - **Downgrade guard:** if an explicit `--version` is passed, refuse it unless it is
      strictly greater than the latest existing tag for this module (use the version
      comparison in `references/semver-rules.md`). A forced *upward* jump is still allowed
      (with a warning); a downgrade or equal version is rejected.

### Phase 2 — Validate

Run `deploy --dry-run --strict --env=local --module={Vendor}_{Module} --docs-root={output_root}` against
the local environment. This is preflight-only — the deploy MUST NOT execute any state-changing step. All required
checks must pass before the release proceeds.

### Phase 3 — Update Files

- Bump `composer.json` version.
- Update `CHANGELOG.md` with grouped entries per `references/changelog-format.md` (read it first).
- Commit with message `release({Module}): {Version}`.

### Phase 4 — Tag

```
git tag -a {Vendor}_{Module}-{Version} -m "Release {Vendor}_{Module} {Version}"
```

Module-prefixed to disambiguate multi-module repos.

### Phase 5 — Push (APPROVAL GATE)

Confirm with user before pushing, per `context/references/approval-gate.md`:

```
git push origin {current_branch}
git push origin {tag}
```

The user types **`release`** to confirm. Anything else cancels. On a cancel, say that the Phase 3
commit and the Phase 4 tag still exist locally and how to remove them. This skill takes no `--yes`.

### Phase 5.5 — Render Release Notes

Render `templates/release-notes.md` from the Phase 1 classified commits to
`{output_root}/releases/{Vendor}_{Module}-release-{version}-{date}.md`, also when Phase 6 is skipped. Phase 6 uses it as
its `--notes-file`. Fill `{skill_versions}` with
the output of `bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/skill-version.sh release deploy context`.

### Phase 6 — GitHub Release (Optional)

If `gh` is available and the user authorizes:

```
gh release create {tag} \
    --title "{Vendor}_{Module} {Version}" \
    --notes-file {output_root}/releases/{Vendor}_{Module}-release-{version}-{date}.md
```

### Phase 7 — Publish (Optional)

There is no `composer publish` command. "Publishing" means making the pushed tag
resolvable by a Composer source:

- **Packagist / Private Packagist:** the GitHub→registry webhook (or registry sync) picks
  up the tag automatically — no extra command. Verify on the package page if needed.
- **Satis:** regenerate the static repo with `satis build`.
- **Plain VCS source:** nothing to do — the consumer resolves the tag directly from git.
- **Marketplace (EQP):** prepare the zip artefact; the user uploads it via the Marketplace
  developer portal manually.

Read `references/publish-targets.md` when the target needs a step. Mostly a no-op for project-internal modules.

## Inputs

```
/release --module=<Vendor>_<Module> [--version=X.Y.Z] [--no-publish] [--no-github-release] [--simple-tag]
         [--dry-run] [--docs-root=<path>] [--parent=<run id>]
```

A bare `<Vendor>_<Module>` argument works too. Shared flags, old spellings and the limits of `--yes`:
`context/references/cli-contract.md`.

| Flag                  | Default       | Meaning                           |
|-----------------------|---------------|-----------------------------------|
| `--version`           | auto-detected | Override the proposed version     |
| `--no-publish`        | off           | Skip Phase 7                      |
| `--no-github-release` | off           | Skip Phase 6                      |
| `--simple-tag`        | off           | `v{Version}` tag instead of the module prefix, see `references/tag-format.md` |
| `--dry-run`           | off           | Print everything; make no changes |
| `--docs-root`         | unset         | Where reports go, see `{output_root}` in Outputs |

## Outputs

```
composer.json (updated)
CHANGELOG.md (updated)
git tag {Vendor}_{Module}-{Version}
GitHub Release page (if Phase 6 ran)

{output_root}/releases/{Vendor}_{Module}-release-{version}-{date}.md   # Generated release notes
```

`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/semver-rules.md` — Phase 1: conventional commit → version bump rules.
- `references/changelog-format.md` — Phase 3: commit → category mapping and entry-generation
  procedure; cites `context/references/changelog-format.md` for structure.
- `references/tag-format.md` — Phase 4, with `--simple-tag` or an existing other scheme: multi-module tag prefix rules.
- `references/publish-targets.md` — Phase 7: Packagist, private Composer registries (Private Packagist / Satis / VCS),
  Marketplace EQP.

## Templates

- `templates/release-notes.md` — release notes structure.

## Acceptance Criteria

- Version bump matches semver convention.
- CHANGELOG entries reflect actual commits since last tag.
- No release happens if Phase 2 validate fails.
- Nothing was pushed before the user typed `release`.
- Tag is signed if `git config tag.gpgsign` is true (tag signing reads `tag.gpgsign`, not `commit.gpgsign`).
- Release notes paste cleanly into GitHub Release.

## Multi-Module Repo

If multiple modules live in the same repo:

- Tag prefix disambiguates (`Acme_OrderExport-1.4.0` vs `Acme_Inventory-2.0.1`)
- Each module's `composer.json` is independent
- `CHANGELOG.md` lives in each module folder
- The skill releases ONE module per invocation

## Related Skills

| Phase | Skill                                                  |
|-------|--------------------------------------------------------|
| 0     | `context`                                     |
| 2     | `deploy --dry-run --strict --env=local` |
| 6     | external: `gh` CLI                                     |
