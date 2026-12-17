---
description: Where the tokens of a session went — by skill, by subagent type, by file read (usage). Use when explicitly asked for token usage or cost drivers.
argument-hint: "[--session=<id>] [--list] [--since=<ISO 8601 time>] [--top=<n>] [--json]"
disable-model-invocation: true
---
Run this script once, with these arguments added to it verbatim: $ARGUMENTS

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/usage.sh"
```

Show its output as it is, with the `INFO` line that says which session was taken. Then name the largest cost driver in
one sentence. The cost is a relative unit, not money. Do not open the transcript: it holds the whole conversation.
Exit code 1 means that no transcript was found or that it is not readable, 2 a wrong argument: show the message and stop.
