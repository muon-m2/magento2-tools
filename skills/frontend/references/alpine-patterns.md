# Alpine.js Patterns (Hyva)

For the `hyva` family, when `hyva-alpine-component` is not available (`context/references/hyva-skills.md`).

Write every component for the CSP build of Alpine, which has no `unsafe-eval`. It then runs under `Hyva/default` and
`Hyva/default-csp` alike.

## What an attribute may hold

A property or method name, with dots at most. No operator, no argument, no assignment, no literal.

| Not in a CSP build | Instead |
|--------------------|---------|
| `x-data="{ open: false }"`, `x-data="card(1)"` | `x-data="initCard"`, registered with `Alpine.data()` |
| `x-show="!open"` | `x-show="isClosed"`, a method |
| `@click="open = !open"` | `@click="toggle"` |
| `@click="select(12)"` | `@click="select" data-id="12"`, read with `this.$el.dataset.id` |
| `x-model="name"` | `:value="name" @input="setName"`, read with `this.$event.target.value` |
| `x-for="i in 10"` | `x-for="item in items"` over an array |

Methods read loop variables and the event from `this`: `this.item`, `this.$event`.

## Component

`templates/alpine-component.phtml` is the full form. The parts that matter:

```html
<div x-data="initAcmePromoCard" data-config="<?= $escaper->escapeHtmlAttr($json) ?>" x-cloak>
    <button type="button" @click="toggle" :aria-expanded="open"><?= $escaper->escapeHtml(__('Details')) ?></button>
    <div x-show="open" x-text="config.text"></div>
</div>
<script>
    function initAcmePromoCard() {
        return {
            open: false,
            config: {},
            init() { this.config = JSON.parse(this.$root.dataset.config || '{}'); },
            toggle() { this.open = !this.open; }
        };
    }
    window.addEventListener('alpine:init', () => Alpine.data('initAcmePromoCard', initAcmePromoCard), {once: true});
</script>
<?php $hyvaCsp->registerInlineScript() ?>
```

- A named global function, so that another module or a child theme can wrap it. Prefix it with vendor and module.
- `$hyvaCsp->registerInlineScript()` directly after every `</script>`, or a strict policy blocks the script.
  `$hyvaCsp` comes from `Hyva\Theme\ViewModel\HyvaCsp`. When the installed `hyva-themes/magento2-theme-module` has no
  such class, leave the call out and say so in the report.
- PHP values: `escapeHtmlAttr()` in a data attribute, `escapeJs()` in a JavaScript string. `$json` is prepared in the
  view model.

## Shared by several templates

Put the `<script>` in its own `.phtml`, and add it once with layout XML to `before.body.end`. The registration and
`registerInlineScript()` stay the same.

## Customer data

Hyva has no `customer-data` module. Listen for its event:

```html
<div x-data="initAcmePromoGreeting" @private-content-loaded.window="onSections">
```

`onSections()` reads `this.$event.detail.data`. After a change, dispatch `reload-customer-section-data` on `window`.

## Helpers

`hyva.getFormKey()`, `hyva.postForm()`, `hyva.formatPrice()`, `hyva.getCookie()`, `hyva.getBrowserStorage()`. Use them
in place of `mage/*` modules.

## Magewire

Server-side reactive components, only when the project has `magewirephp/magewire`, for example with Hyva Checkout:

```php
// app/code/{Vendor}/{Module}/Magewire/MyComponent.php
namespace {Vendor}\{Module}\Magewire;

use Magewirephp\Magewire\Component;

class MyComponent extends Component
{
    public string $label = '';

    public function setLabel(string $text): void
    {
        $this->label = $text;
    }
}
```

```html
<!-- view/frontend/templates/magewire/my-component.phtml, with one root element -->
<div>
    <h2><?= $escaper->escapeHtml($magewire->label) ?></h2>
    <button type="button" wire:click="setLabel('Clicked')"><?= $escaper->escapeHtml(__('Click')) ?></button>
</div>
```

## Common Mistakes

- No `x-cloak`: content flashes before Alpine starts.
- Tailwind classes put together from pieces (`'bg-' + color`): the build does not find them.
- A module's template with new classes, but the module is not in the Tailwind build: `hyva-tailwind.md`.
