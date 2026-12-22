# Images on Hyva (operation `responsive-image`)

For the `hyva` family, when `hyva-render-media-image` is not available (`context/references/hyva-skills.md`).

The view model `Hyva\Theme\ViewModel\Media` renders a `<picture>` element for files in `pub/media`:

```php
/** @var \Hyva\Theme\ViewModel\Media $media */
$media = $viewModels->require(\Hyva\Theme\ViewModel\Media::class);

echo $media->getResponsivePictureHtml(
    [
        ['path' => 'wysiwyg/hero.jpg', 'width' => 1920, 'height' => 600, 'media' => '(min-width: 768px)', 'fallback' => true],
        ['path' => 'wysiwyg/hero-mobile.jpg', 'width' => 768, 'height' => 800, 'media' => '(max-width: 767px)'],
    ],
    ['alt' => __('Summer collection'), 'class' => 'w-full h-auto', 'loading' => 'eager', 'fetchpriority' => 'high']
);
```

- The first argument is a list, also for one image.
- `path` is relative to `pub/media/`. No leading slash, no URL.
- `width` and `height` are the size of the file. Without them the page jumps while it loads.
- Exactly one image has `fallback`.
- `eager` with `fetchpriority="high"` only for the main image at the top of the page. Every other one: `lazy`.
- `alt` says what the image shows. Decoration: `alt=""`.

Ask for path, size and alt text when they are not given. Never invent a path or a size.
An image from the module itself is a static asset: `static-asset-rules.md`.
