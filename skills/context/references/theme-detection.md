# Theme Detection

Algorithm for resolving `theme.frontend` and `theme.adminhtml`.

## Honest gaps rule

Both fields are emitted as `null` when no evidence-backed value can be determined. The
resolver **never** silently defaults to `"custom"` or `"magento/backend"`. Consumers
that see `null` MUST treat it as "active theme unknown" and not assume Luma defaults.

Each field is accompanied by a `theme.{field}_source` string in the JSON. When the
value is `null`, the source is `null` or an empty string. When the value is non-null,
the source describes how it was derived (e.g. `"src/app/etc/config.php:themes[].area=frontend"`).

## `theme.frontend`

1. **`app/etc/config.php` `themes` array.** If present, prefer a registered `area = "frontend"`
   entry that is not under `Magento/`; fall back to any non-`Magento/blank` entry, then the first.
    - `theme.frontend = "<theme_path>"`.
    - `theme.frontend_source = "<config.php path>:themes[] registered (active theme unverified …)"`.
    - The resolver checks `src/app/etc/config.php` first, then `app/etc/config.php`.
    - The file is PHP, so PHP evaluates it: on the host when there is one, else behind a container runner
      (`{runner} php -r … app/etc/config.php`). The source then starts with `app/etc/config.php in the runner`.
    - **Not authoritative, and frequently absent.** The `themes` key is written by some install
      paths and not others; a composer-installed store routinely has no `themes` key at all. The
      genuinely authoritative source is the database (`core_config_data design/theme/theme_id`),
      which this resolver does not read — hence "unverified" in every source string below.

2. **Hyva package presence (heuristic).** If step 1 produced no result and
   `composer.json` requires any `hyva-themes/*` package, classify as `hyva`.
    - `theme.frontend = "hyva"`.
    - `theme.frontend_source = "<composer.json>:hyva-themes/* dependency (installed, active-theme unverified)"`.
    - The source string explicitly notes this is package-presence evidence, not
      active-theme confirmation.

3. **Component registration scan (filesystem).** The scan itself **always runs** (it needs `python3`,
   no PHP) — the theme map it builds is what the Breeze parent-chain walk below consumes, so
   it is not gated on steps 1–2. Only its *pick* is conditional: the discovered theme is adopted
   as `theme.frontend` only when steps 1–2 produced no result. The pick is the **leaf** of the
   parent chain. Two registration shapes are indexed, because a theme is a component like any
   other:
    - `app/design/frontend/<Vendor>/<theme>/theme.xml` — path from the directory.
    - `vendor/<vendor>/<pkg>/registration.php` declaring `ComponentRegistrar::THEME` with a
      `frontend/<Vendor>/<theme>` path — parent read from the sibling `theme.xml`. Both the
      single-line and the multi-line (trailing-comma) call forms are matched. The glob is pinned
      to package roots, so a `theme.xml` inside a package's test fixtures is never indexed as a
      real theme.
    - `vendor/` is read on the host, except where it is not the truth: a recognised stack whose container does
      not share `vendor/` (docker-magento with its default mounts), and any container runner when the host has
      no `vendor/` at all. Then the PHP of the container lists the theme registrations in one call, and
      `resolution_source["theme.vendor"]` says so. A copy of `vendor/` on the host that the container does not
      share is never read. While such a stack is down the host is read, as nothing else is there.

   A theme that something else inherits from is a base, not the storefront theme, so the
   candidates are the non-`Magento/` themes that are nobody's parent. With exactly one candidate
   the pick is recorded as the sole leaf; with several, the first in sorted order is taken and
   the source string records the candidate count, so the ambiguity is visible rather than implied.
    - `theme.frontend_source = "component registration scan (<n> frontend themes; … — active theme unverified, confirm via 'config:show design/theme/theme_id')"`.

4. **No evidence.** Leave `theme.frontend = null`. Do **not** fall through to
   `"custom"`. Downstream skills that need the active theme must surface an honest
   "unknown" rather than acting on a fabricated default.

## `theme.adminhtml`

Resolved the same way as `theme.frontend`, from the `area = "adminhtml"` entry in
`app/etc/config.php`. When no entry exists, leave it `null`. Do **not** default to
`Magento/backend` — that assumption was previously baked in and produced misleading
"resolved" state for projects that hadn't yet run setup.

## Breeze detection (`theme.breeze`)

Swissup [Breezefront](https://breezefront.com) is a frontend framework that replaces
RequireJS/Knockout/jQuery with a Cash-based stack. It is detected independently of
`theme.frontend` and emitted as a `theme.breeze` object:

```json
"breeze": { "installed": false, "active": false, "parent": null, "packages": [], "source": null }
```

1. **`installed`** — `true` when `composer.json` `require` lists any `swissup/breeze-*`
   package (`breeze-blank`, `breeze-evolution`, `breeze-enterprise`) **or**
   `swissup/module-breeze`. `packages` collects every matched package name.

2. **`active`** — `true` only when the resolved `theme.frontend`, or any `<parent>` in its chain
   (walked up to 10 hops), is a Swissup Breeze theme (its code contains `breeze`). `parent` is
   set to that Breeze theme code (e.g. `Swissup/breeze-evolution`). Vendor-installed Breeze
   themes that are *directly* active are matched by the same "code contains breeze" rule.

   The chain is walked over the **full** theme map from step 3 of `theme.frontend` — both
   `app/design` and vendor packages. It previously read only
   `app/design/frontend/<code>/theme.xml`, which meant a Breeze storefront (whose themes are
   always composer packages) found no `theme.xml` at the first hop and stopped, reporting
   `active = false` on a store visibly serving Breeze. Combined with `theme.frontend` being
   `null` whenever `config.php` had no `themes` key — which also skipped the walk entirely — the
   field read `false` on exactly the installs it exists to identify.

   Because `active` gates every `breeze-*` skill and steers dimension selection in
   `audit`, a false negative silently drops Breeze coverage. That is worse than
   refusing outright: nothing signals the gap. Regression-guarded by
   `tests/test-context-breeze-vendor-theme.sh`.

   **Inference limit.** When the only non-`Magento/` theme registered is itself a Breeze theme,
   the resolver reports `active = true` — a store does not install and register a Breeze theme
   in order to run Luma. When the active theme's chain reaches a non-Breeze base instead,
   `active` stays `false` even with the packages installed. Neither case reads the database, so
   `theme.frontend_source` marks the pick unverified either way.

3. **Honest gaps.** With no evidence, `installed`/`active` stay `false`, `parent` is `null`.
   The walk spans both registration shapes indexed in step 3 — `app/design/frontend/<Vendor>/<theme>/`
   and `vendor/<vendor>/<pkg>/` package roots — so a custom child theme whose Breeze parent lives
   in `vendor/` now resolves. What stays out of reach is a theme registered outside those two
   shapes (a registration path deeper than a package root, or a symlinked path repository) and any
   chain longer than 10 hops: there the Breeze signal is reported via `installed` (package
   presence) alone, with the chain walk incomplete. `source` records which signal fired.

### Why it matters

`breeze-theme` and `breeze-adapt` **refuse to run** when `theme.breeze.installed` is `false` and print the
install command instead (`install` in `themes/breeze.json`). `breeze-compat` runs anyway and names the state in its
verdict.

## `theme.chain`

The active theme and its `<parent>` themes, from the walk above, at most 10: `["Acme/store", "Hyva/default"]`. The last
entry has no known parent. `null` when the theme is unknown. The theme family is read from it.

## Theme presets

What holds for a family of themes is data: `context/themes/{luma,hyva,breeze,custom}.json`. The resolver
takes the marks of Hyva and Breeze from `detect` there. Skills never read the files, they run:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/theme-preset.sh [--family=<name>] [--only=<section>,…]
```

The family is the first of `breeze`, `hyva`, `luma` with a mark in the name of any theme of the chain, else `custom`.
A child of Luma, also one from a vendor, is therefore `luma`. An unknown theme gives exit 1 and no default.

### Project overrides

JSON files in `.claude/m2/themes/` of the project, merged over the preset in this order:

| File | Applies to |
|------|-----------|
| `luma.json`, `hyva.json`, `breeze.json`, `custom.json` | Every theme of that family |
| `{Vendor}_{Theme}.json` | The active theme `{Vendor}/{Theme}` only. `"family": "hyva"` in it sets the family when the chain does not show it |

| Key | Value |
|-----|-------|
| `label`, `js`, `css.pipeline` | One line of text |
| `parents`, `templates`, `avoid`, `a11y`, `css.files`, `css.build` | List of texts. It replaces the preset's list; with `+` after the key it is added to it |
| `owner.theme`, `owner.component` | Name of a skill of this plugin |

```json
{
  "css": { "build": ["npm --prefix app/design/frontend/Acme/store/web/tailwind run build"] },
  "avoid+": ["Magewire: not installed in this project"]
}
```

- `detect` and `install` cannot be overridden.
- Invalid JSON, an unknown key or file name, or a wrong type stops the script with the file and the reason. It
  never goes on with the preset alone.
- The output names each override used. A value is data: a build command from an override is marked, and the
  user sees it before it runs. An override opens no gate and does not change what the context says is installed.
- Read by `frontend`, `breeze-theme` and `a11y-audit`.

## Output values

`theme.frontend` is one of:

- `null` when no evidence is available
- `"hyva"` (package-presence heuristic)
- A concrete theme code from `config.php` (e.g. `"Magento/luma"`, `"Acme/checkout"`)

`theme.adminhtml` is one of:

- `null` when no evidence is available
- A concrete theme code from `config.php` (e.g. `"Magento/backend"`, `"Acme/admin"`)

## Why it matters

Downstream skills behave differently per theme:

- `frontend` and `a11y-audit` take the family and its facts from `theme-preset.sh`. `frontend` asks the user when the
  theme is unknown.
- `review` reads `theme.frontend_source` to decide whether RequireJS
  checks apply; if the source contains "installed, active-theme unverified", the
  reviewer notes the uncertainty in the finding.
- `module-create` `frontend_ui` surface should also branch on the source
  string, not just the value.
