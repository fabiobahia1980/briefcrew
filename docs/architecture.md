# Architecture

briefcrew is deliberately small: one collector engine, one renderer, three specs, one watcher.
Its value is in the split, not in the code volume.

## The pipeline

```
config/sources.json ──┐
                      ├─▶ bc-collect.py ──▶ blocks ──▶ brief skill + cadence.json ──▶ brief text
notes/*.md ───────────┘         │                                              │
                                │                                              ▼
                          `unavailable: why`                            state/last-<brief>.stamp
                                │                                              │
                                └──────────▶ bc-watch.sh ◀──────────────────────┘
                                             (--no-agent, silent unless broken)
```

Four stages, each replaceable, plus one leg that exists because the provider has no CLI:

```
hosted connector (agent turn, every 3h) → bc-connector-cache.py write → state/connectors/
                                                                              │
                                                                    read (zero tokens)
```

1. **Collect** (`bin/bc-collect.py`) — reads `config/sources.json`, applies the window, prints
   one `## <Label> (window Nh)` block per source. It has no opinion about importance.
2. **Assemble** (`bin/bc-brief.sh`) — combines the blocks with the brief's standing context and
   its section spec from `config/cadence.json` into one prompt.
3. **Write** (the model, at the cron fire) — reads the blocks, emits a body under the ceiling.
4. **Supervise** (`bin/bc-watch.sh`) — checks config, sources and brief stamps; prints a line
   only when something is wrong.

## Why the collector/editor split is the design

A single agent asked to "read my mail and write my brief" has to invent when the mailbox is
unreachable, because nothing in its context says *unreachable* — it just has less text. The
collector makes reachability a fact in the text: `unavailable: IMAP auth failed` or
`quiet: no records in window`. After that, "did it read the source?" is answerable by reading
the output, and the model's job narrows to judgment.

That is also why collectors are scripts and not prompts: a script cannot be talked into
optimism, and it costs no tokens to run on a schedule where nothing changed.

## Invariants

1. One block per source, always — even for failures, even when empty.
2. The window is a horizon in both directions: an appointment four hours ahead belongs to a
   24h brief as much as a message four hours old. Lookback is `now - hours`, lookahead is
   `now + hours`.
3. Exit 0 from the collector unless the collector itself is broken. A dead feed is data.
4. Records without a parseable `ts` are dropped, never dated by guess.
4. The window is applied at collection time, not by the writer. A 720h brief cannot see 30 days
   of a 24h collector.
5. The brief reads blocks and standing context, nothing else. No tools, no web, no memory.
6. The ceiling, section list and caps come from `config/cadence.json`. Changing the brief's shape
   is a config edit, not a prompt edit.
7. `state/` is output, never input to reasoning beyond the stamp check.

## Module map

| Path | Responsibility | Must not |
|---|---|---|
| `bin/bc-collect.py` | sources → blocks, window filtering, dedupe, caps | rank, summarize, call a model |
| `bin/bc-collect.sh` | window wrapper for cron (cron passes no args) | contain logic |
| `bin/bc-brief.sh` | blocks + notes + spec → prompt | edit a block |
| `bin/bc-schedule.sh` | install/re-time jobs, write per-window wrappers | hold cadence data |
| `bin/bc-connector-cache.py` | validate/normalise connector payloads, serve or refuse | call a provider |
| `bin/bc-watch.sh` | health lines, silence when healthy | run a model |
| `bin/bc-audit.sh` | tests + per-source window table | claim health it did not measure |
| `tests/run-tests.sh` | the contract, as executable checks | touch the network |

## Extending

- **New source type** (e.g. `sqlite`, `imap`): add a loader in `bin/bc-collect.py`, register it in
  `LOADERS`, add a fixture and two tests (in-window, unavailable). A loader without the
  unavailable path is not done.
- **New brief** (e.g. quarterly): add an entry to `config/cadence.json` with its window, ceiling
  and sections in `config/cadence.local.json`; the job's script assembles the prompt, so no tracked
file needs editing and no skill file is consulted at run time
  `bin/bc-schedule.sh --apply`. No engine change.
- **Different scheduler**: ignore `bc-schedule.sh` entirely and call
  `bin/bc-brief.sh <name> --blocks-only` from any timer, then feed the blocks plus the spec to
  whatever model you use.

## What is deliberately not here

No vector store, no memory layer, no ranking model, no web UI. Each of those would move judgment
away from the writer or add state that a restart can corrupt. The system is meant to be readable
end to end in one sitting.
