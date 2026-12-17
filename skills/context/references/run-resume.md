# Continue an interrupted run

For `fix`, `remediate` and `upgrade`, when `run-manifest.sh open` printed a run (`run-manifest.md`, "Find an unfinished
run").

## Ask

Show what `open` printed: target, age, phase, finished work and next step, for each run that matches. For `fix`, a run
matches when it is about the same bug or finding. Name each `Continue confirms it` gate with its date and file, and say
that continuing confirms it (the rule: `approval-gate.md`, "Continued runs"). Name the `ASK AGAIN` gates as still open. Say so when the last entry is so recent that another session may
still be working on it. Then ask, and wait for the answer:

| Answer | Do |
|--------|----|
| Continue | See below |
| Start fresh | `finish <old run id> aborted --reason="started fresh"`, then `start` a new run. The old files, commits and branch stay, and you say where they are. Nothing that was approved in the old run is approved in the new one |
| Stop | Change nothing. The run stays open |

"Continue" confirms the gates you named, and nothing else.

## Continue

```bash
DOCS_ROOT={output_root} bash "${CLAUDE_PLUGIN_ROOT}/skills/context/scripts/run-manifest.sh" resume <run id>
```

Go on with the same run id. Exit 0: everything is as the run left it. Exit 3: something changed or could not be compared.
Tell the user what, before any other work. Exit 1 or 2: the state cannot be used, so treat it as a fresh start and say so.

| It prints | Do |
|-----------|----|
| `approval: … Continue confirms it` | You named it in the question: do not ask again for what that file describes. You did not: ask |
| `approval: … ASK AGAIN` | Run that gate again with the present content, before any work that it covers. Work that is already committed stays |
| `file: … CHANGED` | Read the file again and use the new text |
| `file: … missing` | Do the phase that writes it again |
| `code: CHANGED …` | Find out whose change it is: the run's own half-finished edit or somebody else's. Never discard it without asking. Check the evidence in the changed files again. When the approved text no longer fits the code, correct it and run its gate again |
| `code: not compared …` | Say that changes since the stop cannot be seen, and check the evidence again |
| `plugin: … -> …` | Follow the phases as the skill describes them now |

Then read the saved files, not only the manifest, and go on at `next`. A finished task is not repeated, but it counts as
finished only when its result is there:

| Skill | Read | A task is finished when |
|-------|------|-------------------------|
| `fix` | `collect.md`, `reproduction.md`, `rca.md` in the dossier | its `[bug-fix]` commit is on the branch |
| `remediate` | the plan's JSON | a commit on the branch has its `Closes-Finding: <fingerprint>` trailer, or its outcome `deferred`, `still-open` or `pending-manual` was recorded |
| `upgrade` | `{output_root}/runs/{run id}/plan.md` | its commit is on the branch |

The skill's own checks at the start still apply, such as the clean working tree in `remediate`. The report says that the
run was continued, and what had changed.
