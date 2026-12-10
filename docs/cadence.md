# Cadence — what each brief is for

Three horizons, three different questions. The mistake this document exists to prevent is
treating them as one brief at three lengths: a weekly that is "five dailies" and a monthly that
is "four weeklies" both end up as long lists nobody finishes.

`config/cadence.json` is authoritative for numbers. This file explains why each section earns
its place.

## daily — 24h, 07:00, 265 words

Question: **what needs me today?**

| Section | Why it exists | Typical failure |
|---|---|---|
| Today | the only section with a clock | listing a multi-day block as today's appointment |
| Needs a reply | mail is where obligations arrive | counting newsletters as pending replies |
| Messages | a human waiting outranks content | ranking by volume instead of by wait time |
| Projects | yesterday's work, named | counting other people's commits as progress |
| Cases | a dated obligation can outrank everything | quoting a number without its date |
| Tasks due | the small, forgotten commitments | duplicating what Today already said |

3 priority actions, ≤20 words each, imperative, ranked by consequence.

## weekly — 168h, Monday 08:00, 470 words

Question: **what actually moved, and what has quietly stopped?**

The differences that matter:

1. **Age is the story.** Anything still owed at the end of a week outranks anything new.
2. **Trends beat items.** One line on direction ("nine messages from X, all answered but the
   last") beats nine bullets.
3. **The stalled project must be named**, with how long it has been idle and the one action that
   restarts it. A week is the horizon at which quiet work disappears from the reader's model of
   their own week.
4. **Recurring meetings compress to one line.** The calendar is context, not a diary.

5 priority actions.

## monthly — 720h, 1st 08:00, 440 words

Question: **what did this month amount to, and what passed silently?**

| Section | Why it exists |
|---|---|
| Month at a glance | a spine of the month, week by week — not a summary of the sections below |
| Mail worth answering | only what is still open, oldest first |
| Messages scorecard | volume, who is still owed an answer, active vs parked groups, threads quiet >2 weeks while still owing |
| Cases | moved / stalled / dates ahead / a deadline that passed without a filing |
| Projects | per project: moved and by whom; idle since when; uncommitted work older than the window |
| Tasks | the residue that never got done |

6 priority actions, ranked: dated commitments and people waiting → network maintenance →
visibility work.

## Why ceilings are numbers, not adjectives

"Keep it short" is unenforceable and unverifiable. 265 / 470 / 440 are countable, testable, and
they force a ranking decision: when the fourth item does not fit, the writer has to decide which
of the four matters, which is precisely the judgment the reader is paying for.

## Changing cadence

1. Edit `config/cadence.json` (window, ceiling, `priority_max`, sections, `schedule`).
2. If the section's *intent* changed, edit the matching `.agents/skills/<brief>/SKILL.md`.
3. `bash tests/run-tests.sh` — the cadence sanity test enforces ordered windows and that every
   daily section names a source.
4. `bash bin/bc-schedule.sh --apply` to re-time the jobs (schedules are read from the config).
