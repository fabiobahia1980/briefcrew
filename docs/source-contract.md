# Source contract

Everything a brief knows enters through this contract. If a record does not satisfy it, the
collector drops it — silently is not allowed, so the drop is why `ts` matters more than any
other field.

## A record

```json
{
  "id": "msg-881",
  "ts": "2026-12-10T07:41:00-03:00",
  "kind": "dm",
  "title": "Alice asked about the vendor renewal",
  "body": "waiting since yesterday",
  "meta": {"who": "Alice", "waiting_hours": 19}
}
```

| Field | Required | Notes |
|---|---|---|
| `ts` | yes | ISO-8601 (offset preferred), epoch seconds, or `YYYY-MM-DD HH:MM:SS`. A naive time is read as local. No `ts` → the record is dropped. |
| `title` | yes | the one line the brief may print. `subject`/`summary` are accepted aliases. |
| `id` | recommended | dedupe key. `title` is the fallback, which collapses genuinely distinct items with identical titles. |
| `kind` | recommended | one of `deadline`, `dm`, `mail`, `event`, `case`, `commit`, `task`, `note`, `metric`. Drives intra-window ordering. |
| `body` | optional | truncated at `defaults.body_chars` (160). Never the whole thread. |
| `meta` | optional | free-form: `who`, `waiting_hours`, `url`, `amount`. Available to the writer, never printed automatically. |

## Source types

### `jsonl`

```json
{"id": "mail", "label": "Mail", "type": "jsonl", "path": "state/mail.jsonl", "cap": 12}
```

One JSON object per line. Relative paths resolve against `$BC_HOME`. A malformed line is
skipped; if *every* line is malformed the block reports `unavailable`. A missing file is
`unavailable: <path> does not exist` — never an empty block.

### `cmd`

```json
{"id": "calendar", "label": "Calendar", "type": "cmd", "cmd": "python3 bin/bc-calendar.py", "cap": 12}
```

The universal escape hatch. Runs with `cwd=$BC_HOME`, `BC_HOME` and the usual environment set,
under `timeout_seconds` (30). Stdout must be JSON lines; stderr is for logs.

- Non-zero exit → `unavailable: command exited N: <first stderr line>`
- Timeout → `unavailable: command timed out after 30s`
- Non-zero exit but valid records → still unavailable: a command that half-failed is not trusted.
- Zero records and empty stdout → `quiet:` (a legitimate empty result)

Example — a database as a source, no parser to write:

```bash
sqlite3 -json "$HOME/data/app.db" \
  "select id, created_at as ts, 'dm' as kind, subject as title from threads where unread=1"
```

`sqlite3 -json` emits one JSON array, not JSON lines; pipe it through `jq -c '.[]'`:

```json
{"id": "db", "label": "Threads", "type": "cmd",
 "cmd": "sqlite3 -json \"$HOME/data/app.db\" 'select id, created_at as ts, subject as title from threads where unread=1' | jq -c '.[]'"}
```

### `files`

```json
{"id": "tasks", "label": "Tasks", "type": "files", "path": "state/tasks", "glob": "*.md", "cap": 8}
```

One record per file: `ts` is the mtime, `title` is the filename stem, `body` is the first
non-empty line. The cheapest source there is, and the only one where the filesystem is the
database.

### `rss`

```json
{"id": "blog", "label": "Blog", "type": "rss", "url": "https://example.com/feed.xml"}
```

RSS 2.0 and Atom. `pubDate`/`published`/`updated` becomes `ts`; entries without a date are
dropped, because a feed that lies about time would otherwise poison every window.

## The window

A window is a horizon in both directions, not a lookback:

```
window_start = now - hours        # a message from four hours ago
window_end   = now + hours        # an appointment four hours ahead
```

Both belong to today's brief, and a calendar source that only looked backwards would silently
drop every appointment. Records outside `[start, end]` are dropped at collection time, so a 720h
brief cannot see 30 days of a collector configured for 24h.

## Window-aware sources

Every `cmd` and `raw` source is run with the brief's window in `BC_HOURS`:

```bash
BC_HOURS=168 python3 bin/my-source.py --hours "$BC_HOURS"
```

Use it whenever the source can narrow its own query (an API with a since-date, a cache reader).
A source that ignores it still works: the window is applied again at collection time.

## Sources that need an agent turn

Some providers are reachable only through Hermes's hosted connectors, which have no CLI. Those
are not `cmd` sources at all — they are a two-part pair:

| Part | Who runs | What it does |
|---|---|---|
| `bc-connector-cache.py write` | `briefcrew-refresh` cron (an agent turn) | validates a raw connector payload and writes `state/connectors/<source>.jsonl` |
| `bc-connector-cache.py read` | the brief (zero tokens) | prints records in the window, or exits 1 with the reason |

That split is the point: the model moves bytes, the script decides what a record says. A stale
cache is a hard failure (`cache is 9.4h old (limit 14h)`), never a quiet block — otherwise the
brief would report yesterday as today. Procedure: `skills/refresh-connectors/SKILL.md`.

## Rendering

```
## Mail (window 24h)
- 12-10 07:41 dm Alice asked about the vendor renewal — waiting since yesterday
- 12-09 22:19 mail Sender — subject
(+3 more in window, capped)
```

- Newest first, then by `kind` priority (`deadline` before `dm` before `mail` …).
- Identical `(kind, title)` pairs collapse to one line.
- `cap` truncates and the overflow is disclosed as `(+N more in window, capped)`.
- Nothing else is printed: no counts, no summaries, no ranking. That is the writer's job.

## Failure vocabulary

| Block says | Means | The brief must |
|---|---|---|
| `unavailable: <reason>` | the source could not be read | say so in one clause, where the section would be |
| `quiet: no records in window` | the source was read and had nothing | say "nothing" or omit, per the section rule |
| `(+N more in window, capped)` | truncation, records exist unread | not imply the missing ones were unimportant |

There is no fourth state. A source that cannot reach any of these is broken code, and the test
suite is what catches it.
