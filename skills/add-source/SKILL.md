---
name: add-source
description: Use when adding a feed, mailbox, repo, calendar or database to briefcrew.
metadata:
  internal: false
---

# Adding a source to briefcrew

A source is one block in every brief that names it. Adding one takes three edits and one test
run; doing it in that order is what keeps "the brief showed nothing" distinguishable from "the
collector was never wired".

## 1. Decide the type before writing code

| Type | Use when | Cost |
|---|---|---|
| `jsonl` | something already appends one JSON object per record | cheapest, no parsing |
| `cmd` | anything with a CLI: `gh`, `git`, `sqlite3 -json`, a connector wrapper, `curl \| jq` | one process per run |
| `files` | a folder whose files *are* the items (notes, tickets, drops) | mtime is the timestamp |
| `rss` | feeds and Atom, including most blog/status pages | network at every run |

Prefer `jsonl` or `cmd`. Scraping is the last resort: it needs a live browser, breaks silently,
and its failure looks like a quiet day.

## 2. Make the command print records, or nothing

Every `cmd` source must print JSON objects, one per line, and nothing else on stdout:

```bash
{"id":"msg-881","ts":"2026-12-10T07:41:00-03:00","kind":"dm",
 "title":"Alice asked about the vendor renewal","body":"waiting since yesterday",
 "meta":{"who":"Alice","waiting_hours":19}}
```

Rules that decide whether the block is trustworthy:

- `ts` is required — a record with no date cannot be placed in a window, and the collector
  drops it rather than guessing.
- `kind` drives ordering: `deadline`, `dm`, `mail`, `event`, `case`, `commit`, `task`,
  `note`, `metric`.
- `id` is the dedupe key. Use the provider's own id, not a counter.
- **Exit non-zero when the source is broken.** That produces `unavailable: command exited N`,
  which the brief reports. Printing a placeholder record instead is the one unforgivable bug: it
  makes a dead source look like real data.
- Keep stdout clean. Logs and progress go to stderr, or they will be parsed as records.

## 3. Register it

```bash
python3 - <<'PY'   # or edit config/sources.json by hand
import json
p = "config/sources.json"
cfg = json.load(open(p))
cfg["sources"].append({"id": "metrics", "label": "Metrics", "type": "cmd",
                       "cmd": "python3 bin/bc-metrics.py", "cap": 10})
json.dump(cfg, open(p, "w"), indent=2)
PY
```

Then name it in `config/cadence.json` under the briefs that should see it (`"source": "metrics"`).
A source nobody names still renders in blocks and wastes the model's attention — so either name
it or leave it out of the JSON.

## 4. Prove it, in this order

```bash
bash bin/bc-collect.sh 24 --only metrics          # one block, real data
bash bin/bc-collect.sh 720 --only metrics         # the monthly window is not empty
bash bin/bc-brief.sh daily --blocks-only | grep -A3 "## Metrics"
bash tests/run-tests.sh                            # the contract still holds
```

If the first command prints `unavailable:`, fix the command — do not continue to step 5.

## 5. Say what it cannot do

Every source has a blind spot (publications but not filings, events but not cancellations,
commits but not uncommitted work). Write the blind spot in the source's `note` field and in the
brief's section rule. A reader who knows the blind spot can compensate; one who does not will
trust the wrong silence.
