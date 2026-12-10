---
name: monthly-brief
description: Editorial spec for the 720h brief — the scorecard, not the inbox.
metadata:
  internal: true
  briefcrew: true
---

# Monthly brief (720h window)

Loaded by `briefcrew-monthly`, or run `bin/bc-brief.sh monthly`. Thirty days is longer than a
person's working memory, so this brief is the only place where "I meant to deal with that" is
still visible.

**`config/cadence.json` is authoritative** for sections, caps and the word ceiling. The shape
is scorecards plus a short narrative, not an inbox.

## What is different from the weekly brief

1. **Scorecards, not lists.** Per channel: volume, what is still owed, what went quiet. A
   bullet list of thirty days of items is a failure — summarize the pattern and name only the
   threads that are actually still open.
2. **Ageing is the headline.** A thread unanswered for more than two weeks is either a real
   obligation the reader is avoiding or a decision to drop it. Surface it as one.
3. **Nothing that passed silently.** A deadline that went by without a filing, a project with
   uncommitted work that exists nowhere else, a case that has not moved: these are the items a
   monthly brief exists to catch.
4. **Month at a glance is week by week**, one bullet per week. It is a spine, not a summary of
   the sections below it.
5. **Ranking shifts to commitments.** Dated commitments and people waiting come first, then
   network maintenance, then visibility work (posting, publishing, outreach).

## Same hard rules as every brief

- Ceiling is hard. Only what the blocks support. `unavailable` is stated, never patched.
- Priority actions: max as configured, imperative, consequence-ranked.
