#!/usr/bin/env python3
"""make-fixtures.py — regenerate dated fixture records so window tests never rot.

    python3 tests/make-fixtures.py

Ages are relative to now: 2h, 20h, 40h, 200h, 800h. Every window test names the ages it
expects, so a fixture that drifts is a failing test rather than a confusing pass.
"""
import json
import os
from datetime import datetime, timedelta, timezone

HERE = os.path.dirname(os.path.abspath(__file__))
FIX = os.path.join(HERE, "fixtures")
AGES = [2, 20, 40, 200, 800]
now = datetime.now(timezone.utc)
os.makedirs(FIX, exist_ok=True)


def rec(i, age, kind, title, body=""):
    return {"id": "fix-%s-%d" % (kind, age), "ts": (now - timedelta(hours=age)).isoformat(),
            "kind": kind, "title": title, "body": body}


def write(name, rows):
    path = os.path.join(FIX, name)
    with open(path, "w", encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row) + "\n")
    return path


write("mail.jsonl", [rec(i, a, "mail", "Sender %d — subject %d" % (i, i), "one line of body")
                     for i, a in enumerate(AGES)])
write("messages.jsonl", [rec(i, a, "dm", "Person %d waiting" % i, "gist of the thread")
                         for i, a in enumerate(AGES)])
write("cases.jsonl", [rec(i, a, "case", "0000000-00.2026.4.03.0000 movement %d" % i)
                      for i, a in enumerate(AGES)])

# a calendar event a few hours AHEAD: a window is a horizon, not a lookback
write("events.jsonl", [{"id": "ev-ahead", "ts": (now + timedelta(hours=2)).isoformat(),
                        "kind": "event", "title": "Appointment ahead"}])

# a source that is syntactically fine and produces nothing: must render `quiet:`
write("quiet.jsonl", [])

# one deliberately malformed line, to prove a corrupt file is a gap and not a crash
with open(os.path.join(FIX, "broken.jsonl"), "w", encoding="utf-8") as fh:
    fh.write('{"id":"x","ts":"%s","kind":"mail","title":"survivor"}\n' % now.isoformat())
    fh.write("{not json at all\n")

sources = {
    "sources": [
        {"id": "mail", "label": "Mail", "type": "jsonl", "path": "tests/fixtures/mail.jsonl", "cap": 12},
        {"id": "messages", "label": "Messages", "type": "jsonl", "path": "tests/fixtures/messages.jsonl"},
        {"id": "cases", "label": "Cases", "type": "jsonl", "path": "tests/fixtures/cases.jsonl"},
        {"id": "raw_ok", "label": "Raw ok", "type": "raw", "cmd": "printf 'VOLUME: 12 messages\\nUNANSWERED: 2\\n'"},
        {"id": "slow", "label": "Slow", "type": "raw", "cmd": "sleep 5", "timeout": 1},
        {"id": "raw_empty", "label": "Raw empty", "type": "raw", "cmd": "true"},
        {"id": "raw_fail", "label": "Raw fail", "type": "raw", "cmd": "echo 'chrome gone' >&2; exit 4"},
        {"id": "events", "label": "Events", "type": "jsonl", "path": "tests/fixtures/events.jsonl"},
        {"id": "quiet", "label": "Quiet", "type": "jsonl", "path": "tests/fixtures/quiet.jsonl"},
        {"id": "broken", "label": "Broken", "type": "jsonl", "path": "tests/fixtures/broken.jsonl"},
        {"id": "gone", "label": "Gone", "type": "jsonl", "path": "tests/fixtures/does-not-exist.jsonl"},
        {"id": "cmd_fail", "label": "Cmd fail", "type": "cmd", "cmd": "exit 3"},
        {"id": "cmd_junk", "label": "Cmd junk", "type": "cmd", "cmd": "echo 'not json'"},
        {"id": "capped", "label": "Capped", "type": "jsonl", "path": "tests/fixtures/mail.jsonl", "cap": 1}
    ]
}
with open(os.path.join(HERE, "sources.fixture.json"), "w", encoding="utf-8") as fh:
    json.dump(sources, fh, indent=2)
print("fixtures written to", FIX)
