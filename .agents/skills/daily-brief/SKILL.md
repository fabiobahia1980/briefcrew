---
name: daily-brief
description: Editorial spec for the 24h brief — sections, ranking, honesty rules.
metadata:
  internal: true
  briefcrew: true
---

# Daily brief (24h window)

Loaded by the `briefcrew-daily` job, and by anyone running `bin/bc-brief.sh daily`.

**`config/cadence.json` is authoritative** for the section list, per-section line caps and the
word ceiling. This file adds the editorial rules that a JSON file cannot express. If the two
ever disagree, the JSON wins — fix the JSON, not the prose.

## Inputs

The `## <Label> (window 24h)` blocks already in your context. You have no other inputs.

- `unavailable: <reason>` — the source is down. Say so in one short clause where its section
  would have been, and do not fill the gap from memory, a previous brief, or inference.
- `quiet: no records in window` — the source worked and had nothing. That is a fact worth one
  clause ("nothing in mail"), not a section you skip silently if the spec names it.
- `(+N more in window, capped)` — the collector truncated. You may mention the volume; never
  guess what the missing records said.

## Writing rules

1. **Ceiling is a hard limit.** Count before you finish. Going over is a failed run, not a
   stylistic choice. Under is always safe.
2. **Every line must be traceable to a block.** A sender, a time, a number, a case id: if it is
   not in the blocks, it does not go in the brief.
3. **One line per item, no restating.** The brief earns its place by compressing, not by
   repeating the blocks in longer prose.
4. **Rank by consequence, not by volume.** A person waiting on a reply outranks a feed with
   forty entries. A deadline today outranks both. Engagement metrics are context, never a
   priority action.
5. **Say what to do, not what happened.** Priority actions start with an imperative verb and
   carry their reason in the same line.
6. **No filler openers, no sign-off, no meta-commentary** about the brief itself.

## Failure modes to avoid

- Inventing a plausible meeting ("nothing scheduled" is the honest answer when the calendar
  block is quiet).
- Turning `unavailable` into a silent omission, so the reader believes the channel was checked.
- Promoting the loudest channel to P1 because it had the most lines.
- Re-listing a decision the standing context already settled (see `notes/decisions.md`).
