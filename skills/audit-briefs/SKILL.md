---
name: audit-briefs
description: Use when a scheduled brief stopped landing or started lying.
metadata:
  internal: false
---

# Auditing a brief pipeline

A brief system fails in five ways, and four of them look identical to the reader: "nothing
happened". This procedure separates them with commands, never with an opinion.

## 0. One command first

```bash
bash bin/bc-audit.sh --live
```

It prints: the contract test result, a per-source record count at 24h / 168h / 720h, and the
last-run stamp per brief. Read it before touching anything — it usually names the layer that is
broken.

## 1. Fingerprint the failure

| Symptom | Likely layer | Check |
|---|---|---|
| brief never arrived | scheduler | `hermes cron list`, then the job's run history |
| brief arrived with a section saying `unavailable` | collector | `bash bin/bc-collect.sh <hours> --only <id>` |
| brief arrived, section silently missing | spec drift | `config/cadence.json` vs the brief's `.agents/skills/*/SKILL.md` |
| brief arrived, facts are wrong or invented | writer | re-read the blocks; if the block does not contain it, the spec is too permissive |
| brief arrived, too long | budget | `word_ceiling` in the config; a model cannot enforce a ceiling alone |
| block empty but the source has data | window | the record's `ts` is outside the window, or unparseable and dropped |

## 2. Verify a collector without waiting for a schedule

```bash
bash bin/bc-collect.sh 24 --only mail
bash bin/bc-collect.sh 168 --only mail     # the weekly window is the one that hides failures
python3 bin/bc-collect.py --hours 24 --json | python3 -c 'import json,sys; [print(b["id"], b["error"] or b["count"]) for b in json.load(sys.stdin)["blocks"]]'
```

A source that is fine at 24h and empty at 168h is usually fine (a quiet week). A source that is
`unavailable` at both is a broken command, and the reason string says which part.

## 3. Verify the brief assembly

```bash
bash bin/bc-brief.sh daily --blocks-only    # what the model will actually see
bash bin/bc-brief.sh daily | head -40       # rules, sections, ceiling, then blocks
```

Check that every section in `cadence.json` names a source that produces a block. A section
naming `metrics` when no `metrics` source exists is the most common silent gap.

## 4. Verify a fix

```bash
bash tests/run-tests.sh
```

Any change to the engine must keep the 28 contract checks green, and any new failure mode must
arrive with a test that fails without the fix. A fix verified by reading the code is not
verified.

## 5. Report honestly

When you report back, give: which layer, which command proved it, what changed, and what is
still not covered. "Fixed it" without a command output is the same as "unavailable" — a claim
with no evidence.
