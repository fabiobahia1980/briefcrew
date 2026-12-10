#!/usr/bin/env python3
"""bc-example-source.py — demo source so a fresh clone renders a non-empty block.

    python3 bin/bc-example-source.py calendar

This is the shape every `cmd` source must print: one JSON object per line. Replace it with a
real command (a connector CLI, `sqlite3 -json`, a curl + jq pipeline). Delete it when the real
one lands — a demo source that survives into production is a source that invents your morning.
"""
import json
import sys
from datetime import datetime, timedelta, timezone

now = datetime.now(timezone.utc)
kind = sys.argv[1] if len(sys.argv) > 1 else "calendar"

which = sys.argv[1] if len(sys.argv) > 1 else "calendar"
DEMO = {
    "calendar": [
        {"id": "demo-event-1", "ts": (now + timedelta(hours=2)).isoformat(), "kind": "event",
         "title": "Standup (demo record)", "body": "09:30, recurring — replace this source"},
    ],
    "messages": [
        {"id": "demo-dm-1", "ts": (now - timedelta(hours=3)).isoformat(), "kind": "dm",
         "title": "Alice asked about the vendor renewal (demo)", "body": "waiting 3h",
         "meta": {"who": "Alice", "waiting_hours": 3}},
    ],
}
for rec in DEMO.get(which, []):
    print(json.dumps(rec))
if which not in DEMO:
    sys.stderr.write("bc-example-source: unknown demo %r (calendar, messages)\n" % which)
    sys.exit(2)
