# Operation

## What a job consumes

Each brief job's script runs `bin/bc-brief.sh <brief>`, so the job's prompt is the *assembled*
spec: hard rules, standing context, the merged section list (including `config/cadence.local.json`),
the priority rule, the word ceiling, and the source blocks. The job prompt itself carries no content
rules — one source of truth, or a brief starts following the generic sections and ignoring the
operator's overlay.

## Install

```bash
git clone https://github.com/fabiobahia1980/briefcrew ~/briefcrew
cd ~/briefcrew
bash bin/bc-doctor.sh                      # preflight; warnings are the parts not wired yet
cp config/sources.example.json config/sources.json
for f in notes/*.example; do cp -n "$f" "${f%.example}"; done
bash bin/bc-collect.sh 24                  # first real blocks
```

`bc-doctor.sh` exits non-zero only for hard failures (no python3, unreadable config). A missing
`config/sources.json` is a warning: the engine still runs, it just reports the gap.

## Schedule

```bash
bash bin/bc-schedule.sh                     # plan only
bash bin/bc-schedule.sh --apply             # install daily/weekly/monthly + watcher
bash bin/bc-schedule.sh --apply --deliver "inbox,whatsapp:<chat_id>"
bash bin/bc-schedule.sh --remove
bash bin/bc-schedule.sh --apply --only weekly --model <cheap-model>   # staged cutover
```

`--apply` is idempotent: a job whose name already exists is skipped, not duplicated (`--remove`
rebuilds). A script-only job cannot deliver to the Inbox — Hermes writes no run session to file it
under — so the watch job posts to the WhatsApp target when one is configured, and stays `local`
otherwise. (the refresh and watch jobs always come with them), which
is what a migration needs: run one brief beside the system it replaces before retiring anything.
`--model` pins a cheap model on the refresh job, which is the only part of the pipeline that spends
tokens on a timer.

It registers five jobs: `briefcrew-{daily,weekly,monthly}` (the briefs), `briefcrew-refresh`
(every 3h, an agent turn that refreshes the mail/calendar cache) and `briefcrew-watch`
(`--no-agent`). It writes four shims into `~/.hermes/scripts/` (`briefcrew-{daily,weekly,monthly,watch}.sh`) and
registers four jobs. The shims contain no logic — cron passes no arguments, so a wrapper per
window is the only way to vary the window per job. Re-run `--apply` after changing a schedule in
`config/cadence.json`; delete the old job first if the name collides.

Non-Hermes schedulers: skip `bc-schedule.sh` and run

```bash
bash bin/bc-brief.sh daily --blocks-only     # stdout: the blocks
bash bin/bc-brief.sh daily                    # stdout: full prompt, paste into any agent
```

## Health: what "healthy" means

| Signal | Healthy | Meaning when it is not |
|---|---|---|
| watcher stdout | empty | a source is down, config is invalid, or a brief stopped landing |
| `state/last-<brief>.stamp` | fresh within 26h / 192h / 800h | the job is not firing, or is failing before the stamp write |
| `bc-collect.sh 24` | one block per configured source | a block is missing → the source is not in `config/sources.json` |
| a block | lines, `quiet:`, or `unavailable:` | anything else is a collector bug |
| `bc-connector-cache.py status` | `ok` for mail and calendar at 6h | `STALE`/`NEVER` → the refresh job is paused, failing, or never created |

Alerts are printed by scripts, not narrated by a model. That is what makes the supervision free:
an hour with nothing wrong costs zero tokens.

## A brief is late, empty, or wrong

1. `bash bin/bc-audit.sh --live` — tests, then a per-source record count at 24/168/720h, then
   stamps. This separates "no data" from "no job" in one command.
2. No block for a source → the source is missing from `config/sources.json`, or its `id` is not
   the one `cadence.json` names. `bc-audit` prints the ids it actually found.
3. A block says `unavailable:` → fix the command, not the prompt. `bash bin/bc-collect.sh 24
   --only <id>` shows the reason on its own.
4. Block is right but the brief is wrong → the spec drifted from `cadence.json`. The config wins;
   edit the spec.
5. Block and brief are both right but the reader got nothing → the job's delivery target, not the
   pipeline. `hermes cron list` and the job's run history.

## Re-tuning

- **Too long:** lower `word_ceiling`, or cut a section. Do not add "be concise" to a prompt.
- **Too noisy:** lower a source's `cap`, or narrow its section rule. A cap is a ranking decision
  made once, at config level, instead of every morning.
- **Too quiet:** the sources are probably `quiet:` because the window is wrong (a 24h brief over
  a weekly digest). Check `bc-audit`'s table: if 24h is empty and 168h is full, the collector is
  fine and the cadence is wrong.

## Data handling

- `state/` and `notes/*.md` are gitignored. Briefs contain personal facts; do not commit them.
- Collectors are read-only over external systems. Nothing in `bin/` writes outside this home.
- If you publish a fork, scrub `config/sources.json`, `notes/` and `state/` first — the engine is
  reusable, the data is not.
