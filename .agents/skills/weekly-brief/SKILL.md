---
name: weekly-brief
description: Editorial spec for the 168h brief — what moved, what stalled, what is owed.
metadata:
  internal: true
  briefcrew: true
---

# Weekly brief (168h window)

Loaded by `briefcrew-weekly`, or run `bin/bc-brief.sh weekly`. The window is a week, so the
brief answers a different question than the daily one: not "what needs me today" but "what
actually moved, and what has quietly stopped moving".

**`config/cadence.json` is authoritative** for sections, caps and the word ceiling.

## What is different from the daily brief

1. **Trend over event.** One line on volume or direction beats five individual items. If the
   week had nine messages from one person, "nine from X, all answered except the last" is the
   line, not nine bullets.
2. **Age is the story.** Anything still owed an answer at the end of a week is more important
   than anything new. Name how long it has waited.
3. **Stalled work must be named.** The single most idle active project, with how long it has
   been idle and the one action that would restart it. A week is exactly the horizon where
   quiet projects disappear from a reader's model of their own work.
4. **Progress by whom.** Commits or files written by other people are not the reader's
   progress. Say so when that is what the block shows.
5. **No weekday play-by-play.** The calendar section compresses recurring things; a week of
   the same standup is one line.

## Same hard rules as every brief

- Ceiling is hard. Traceable lines only. `unavailable` is stated, never patched.
- Priority actions: max as configured, imperative, consequence-ranked.
- Nothing that `notes/decisions.md` already settled reappears as an action.
