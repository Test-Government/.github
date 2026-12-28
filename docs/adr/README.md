# Decisions

One file per decision, numbered. A record is not edited after it is accepted, except its status
when a later one replaces it. Format: context, decision, consequences. Write one when a choice
would otherwise be argued again or quietly undone; anything smaller is a commit message.

| ADR | Title | Status |
|---|---|---|
| [0001](0001-project-state-in-repository-markdown.md) | Project state lives in repository Markdown; issues are opened late | accepted 2026-11-26 |
| [0002](0002-free-plan-repository-rulesets.md) | The organisation stays on the free plan; protection is per repository | accepted 2026-11-26 |
| [0003](0003-renovate-merges-on-green.md) | Renovate's updates merge on green, unread; they are read afterwards | proposed 2026-12-28 |
