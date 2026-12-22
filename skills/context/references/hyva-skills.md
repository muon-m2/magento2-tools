# Hyva's own skills

Hyva publishes agent skills (`hyva-themes/hyva-ai-tools`). They follow Hyva's releases more closely than this plugin
can, so on Hyva work they are preferred for the Hyva part of a task. Read this file only when the work is for a Hyva
theme or for Hyva CMS.

## Rule

1. **Look at the skill list of the session.** A skill counts as available when the session lists it, from the project
   or from the user's own skills, also with a prefix such as `src:hyva-alpine-component`. Do not search the disk for
   it. Check each name by itself: people install them one by one.
2. **Available:** invoke it with the `Skill` tool at the step the table names, and follow it for the Hyva part.
3. **Not available, or the call fails:** use the baseline of the table. No baseline: say which skill is missing, show
   the install command below, and stop that operation. Never imitate a Hyva CMS or Hyva UI component from memory.
4. **Never install it yourself.** Mention a missing skill once per run, in the report.

`--dry-run` calls no other skill: name the Hyva skill that a real run would use.

## Which skill for what

| Work | Hyva skill | Baseline without it |
|------|------------|---------------------|
| Alpine component, any JavaScript in a Hyva template | `hyva-alpine-component` | `frontend/references/alpine-patterns.md` |
| Child theme | `hyva-child-theme` | `frontend/references/theme-patterns.md` and `hyva-tailwind.md` |
| Build the CSS, or styles are missing | `hyva-compile-tailwind-css` | the `Build` line of `theme-preset.sh` |
| A module's own templates or CSS in the Tailwind build | `hyva-register-module-tailwind` | `frontend/references/hyva-tailwind.md` |
| Include or exclude a module in one theme | `hyva-tailwind-include-exclude` | `frontend/references/hyva-tailwind.md` |
| Responsive image, hero, banner | `hyva-render-media-image` | `frontend/references/hyva-image-patterns.md` |
| Component from the Hyva UI library | `hyva-ui-component` | none |
| Hyva CMS component | `hyva-cms-component` | none |
| Hyva CMS field type or field handler | `hyva-cms-custom-field` | none |
| List the Hyva CMS components | `hyva-cms-components-dump` | `{ctx.magento_cli} hyva:cms:describe-components` |
| Storefront browser tests | `hyva-playwright-test` | none |
| Find the Hyva themes | `hyva-theme-list` | directories with `theme.xml` and `web/tailwind/package.json` |

Not used from here: `hyva-create-module` (`module-create` owns new modules) and `hyva-exec-shell-cmd` (`context` owns
the runner).

## What stays with this plugin

The Hyva skill decides markup, Alpine code, file names and Tailwind setup. Where the two differ on anything below, the
calling skill wins, also inside the skills that a Hyva skill calls in turn.

| Topic | Rule |
|-------|------|
| Questions | Pass on what is already known: module, theme, parent, names. Do not ask the user a second time |
| Scope | Only the files of this operation. A file that exists is merged, or shown and confirmed before it is replaced |
| New module | `module-create`, then continue with that module as the existing one |
| Commands | `{ctx.runner}` and `{ctx.magento_cli}` for PHP and Magento. npm: the `Build` line. The Hyva skill's own environment detection is only for npm in a container, when the host has no Node |
| Paths | `app/…` and `vendor/…` in a Hyva skill are relative to `{ctx.magento_root}`, which may be `src/` |
| Database, deploy | `setup:upgrade`, `cache:*` and static content are printed as next steps, unless the calling skill runs them itself |
| Dependencies | Bounded versions, never `"*"` (`shared-rules.md`) |
| PHP files | License header, `declare(strict_types=1)`, `phpcs --standard=Magento2` |
| Gates | Approval, dry run, `review` and the report of the calling skill are unchanged |

## Report

One line per use: `Hyva skill: hyva-alpine-component`, or `Hyva skill: hyva-alpine-component not installed, built-in
patterns used`. For a missing skill add the command:

```bash
git clone https://github.com/hyva-themes/hyva-ai-tools.git
./hyva-ai-tools/install-hyva-skill.sh <skill> claude    # asks: this project or all of your projects
```
