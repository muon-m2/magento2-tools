# Doctor

`scripts/doctor.sh` prints one page about the setup of the plugin in the current project. `/magento2-tools:doctor` runs it.
It changes nothing, also not the context cache. Only `--baseline` writes a file.

## What it looks at

| Section | Answers |
|---------|---------|
| Project and runner | Which PHP is used and why, whether it answers, whether there is a Magento CLI. For a recognised stack: whether it runs and how to start it, which paths the container shares with the host, a `Docker user:` that the container does not have, and an `app/code` that you cannot write to (`stack.readonly`) |
| Tools | Where each tool is: host, container or `vendor/bin`. For a missing one the reason, the effect and what to do. PHP on the host is not needed when a container runs PHP; `tool.php` is a problem only when nothing runs it |
| Context cache | Age, which input changed since, and values that are wrong although no input changed |
| Project settings | `.claude/m2.json`, rules, templates, theme files, waivers: valid, and used at all |
| Hooks | Both hooks get sample input in a temporary folder. Whether Claude Code has loaded them shows `/hooks` |
| Store check | Only with magerun2: failed checks of `sys:check` |

`PROBLEM` makes results worse or stops a skill. `note` is for information and never fails `--check`. `known` is a
problem from the baseline.

## Options and exit codes

| Option | Effect |
|--------|--------|
| none | Prints the page. Exit 0, also with problems |
| `--json` | The same as JSON: `sections`, `problems` with `id`, `text`, `fix` and `known`, and `newProblems` |
| `--baseline` | Writes the problems of now to `.claude/m2/doctor-baseline.json`. Commit the file |
| `--check` | For CI. Exit 1 only for a problem that is not in the baseline. Without that file every problem is new |

Exit 2: wrong options, no `python3` with `--baseline` or `--check`, a broken baseline, or the project could not be examined.

The baseline compares the `id`, so a changed text is no new problem. Solved problems are named, and go out of the
file with the next `--baseline`. Write it in the environment that runs `--check`: a laptop has other tools than CI.

## magerun2

Optional, and only through `scripts/magerun.sh`. It takes exactly one of these names, without arguments:

| Command | Adds to what bin/magento tells | Used by |
|---------|-------------------------------|---------|
| `sys:check` | Faults in folders, PHP extensions, MySQL and base URLs | doctor |
| `indexer:list` | State and last update of each indexer, as data | the pending work of `deploy` |
| `sys:cron:list` | The cron jobs that Magento knows, with their schedule | `debug` |
| `sys:cron:history` | The last cron runs and their result, without a database query | `debug` |

All others are refused: some change the store, and some print secrets. `sys:info` prints the encryption key.
Exit 0: ok, 1: it failed or took too long, 2: refused, 3: magerun2 is not installed, go on without it.
