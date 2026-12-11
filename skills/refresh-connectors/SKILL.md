---
name: refresh-connectors
description: Use when a brief says the mail/calendar cache is stale or missing.
metadata:
  internal: false
---

# Refreshing the mail and calendar cache

Hosted connectors (Gmail, Calendar) can only be called from an agent turn — there is no CLI, and
importing Hermes's own gateway client would bind briefcrew to one Hermes build. So the data path
is split:

```
agent turn  →  connector tool call  →  bc-connector-cache.py write  →  state/connectors/<src>.jsonl
                                                                          │
brief run   →  bc-connector-cache.py read (zero tokens)  ◀────────────────┘
```

The script validates and normalises; the agent only moves bytes. That is deliberate: the model
must not be the thing deciding what a record says.

## Procedure

1. **Check first, against this job's own limit.** `python3 bin/bc-connector-cache.py status --max-age-hours 6`
   - under 6h → nothing to do, stop (the job runs every 3h, so two ticks of tolerance).
   - `STALE` / `NEVER` → refresh that source only.

   Two thresholds exist on purpose: this job refreshes at **6h**, the brief refuses to read at
   **14h**. A single shared number is how a cache drifts: at 13.9h it looks "fresh" to the job and
   the next run is three hours too late — the brief then reports the source as unavailable. If you
   ever change one number, change the job's rule first.
2. **Mail.**
   ```
   connectors__gmail__FETCH_EMAILS
     query="is:unread newer_than:7d -category:promotions -category:social"
     max_results=50, verbose=false
   ```
   Confirm the account first with `connectors__gmail__GET_PROFILE`: the address must be the one
   the brief belongs to. Writing another person's mailbox into this cache is a privacy incident,
   not a bug to fix later.
3. **Calendar.**
   ```
   connectors__googlecalendar__EVENTS_LIST       # not EVENTS_LIST_ALL_CALENDARS — no such action
     calendarId="primary", timeMin=<now - 1d, RFC3339 with offset>,
     timeMax=<now + 8d, RFC3339 with offset>, singleEvents=true, maxResults=250
   ```
   It returns Google's raw shape: `data.items[]` with `start.dateTime` / `start.date`. The writer
   accepts `items` as well as the older `summary_view`; cancelled events are dropped there.
4. **Write, unmodified.** Save the raw tool result JSON to a file and hand it to the writer:
   ```bash
   python3 bin/bc-connector-cache.py write --source mail --from /tmp/mail.json
   python3 bin/bc-connector-cache.py write --source calendar --from /tmp/cal.json
   ```
   Do not pre-digest, summarise, rename fields or filter anything yourself. The writer drops
   notification senders, noise calendars and records without a usable timestamp, and refuses to
   write an empty cache. If it says `0 usable records`, the payload was mangled — re-read the tool
   result rather than editing the file by hand.
5. **Prove it.** `python3 bin/bc-connector-cache.py status` shows age and record count;
   `bash bin/bc-collect.sh 24 --only mail` shows the block the brief will actually see.

## What this cannot do

- **Coverage is the refresh window, not the brief window.** A 7-day mail refresh cannot answer the
  monthly brief's 30 days. Say so where the section rule lives rather than letting the block look
  complete.
- **Read receipts, sent mail and calendar invites inside a message body** are outside the FETCH
  query above; a section that depends on them needs its own source.
- **Nothing is written outside `state/connectors/`.** If a task seems to need a send, a reply, or
  a calendar edit, that is a separate job with its own permission — never a side effect of a
  refresh.

## Failure modes

| Symptom | Cause | Fix |
|---|---|---|
| `cache missing — the refresh job has never run` | first install, or the job was never created | `bash bin/bc-schedule.sh --apply` |
| `cache is Nh old (limit 14h)` | refresh job paused or failing | `hermes cron list \| grep briefcrew-refresh`, then run it once |
| `0 usable records (N dropped)` | payload is a summary, not the raw result | re-call the tool and pass its JSON verbatim |
| brief shows mail but no calendar | one source refreshed, the other did not | `status` names which |
