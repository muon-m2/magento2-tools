# Mode: `spike`

Time-boxed exploration. Produces code that is explicitly NOT for merge. Skips the review
gates (Critical/High findings logged as info), skips coverage targets, skips deploy.

Pipeline runs Phases 0-1-2-5 only, and saves output to `.docs/spikes/{slug}/`. Report
includes a "Promotion checklist" listing what would need to happen to move the spike to a
real feature.

**Smoke scope (Phase 6B):** entirely skipped. Spikes do not run smoke; the promotion
checklist must include "run full Phase 6B in `feature` mode" as a prerequisite for merge.

**Documentation scope (Phase 7A):** entirely skipped. The promotion checklist must also include
"generate full documentation in `feature` mode" as a prerequisite for merge.

## Escalation

| Trigger | Action |
|---------|--------|
| Spike produces code worth keeping | Suggest re-running in `feature` mode |
