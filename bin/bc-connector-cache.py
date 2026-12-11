#!/usr/bin/env python3
"""bc-connector-cache.py — mail and calendar as briefcrew sources, without a fake API.

Hosted connectors (Gmail, Calendar) are callable only from an agent turn: there is no CLI, and
importing Hermes's gateway client from a distro script would bind this package to one Hermes
build. So the work is split the way the rest of briefcrew is split:

    refresh (agent turn, every few hours)  →  writes raw connector payloads through `write`
    brief   (zero tokens)                  →  `read` prints JSONL, or exits 1 with a reason

`write` is the only place that knows the providers' response shapes, and it validates every
record: no timestamp, no record. `read` refuses to serve a stale cache, because a cache that
silently ages is worse than an empty block — the brief would report yesterday as today.

    bc-connector-cache.py write --source mail < payload.json
    bc-connector-cache.py write --source calendar --from /tmp/events.json
    bc-connector-cache.py read  --source mail --hours 24
    bc-connector-cache.py status
"""
import argparse
import json
import os
import sys
import time
from datetime import datetime, timedelta, timezone

NOISE_SENDERS = (
    "calendar-notification@google.com",
    "no-reply@accounts.google.com",
    "noreply@accounts.google.com",
)
NOISE_CALENDARS = (
    "Day of the Year", "Sunrise and sunset", "Week Numbers", "Phases of the Moon",
    "holidays", "Feriados", "Birthdays", "Aniversários",
)


def home():
    return os.path.abspath(os.path.expanduser(os.environ.get("BC_HOME") or os.getcwd()))


def cache_dir():
    path = os.path.join(home(), "state", "connectors")
    os.makedirs(path, exist_ok=True)
    return path


def paths(source):
    base = os.path.join(cache_dir(), source)
    return base + ".jsonl", base + ".meta.json"


def parse_ts(value):
    if value in (None, ""):
        return None
    if isinstance(value, (int, float)):
        return datetime.fromtimestamp(float(value), timezone.utc)
    text = str(value).strip().replace("Z", "+00:00")
    for fmt in ("%Y-%m-%dT%H:%M:%S%z", "%Y-%m-%dT%H:%M:%S", "%Y-%m-%d %H:%M:%S",
                "%Y-%m-%d", "%a, %d %b %Y %H:%M:%S %z"):
        try:
            dt = datetime.strptime(text, fmt)
        except ValueError:
            continue
        return (dt if dt.tzinfo else dt.astimezone()).astimezone(timezone.utc)
    try:
        dt = datetime.fromisoformat(text)
    except ValueError:
        return None
    return (dt if dt.tzinfo else dt.astimezone()).astimezone(timezone.utc)


# --- normalisers: provider payload -> briefcrew records -------------------------------

def _sender_name(raw):
    """'Alice <a@b.c>' -> 'Alice'; a bare address stays as it is."""
    raw = (raw or "").strip()
    if "<" in raw and raw.endswith(">"):
        name = raw.split("<", 1)[0].strip().strip('"')
        if name:
            return name
        return raw[raw.index("<") + 1:-1]
    return raw


def normalise_mail(payload, drop_notifications=True):
    rows, dropped = [], 0
    messages = payload
    if isinstance(payload, dict):
        data = payload.get("data") if isinstance(payload.get("data"), dict) else payload
        messages = data.get("messages") or data.get("data") or []
        if isinstance(messages, dict):
            messages = messages.get("messages") or []
    for msg in messages or []:
        if not isinstance(msg, dict):
            continue
        sender_raw = msg.get("sender") or msg.get("from") or ""
        if drop_notifications and any(n in sender_raw.lower() for n in NOISE_SENDERS):
            dropped += 1
            continue
        ts = parse_ts(msg.get("messageTimestamp") or msg.get("internalDate") or msg.get("date"))
        subject = (msg.get("subject") or "").strip()
        if not ts or not subject:
            dropped += 1
            continue
        preview = (msg.get("preview") or {}).get("body") if isinstance(msg.get("preview"), dict) else msg.get("snippet")
        rows.append({
            "id": msg.get("messageId") or msg.get("id") or subject,
            "ts": ts.isoformat(),
            "kind": "mail",
            "title": "%s — %s" % (_sender_name(sender_raw), subject),
            "body": " ".join((preview or "").split())[:200],
            "meta": {"unread": "UNREAD" in (msg.get("labelIds") or []), "threadId": msg.get("threadId")},
        })
    return rows, dropped


def normalise_calendar(payload, noise=NOISE_CALENDARS):
    rows, dropped = [], 0
    events = payload
    calendar_default = ""
    if isinstance(payload, dict):
        data = payload.get("data") if isinstance(payload.get("data"), dict) else payload
        events = data.get("events") or data.get("summary_view") or data.get("items") or []
        calendar_default = data.get("summary") or data.get("calendar") or ""
        if isinstance(events, dict):
            events = events.get("items") or events.get("events") or []
    for ev in events or []:
        if not isinstance(ev, dict):
            continue
        if str(ev.get("status") or "").lower() == "cancelled":
            dropped += 1
            continue
        calendar = ev.get("calendar") or ev.get("calendarId") or calendar_default
        if any(n.lower() in str(calendar).lower() for n in noise):
            dropped += 1
            continue
        start = ev.get("start") or (ev.get("start") or {}).get("dateTime")
        if isinstance(start, dict):
            start = start.get("dateTime") or start.get("date")
        ts = parse_ts(start)
        title = (ev.get("title") or ev.get("summary") or "").strip()
        if not ts or not title:
            dropped += 1
            continue
        when = "all-day" if ev.get("is_all_day") or (start and len(str(start)) == 10) else ts.astimezone().strftime("%H:%M")
        where = ev.get("location") or ""
        rows.append({
            "id": ev.get("event_id") or ev.get("id") or title,
            "ts": ts.isoformat(),
            "kind": "event",
            "title": title,
            "body": (when + (" · " + where if where else "")).strip(),
            "meta": {"calendar": calendar, "all_day": bool(ev.get("is_all_day"))},
        })
    return rows, dropped


NORMALISERS = {"mail": normalise_mail, "calendar": normalise_calendar}


# --- commands ------------------------------------------------------------------------

def cmd_write(args):
    source = args.source
    if source not in NORMALISERS:
        sys.stderr.write("unknown source %r (mail, calendar)\n" % source)
        return 2
    raw = open(args.from_file, encoding="utf-8").read() if args.from_file else sys.stdin.read()
    if not raw.strip():
        sys.stderr.write("%s: empty payload on stdin — nothing written\n" % source)
        return 1
    try:
        payload = json.loads(raw)
    except ValueError as exc:
        sys.stderr.write("%s: payload is not JSON (%s). Pass the connector's raw JSON, not a summary.\n"
                         % (source, exc))
        return 1
    rows, dropped = NORMALISERS[source](payload)
    if not rows:
        sys.stderr.write("%s: 0 usable records (%d dropped) — refusing to write an empty cache\n"
                         % (source, dropped))
        return 1
    rows.sort(key=lambda r: r["ts"], reverse=True)
    out, meta_path = paths(source)
    tmp = out + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row) + "\n")
    os.replace(tmp, out)
    meta = {"source": source, "fetched_at": datetime.now(timezone.utc).isoformat(),
            "records": len(rows), "dropped": dropped,
            "oldest": rows[-1]["ts"], "newest": rows[0]["ts"]}
    with open(meta_path, "w", encoding="utf-8") as fh:
        json.dump(meta, fh, indent=2)
    print("%s: wrote %d record(s), dropped %d (oldest %s)" % (source, len(rows), dropped, rows[-1]["ts"]))
    return 0


def cmd_read(args):
    source = args.source
    if source not in NORMALISERS:
        sys.stderr.write("unknown source %r (mail, calendar)\n" % source)
        return 2
    out, meta_path = paths(source)
    if not os.path.exists(meta_path) or not os.path.exists(out):
        sys.stderr.write("%s cache missing — the refresh job has never run (bin/bc-schedule.sh --apply)\n" % source)
        return 1
    with open(meta_path, encoding="utf-8") as fh:
        meta = json.load(fh)
    fetched = parse_ts(meta.get("fetched_at"))
    age_h = (datetime.now(timezone.utc) - fetched).total_seconds() / 3600 if fetched else 10 ** 6
    if age_h > args.max_age_hours:
        sys.stderr.write("%s cache is %.1fh old (limit %dh) — refresh job is not running\n"
                         % (source, age_h, args.max_age_hours))
        return 1
    start = datetime.now(timezone.utc) - timedelta(hours=args.hours)
    end = datetime.now(timezone.utc) + timedelta(hours=args.hours)
    emitted = 0
    with open(out, encoding="utf-8") as fh:
        for raw in fh:
            raw = raw.strip()
            if not raw:
                continue
            rec = json.loads(raw)
            ts = parse_ts(rec.get("ts"))
            if not ts or ts < start or ts > end:
                continue
            rec["meta"] = {**(rec.get("meta") or {}), "cache_hours_old": round(age_h, 1)}
            print(json.dumps(rec))
            emitted += 1
    # No records is a legitimate `quiet:` block — exit 0, print nothing.
    if emitted == 0:
        return 0
    return 0


def cmd_status(args):
    rc = 0
    for source in sorted(NORMALISERS):
        out, meta_path = paths(source)
        if not os.path.exists(meta_path):
            print("%-9s NEVER  no cache — refresh job has not run" % source)
            rc = 1
            continue
        meta = json.load(open(meta_path, encoding="utf-8"))
        fetched = parse_ts(meta.get("fetched_at"))
        age = (datetime.now(timezone.utc) - fetched).total_seconds() / 3600 if fetched else 10 ** 6
        state = "ok   " if age <= args.max_age_hours else "STALE"
        if age > args.max_age_hours:
            rc = 1
        print("%-9s %s %5.1fh old  %3d records  dropped %d  newest %s"
              % (source, state, age, meta.get("records", 0), meta.get("dropped", 0), meta.get("newest", "?")))
    return rc


def main(argv=None):
    ap = argparse.ArgumentParser(description="mail/calendar cache for briefcrew")
    sub = ap.add_subparsers(dest="cmd", required=True)

    w = sub.add_parser("write", help="validate a connector payload and write the cache")
    w.add_argument("--source", required=True, choices=sorted(NORMALISERS))
    w.add_argument("--from", dest="from_file", default=None, help="read the payload from a file instead of stdin")
    w.set_defaults(func=cmd_write)

    r = sub.add_parser("read", help="print cached records inside the window as JSONL")
    r.add_argument("--source", required=True, choices=sorted(NORMALISERS))
    r.add_argument("--hours", type=int, default=24)
    r.add_argument("--max-age-hours", type=float, default=14.0)
    r.set_defaults(func=cmd_read)

    s = sub.add_parser("status", help="freshness and record count per source")
    s.add_argument("--max-age-hours", type=float, default=14.0)
    s.set_defaults(func=cmd_status)

    args = ap.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
