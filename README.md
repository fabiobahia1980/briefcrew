# briefcrew

### Three briefs. One source layer. No invented facts.

briefcrew is an **agent distro** for scheduled briefs: a portable directory of instructions,
specs, scripts and state conventions that turns a general-purpose agent into a steward that
publishes a daily, a weekly and a monthly brief from the same collectors — without the failure
mode every AI summary has, which is inventing a plausible morning when the feed is down.

The clone **is** the install. There is no app, no server, no database. You point it at sources,
it prints blocks, a model writes the brief under a hard ceiling, and a zero-token watcher wakes
nobody unless something breaks.

```
                 you (the reader)
                        │  chat: "add my calendar", "the mail block is lying"
                        ▼
        ┌────────────────────────────────────┐
        │ briefcrew home       (this repo)   │
        │ AGENTS.md · config/ · notes/       │
        │ collects → blocks → brief → stamp  │
        └───┬──────────────┬─────────────┬───┘
            │              │             │
      ┌─────▼─────┐  ┌─────▼─────┐ ┌─────▼─────┐
      │  daily    │  │  weekly   │ │  monthly  │   24h / 168h / 720h
      │  07:00    │  │  Mon 08:00│ │  1st 08:00│   one spec each, one ceiling each
      └─────┬─────┘  └─────┬─────┘ └─────┬─────┘
            └──────────────┴─────────────┘
                           │
                  ┌────────▼─────────┐
                  │  source layer    │  jsonl · cmd · files · rss
                  │  bin/bc-collect  │  prints blocks, or `unavailable: why`
                  └────────┬─────────┘
                           │
                  ┌────────▼─────────┐
                  │  watcher         │  --no-agent: prints only when broken
                  └──────────────────┘
```

## What it is not

Not a model, not a harness, not an MCP server, not a SaaS. The only runtime dependencies are
`bash` and `python3` (stdlib). Scheduling is delegated: `bin/bc-schedule.sh` installs Hermes
cron jobs, but every command also works by hand, from `cron`, from a launchd agent, or from any
other harness that can run a script and read a file.

## Features

- **Three horizons, one source layer.** The daily brief, the weekly roll-up and the monthly
  scorecard read the same blocks at 24h / 168h / 720h. Fix a collector once and all three
  improve; a bug can no longer exist in only one of them.
- **Mail and calendar without a fake API.** Hosted connectors are agent-only, so they run as a
  cache pair: a small refresh job moves raw payloads, `bin/bc-connector-cache.py` validates and
  normalises them, and the brief reads with zero tokens. A stale cache fails loudly instead of
  reporting yesterday as today.
- **Declarative sources.** `config/sources.json` names four types — `jsonl`, `cmd`, `files`,
  `rss` — so anything with a CLI (`gh`, `git`, `sqlite3 -json`, a connector, `curl | jq`) is a
  source without writing a parser.
- **The `unavailable` contract.** A dead source renders `unavailable: <one reason>` and the
  brief reports it as a gap. Empty is `quiet:`, and quiet is a fact. There is no code path that
  produces a placeholder record.
- **Ceilings as data.** Word ceilings (265 / 470 / 440 by default), per-section line caps and
  the priority-count rule live in `config/cadence.json`. The model cannot expand its own budget,
  because it is not the thing holding the budget.
- **Zero-token supervision.** `bin/bc-watch.sh` runs with `--no-agent`: it prints a line when a
  source fails or a brief stops landing, and stays silent otherwise, so a healthy fleet costs
  nothing and a broken one is loud.
- **A real test suite.** `tests/run-tests.sh` covers window boundaries at 24/168/720h (both directions), the
  unavailable/quiet/corrupt paths, caps, dedupe, brief assembly and cadence ordering — 28 checks,
  no network, no personal data, no model.
- **Restart-proof and stateless.** Every run re-reads config and blocks. Nothing accumulates in
  memory between fires; `state/` holds only collector output and stamps.
- **Two-tier skills.** `.agents/skills/` holds the internal editorial specs (invisible to
  installer discovery via `metadata.internal`); `skills/` holds standalone skills you can lift
  into any project.

## Quick start

```bash
git clone https://github.com/fabiobahia1980/briefcrew ~/briefcrew
cd ~/briefcrew
bash bin/bc-doctor.sh                       # preflight: python3, git, config, sources
cp config/sources.example.json config/sources.json
for f in notes/*.example; do cp -n "$f" "${f%.example}"; done
bash bin/bc-collect.sh 24                   # your first blocks
bash bin/bc-brief.sh daily                  # a full prompt, ready to paste anywhere
```

Then schedule it (Hermes):

```bash
bash bin/bc-schedule.sh                      # prints the plan, changes nothing
bash bin/bc-schedule.sh --apply              # installs daily/weekly/monthly + the watcher
hermes cron list | grep briefcrew
```

## The three briefs

| Brief | Window | Fires | Shape |
|---|---|---|---|
| daily | 24h | 07:00 daily | Today · Needs a reply · Messages · Projects · Cases · Tasks · 3 priority actions, 265 words |
| weekly | 168h | Mon 08:00 | Calendar · Needs a reply · Messages · Projects · Cases · Tasks · 5 priority actions, 470 words |
| monthly | 720h | 1st, 08:00 | Month at a glance + per-channel scorecards · 6 priority actions, 440 words |

Weekly is not "five dailies": age is the story, trends beat items, and the most stalled project
must be named. Monthly is not "four weeklies": it is scorecards plus the things that pass
silently — deadlines missed, uncommitted work, threads unanswered for weeks. Read
[docs/cadence.md](docs/cadence.md) for why each section exists.

## Documentation

- [docs/architecture.md](docs/architecture.md) — the pipeline, the invariants, and why the
  collector/editor split, and the refresh leg that keeps it.
- [docs/source-contract.md](docs/source-contract.md) — the record schema, the four source types,
  and the rules a `cmd` source must obey.
- [docs/cadence.md](docs/cadence.md) — what each brief is for, section by section.
- [docs/operation.md](docs/operation.md) — installing, re-timing, auditing, and what to do when a
  brief is late or wrong.
- [AGENTS.md](AGENTS.md) — the steward contract and the routing index.
- [skills/add-source](skills/add-source/SKILL.md) · [skills/audit-briefs](skills/audit-briefs/SKILL.md) ·
  [skills/refresh-connectors](skills/refresh-connectors/SKILL.md)
  — standalone skills you can install anywhere.

## Design rules worth stealing

1. **Structured facts are collected, judgment is written.** Scripts decide *what exists*; the
   model decides *what matters*. Mixing those two is where AI summaries start hallucinating.
2. **Every gap is visible.** `unavailable`, `quiet`, `(+N more, capped)`. A reader can always
   tell "nothing happened" from "nothing was read".
3. **The budget lives outside the writer.** A ceiling enforced by config, not by instruction.
4. **Silence is the healthy state.** Alerts are printed by scripts, not narrated by a model.
5. **Test the boundaries, not the prose.** Windows, caps, corrupt input, missing files — that is
   where these systems actually break.

## License

MIT — see [LICENSE](LICENSE).
