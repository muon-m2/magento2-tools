---
name: security
version: 2.2.1
description: >-
  Security audit of a Magento 2 site or module: dependency CVEs (composer audit), Adobe patch
  state, leaked secrets, Marketplace EQP rules, cross-module patterns. Use for a security review
  or pre-release security check. Security as part of a general code review: review.
---

# Magento 2 Security Audit

Deep security audit beyond what `review` does. Adds:

- Live `composer audit` for **dependency advisories** (no shipped advisory data)
- **Adobe patch-state verdicts** via `vendor/bin/patch-status` (is APSB-XX applied?)
- **Marketplace EQP** (Extension Quality Program) static rules
- **Secret scanning** across the repo
- **Magento-specific patterns** beyond Tier 1 review (anti-CSRF tokens, session
  security, cookie flags, etc.)
- **Cross-module collision** detection

`review` continues to handle per-module security findings. This skill is
**broader** (cross-module, dependency-level, repo-level).

## Core Rules

- **No prod credential prompts.** This skill never asks for production secrets. Secret
  scanning is read-only.
- **No shipped advisory data.** Dependency advisories come from a live `composer audit`
  and Adobe's own `vendor/bin/patch-status`; when either source is unavailable the run
  says so in `scanner_errors` ("advisories were NOT checked") instead of silently
  passing. Offline runs therefore cover secrets/EQP/patterns only — stated in the report.
- **JSON + SARIF always.** Output the shared findings schema; the Phase 7 script writes it. SARIF for GitHub Code Scanning.
- **Tool-agnostic.** Falls back to regex-based secret detection when `gitleaks` /
  `trufflehog` are unavailable.
- **Severity calibrated to PCI/GDPR impact.** A finding that elevates PCI scope or
  exposes PII is Critical or High by default.
- **Shared rules.** Run scripts, do not read them: `--help` shows the inputs. Open a reference at the phase that names
  it, not before. Full text, for a doubtful case: `context/references/shared-rules.md`.

## Workflow

### Phase 0 — Context Resolution

Use the context document already in this conversation, else invoke `context` ("Reusing the context" in `context/SKILL.md`). Capture Magento version, PHP version, edition, and
`{ctx.runner}` — the runner is not optional here, see Phase 2.

### Phase 1 — Scope

- Default: all custom modules under `{vendor_lower}/`.
- Optional: include `vendor/` (third-party-module scan).
- Optional: include Magento core (CVE-matching only; no source-edit recommendations).

### Phase 2 — Dependency Audit

| Check | Source |
|-------|--------|
| `composer audit` | Composer's built-in advisory database (Packagist + FriendsOfPHP; live, needs network) |
| Roave Security Advisories | `roave/security-advisories` package |
| Per-advisory patch state | `vendor/bin/patch-status`, when the store ships it — see below |

Findings include CVE ID, severity, affected package, fixed version, upgrade path. Both
sources are live: nothing is matched against data shipped inside this skill, so results
are current by construction. The cost is stated honestly — an offline run checks no
advisories, and `scanner_errors` carries the "advisories were NOT checked" line.

#### Patch state, and why `RUNNER` matters

Adobe decoupled "is this fixed" from "what version am I": isolated patches and hotfixes
carry security fixes with **no version bump**, so `composer.lock` cannot see patch state
and an in-range version does not prove vulnerability. `advisory-scan.sh` resolves this
with **`vendor/bin/patch-status`** — Adobe's own verdict tool. It ships *inside* the
security patches and consults Adobe's advisory registry, so it answers the question
directly for every advisory in that registry: `VULNERABLE` becomes a finding,
`PROTECTED` and `NOT_APPLICABLE` are nothing-to-do by Adobe's own definition, `UNKNOWN`
carries no information worth a finding.

**Pass `RUNNER={ctx.runner}`, from the project root.** The tool is PHP and shells out to `patch(1)`, so on a
Dockerised stack it only runs inside the app container. A container runner is also asked whether the tool
exists: `vendor/` may live only in the container. Without `RUNNER` the script takes the runner of the context.

Two traps worth knowing when reading the output:

- **The tool's exit code is not a success signal** — without `patch(1)` it prints an
  error and still exits 0. Validity is decided by parsing the JSON, never by `$?`. A
  present-but-unusable tool leaves an explanatory line in `scanner_errors`.
- `PATCH_STATUS=0` opts out entirely, for operators who would rather the scanner not
  execute a binary from the tree it is scanning (`CVE_PATCH_STATUS` is honoured as a
  legacy alias).

### Phase 3 — Secret Scan

| Check | Pattern |
|-------|---------|
| API keys in code/config | Provider-specific patterns (AWS, Stripe, etc.) |
| Encrypted-keyless secrets in `etc/config.xml` defaults | Sensitive paths with non-empty defaults |
| `.env` committed | git history check |
| Auth tokens in logs | Token formats in `var/log/` |
| Hardcoded passwords | Pattern match `define('PASSWORD'...)` |

Tooling: prefer `gitleaks` or `trufflehog` if available; fall back to regex pack from
`references/secret-patterns.md`. The Phase 7 script runs all of this.

### Phase 4 — Magento Static Pattern Pass

Beyond review's Tier 1 — see `references/security-checklist.md` for the full catalogue.

| Check | Pattern |
|-------|---------|
| Public REST endpoints with `anonymous` ACL | `webapi.xml` resource=`anonymous` |
| Admin controllers missing form key validation on POST | grep + AST |
| `<preference>` rewriting core security-sensitive classes | DI graph walk |
| Insecure cookie flags | `setSecure(false)`, `setHttpOnly(false)` |
| Session writes in observers | Risk of session fixation |
| Cron jobs running as web user (not magento user) | crontab.xml ownership |
| ACL resource using wildcards | `*` in ACL ID |
| GraphQL resolvers without auth check on mutations | Static check on resolver class |

### Phase 5 — Marketplace coding-standard checks

Run the Magento coding standard — the publicly runnable part of the Marketplace Extension
Quality Program (there is no `m2-coding-standard` / `magento-marketplace-eqp` binary):

- `{ctx.runner} vendor/bin/phpcs --standard=Magento2 {target}` (install `magento/magento-coding-standard`).
  `{target}` as the runner sees it: no `{ctx.magento_root}/` behind a container runner (`references/eqp-rules.md`)
- optionally `vendor/bin/phpstan analyse {target}` and `vendor/bin/phpmd {target} text cleancode,codesize`

If `phpcs` / the `Magento2` standard is not installed, skip this phase and report it
(do not silently pass). Map findings to the shared severity scale per
`references/eqp-rules.md` (subcategory = the PHPCS sniff code).

### Phase 6 — Cross-Module Pattern Pass

Cross-cutting checks, run by the Phase 7 script.

| Check | Pattern |
|-------|---------|
| Two custom modules both `<preference>` the same interface | di.xml walk |
| Module dependency cycle | composer.json + module.xml graph |
| Disabled modules referenced as `<sequence>` | Status check |
| Multiple modules registering same cron job name | crontab.xml walk |

### Phase 7 — Report

1. **JSON and SARIF**, by the script. It runs the advisory, secret and cross-module scanners itself:

   ```bash
   TARGET_MODULE=<Vendor_Module|site> TARGET_PATH=<path> SCOPE=<module|site|vendor> \
   SCAN_ROOT={ctx.module_dir} COMPOSER_LOCK={ctx.magento_root}/composer.lock \
   RUNNER="{ctx.runner}" DOCS_ROOT=<output_root> \
   bash ${CLAUDE_SKILL_DIR}/scripts/build-findings.sh > /dev/null
   ```

   It saves the `.json` and the `.sarif` file and prints the path on stderr: `INFO: emit-json: wrote {path}`. Standard
   output repeats the whole JSON, so it is dropped here. Exit 0: saved, findings or not. Any other code: no usable report,
   read the message.
   Run it from the project root. When the runner does not answer, the Adobe patch-state verdicts are missing, and
   `scanner_errors` says so (Phase 2).
2. **Markdown**, written by you under the printed base name, for people to read next to the JSON:
   - Magento + PHP + edition + dependencies summary
   - Critical/High findings (top of report)
   - Per-module breakdown
   - Advisory summary (with upgrade paths) — and, when advisory sources were skipped
     (offline, composer missing, patch-status absent), a "Skipped advisory checks" note
     naming what was NOT checked
   - Secret-scan summary (with remediation steps)
   - EQP findings
   - Cross-module findings
   - Skipped checks and `scanner_errors`

## Execution Mode

Default: **auto**: `agents` when the context-budget hook attached a note, else `inline`. Flags, the user's words and
`{ctx.execution_mode}` come first, in that order.

In `agents` mode the judgement passes go to the read-only `reviewer` agent with the dimension **Security** and
`model: "opus"`, and this skill owns synthesis; read `context/references/execution-modes.md` before you dispatch. The
scanner scripts run as scripts in both modes. Name the mode in the report.

## Severity Calibration

Use the shared five-point scale (`context/references/severity.md`) with the
security-specific anchors **and the PCI / GDPR severity bumps** in
`references/severity-security.md` (the authoritative calibration matrix for this skill).

## Inputs

```
/security [--module=<Vendor>_<Module>[,…]] [--scope=module|site|vendor] [--include-magento-core]
          [--format=markdown|json|sarif] [--agents|--inline] [--docs-root=<path>]
```

Bare module names, separated by spaces, mean the same as `--module=`.

Shared flags, old spellings and the limits of `--yes`: `context/references/cli-contract.md`.

## Outputs

```
{output_root}/audits/{Vendor}_{Module}-security-{date}.{json,sarif,md}   # module
{output_root}/audits/security-{scope}-{date}.{json,sarif,md}             # site or vendor
```
`{output_root}` is the `--docs-root` value, else `{ctx.docs_root}` (`.docs`) in the project root, never inside Magento.

## Reference Files

- `references/security-checklist.md` — Phase 4: the full catalogue.
- `references/secret-patterns.md` — Phase 3, only when you judge a regex hit: the patterns by provider.
- `references/eqp-rules.md` — Phase 5: PHPCS sniff to severity.
- `references/pci-context.md` — only when a finding touches payment or card data.
- `references/severity-security.md` — Phase 7: severity anchors.
- `context/references/finding-shape.md` — only when you write findings of your own (manual or agent pass).

## Scripts

- `${CLAUDE_SKILL_DIR}/scripts/secret-scan.sh` — `gitleaks` / `trufflehog` wrapper + regex pack fallback.
- `${CLAUDE_SKILL_DIR}/scripts/advisory-scan.sh` — live `composer audit` + Adobe
  patch-state verdicts from `vendor/bin/patch-status`. Honours `RUNNER` and
  `PATCH_STATUS` (Phase 2). Degrades loudly into `scanner_errors` when offline.
- `${CLAUDE_SKILL_DIR}/scripts/cross-module-scan.sh` — di.xml + composer.json graph walker.
- `${CLAUDE_SKILL_DIR}/scripts/build-findings.sh` — runs the three above and saves JSON and SARIF (Phase 7).

## Acceptance Criteria

- Identifies every committed `.env` style file or `define('SECRET'...)` line.
- Identifies CVEs in `composer.lock` with severity, affected version, fixed version.
- Cross-module collision report is complete (no missed dual `<preference>`).
- Output is SARIF-compatible for GitHub Code Scanning ingestion.

## Related Skills

| Phase | Skill |
|-------|-------|
| 0 | `context` |
| (optional, on CVE fix) | `upgrade` |
