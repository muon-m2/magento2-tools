# Marketplace coding-standard checks

Adobe Commerce Marketplace gates extension publishing on its Extension Quality Program
(EQP). The publicly runnable part of EQP is the **Magento coding standard** — a PHP_CodeSniffer
ruleset — plus PHPStan/PHPMD. There is **no** single `magento-marketplace-eqp` or
`m2-coding-standard` binary; those names were fabricated in an earlier version of this doc.
The authoritative tooling is below.

Reference: <https://developer.adobe.com/commerce/php/coding-standards/> and the Marketplace
seller guides at <https://developer.adobe.com/commerce/marketplace/guides/sellers/>.

## Tool detection

Primary — the Magento coding standard via PHPCS (install `magento/magento-coding-standard`
as a dev dependency, which registers the `Magento2` standard):

```bash
{ctx.runner} vendor/bin/phpcs --standard=Magento2 {target}
```

`{target}` is the module as the runner sees it. A container runner works in the Magento root:
`app/code/{Vendor}/{Module}`, without `{ctx.magento_root}/`. Bare PHP works in the project root:
`{ctx.magento_root}/app/code/{Vendor}/{Module}`, and the tool is `{ctx.magento_root}/vendor/bin/phpcs`.
Whether a tool is installed is in `{ctx.tools}`: on a container stack `vendor/` may not be on the host.

Complementary static analysis (run when present):

```bash
{ctx.runner} vendor/bin/phpstan analyse {target}
{ctx.runner} vendor/bin/phpmd {target} text cleancode,codesize
```

Note: the older `magento/marketplace-eqp` (MEQP2) standard is archived/deprecated — the
`Magento2` standard in `magento/magento-coding-standard` is its successor and the one
Marketplace uses today. If `vendor/bin/phpcs` and the `Magento2` standard are not installed,
skip this phase and report it (do not silently pass).

## Representative sniffs

These are real sniff codes from the `Magento2` standard. The list is representative, not
exhaustive — the authoritative set is whatever `vendor/bin/phpcs --standard=Magento2`
reports. Map each PHPCS message to a finding using its sniff code as the `subcategory`.

| Sniff code                                         | Typical severity |
|----------------------------------------------------|------------------|
| `Magento2.Security.InsecureFunction`               | Critical         |
| `Magento2.Security.LanguageConstruct.DirectOutput` | High             |
| `Magento2.Security.Superglobal`                    | High             |
| `Magento2.SQL.RawQuery`                            | Critical         |
| `Magento2.Functions.DiscouragedFunction`           | Medium           |
| `Magento2.Legacy.*`                                | Medium           |
| `Magento2.CodeAnalysis.EmptyBlock`                 | Low              |

What one of them catches, why, and the correct form:
`${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/explain-rule.sh <sniff code>`.

Severity is the PHPCS error/warning level adjusted to context per the shared severity
scale — do not treat the table above as fixed; calibrate (a raw query inside
`ResourceConnection::query()` is expected, not a finding).

## Mapping to findings schema

```json
{
  "id": "security-2026-05-24-mcs-001",
  "severity": "critical",
  "category": "eqp",
  "subcategory": "Magento2.Security.InsecureFunction",
  "title": "Insecure function: eval() used",
  "evidence": [
    { "file": "Service/DynamicCallback.php", "line": 47 }
  ],
  "recommendation": "Replace eval() with a fixed-name callback registry; eval() is rejected by the Magento2 coding standard and by Marketplace EQP.",
  "verification": "Re-run vendor/bin/phpcs --standard=Magento2; the sniff should no longer report."
}
```

## Coding-standard vs general security findings

These findings are a subset of the security audit — they are the items Marketplace gates
publishing on. A module not aiming for Marketplace still benefits, because many sniffs catch
real defects.

## Suppressing false positives

Some sniffs over-trigger:

- `Magento2.Functions.DiscouragedFunction` for `@unlink()` in cleanup paths — sometimes the
  right answer. Suppress with `// phpcs:ignore Magento2.Functions.DiscouragedFunction` + a
  justification on the line.
- `Magento2.SQL.RawQuery` inside a resource model's `ResourceConnection::query()` — may be a
  false positive.

Suppression requires an inline `// phpcs:ignore <Sniff>` comment explaining why. Blanket
`phpcs:disable` of the whole standard is rejected.
