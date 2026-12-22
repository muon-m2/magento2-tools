# Tailwind on Hyva

For the `hyva` family, when Hyva's own Tailwind skills are not available (`context/references/hyva-skills.md`).

## Version first

Read the `tailwindcss` version in `<theme>/web/tailwind/package.json` of the theme that is built. Version 4 comes with
Hyva 1.4 and later. The two versions read different files, and a file of the other one is ignored without a message.

| | Tailwind 4 | Tailwind 3 |
|---|---|---|
| Colours, sizes | design tokens: `design.tokens.json` or `tokens` in `hyva.config.json`, and `@theme` in the CSS | `tailwind.config.js` |
| Extra paths of a theme | `hyva.config.json`: `tailwind.include` | `content` in `tailwind.config.js` |
| Leave a module out | `hyva.config.json`: `tailwind.exclude` | `excludeDirs` in `postcss.config.js` |
| Files of a module | `view/frontend/tailwind/module.css` | `tailwind.config.js`, `tailwind-source.css` in the same directory |

Use the names that the theme defines. `bg-primary` exists only when the theme has a `primary` colour.

## Child theme

1. Copy the parent's `web/tailwind/` without `node_modules`.
2. Tailwind 4: put the parent, and every theme above it up to the Hyva default theme, in `web/tailwind/hyva.config.json`:

```json
{ "tailwind": { "include": [{ "src": "vendor/hyva-themes/magento2-default-theme-csp" }] } }
```

3. Paths are relative to the Magento root. Then `npm ci` in `web/tailwind`, and the `Build` command.

## A module with its own classes (operation `tailwind-module`)

Tailwind keeps only the classes it finds. A module's templates are scanned when the module is listed in
`app/etc/hyva-themes.json`. That file is generated: never edit it. The module adds itself with an observer:

| File | Template |
|------|----------|
| `etc/frontend/events.xml` (merge) | `templates/hyva-events.xml` |
| `Observer/RegisterModuleForHyvaConfig.php` | `templates/hyva-tailwind-observer.php` |
| `view/frontend/tailwind/module.css` | `templates/hyva-module.css` |

- One `<event>` element per name in a file: when `hyva_config_generate_before` is there, add only the `<observer>`.
- A compatibility module that is registered with `Hyva\CompatModuleFallback\Model\CompatModuleRegistry` is listed
  already. Add only the CSS file.
- Remove the `../layout` line from `module.css` when the module has no `view/frontend/layout`.
- The project has themes on Tailwind 3 only: `module.css` has no effect there. Register the module, and say in the report
  that the theme needs the module's path in `content`.
- A module in `vendor/` that is not yours: do not write into it. Use `tailwind.include` of the theme.

Next steps for the report, in this order:

```bash
{ctx.magento_cli} setup:upgrade            # new module only; else: cache:clean config compiled_config
{ctx.magento_cli} hyva:config:generate
```

then the `Build` command. Check that `app/etc/hyva-themes.json` has the module's path.
