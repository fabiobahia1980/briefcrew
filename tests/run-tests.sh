#!/usr/bin/env bash
# run-tests.sh — the only proof this distro behaves. No network, no personal data, no model.
#
#   bash tests/run-tests.sh
#
# Every test names the ages it depends on (2h/20h/40h/200h/800h) so a rotted fixture fails
# loudly instead of quietly passing.
set -uo pipefail
# The suite must not inherit a caller's home: a stale BC_HOME silently points every
# collector at a directory that no longer exists.
unset BC_HOME BC_HOURS
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1
PASS=0; FAIL=0; FAILED=()

ok()   { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); FAILED+=("$1"); printf '  FAIL %s\n       %s\n' "$1" "${2:-}"; }
check(){ if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1" "${3:-condition: $2}"; fi; }

python3 tests/make-fixtures.py >/dev/null || { echo "cannot write fixtures"; exit 1; }
SRC="tests/sources.fixture.json"

collect() { python3 bin/bc-collect.py --home "$ROOT" --sources "$SRC" --hours "$1"; }
collect_json() { python3 bin/bc-collect.py --home "$ROOT" --sources "$SRC" --hours "$1" --json; }
block() { collect "$1" | awk -v id="$2" 'BEGIN{RS=""} $0 ~ "## "id" " {print}' ; }

echo "== window filtering"
W24="$(collect 24)"; W168="$(collect 168)"; W720="$(collect 720)"; W1="$(collect 1)"
check "24h window keeps the 2h and 20h records"   'grep -q "Sender 0" <<<"$W24" && grep -q "Sender 1" <<<"$W24"'
check "24h window drops the 40h record"           '! grep -q "Sender 2" <<<"$W24"'
check "168h window includes the 40h record"       'grep -q "Sender 2" <<<"$W168"'
check "168h window drops the 200h record"         '! grep -q "Sender 3" <<<"$W168"'
check "720h window includes the 200h record"      'grep -q "Sender 3" <<<"$W720"'
check "an event hours ahead is inside the window" 'grep -q "Appointment ahead" <<<"$W24"'
check "an event beyond the window is dropped"     '! grep -q "Appointment ahead" <<<"$W1"'
check "720h window drops the 800h record"         '! grep -q "Sender 4" <<<"$W720"'

echo "== the contract: gaps are stated, never filled"
check "missing file prints unavailable:"          'grep -A1 "## Gone" <<<"$W24" | grep -q "unavailable:"'
check "missing file names the path"               'grep -A1 "## Gone" <<<"$W24" | grep -q "does-not-exist"'
check "failing command prints unavailable:"       'grep -A1 "## Cmd fail" <<<"$W24" | grep -q "unavailable:"'
check "failing command quotes the exit code"      'grep -A1 "## Cmd fail" <<<"$W24" | grep -q "exited 3"'
check "non-JSON command output is a gap"          'grep -A1 "## Cmd junk" <<<"$W24" | grep -q "unavailable:"'
check "empty source prints quiet:"                'grep -A1 "## Quiet" <<<"$W24" | grep -q "quiet:"'
check "a corrupt line does not kill the source"   'grep -A3 "## Broken" <<<"$W24" | grep -q "survivor"'
check "collector exits 0 despite dead sources"    'collect 24 >/dev/null'

echo "== adopting an existing collector (raw)"
check "raw source passes output through"          'grep -A3 "## Raw ok" <<<"$W24" | grep -q "VOLUME: 12 messages"'
check "raw source with no output is a gap"        'grep -A1 "## Raw empty" <<<"$W24" | grep -q "unavailable:"'
check "raw source failure quotes the exit code"   'grep -A1 "## Raw fail" <<<"$W24" | grep -q "exited 4"'
check "per-source timeout is honoured"           'grep -A1 "## Slow" <<<"$W24" | grep -q "timed out after 1s"'
check "raw failure surfaces stderr"               'grep -A1 "## Raw fail" <<<"$W24" | grep -q "chrome gone"'

echo "== caps and dedupe"
check "cap=1 prints one record"                   '[[ $(grep -A9 "## Capped" <<<"$W24" | grep -c "^- ") -eq 1 ]]'
check "cap overflow is disclosed"                 'grep -A3 "## Capped" <<<"$W24" | grep -q "(+1 more in window, capped)"'
DUP=$(printf '{"id":"a","ts":"%s","kind":"mail","title":"same title"}\n{"id":"b","ts":"%s","kind":"mail","title":"same title"}\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)")
TMP="$(mktemp -d)"; printf '%s' "$DUP" > "$TMP/d.jsonl"
printf '{"sources":[{"id":"d","label":"D","type":"jsonl","path":"%s/d.jsonl"}]}' "$TMP" > "$TMP/s.json"
check "identical titles collapse to one line"     '[[ $(python3 bin/bc-collect.py --home "$ROOT" --sources "$TMP/s.json" --hours 24 | grep -c "same title") -eq 1 ]]'
rm -rf "$TMP"

echo "== brief assembly"
B24="$(bash bin/bc-brief.sh daily --home "$ROOT" --sources "$SRC" 2>/dev/null || true)"
check "daily names its word ceiling"              'grep -q "under 265 words" <<<"$B24"'
check "daily lists the Today section"             'grep -q "\*\*Today\*\*" <<<"$B24"'
check "daily lists Priority actions"              'grep -q "\*\*Priority actions\*\*" <<<"$B24"'
check "daily carries the read-only rule"          'grep -q "READ-ONLY" <<<"$B24"'
check "daily carries a block header"              'grep -q "^## Mail (window 24h)" <<<"$B24"'
B7="$(bash bin/bc-brief.sh weekly --home "$ROOT" --sources "$SRC" 2>/dev/null || true)"
BM="$(bash bin/bc-brief.sh monthly --home "$ROOT" --sources "$SRC" 2>/dev/null || true)"
check "weekly uses the 168h window"               'grep -q "under 470 words" <<<"$B7" && grep -q "last 168 hours" <<<"$B7"'
check "monthly uses the 720h window"              'grep -q "under 440 words" <<<"$BM" && grep -q "last 720 hours" <<<"$BM"'
check "unknown brief is refused"                  '! bash bin/bc-brief.sh hourly --home "$ROOT" >/dev/null 2>&1'

echo "== a section whose source is missing says so"
TMPH="$(mktemp -d)"
mkdir -p "$TMPH/config" "$TMPH/notes" "$TMPH/state"
cp config/cadence.json "$TMPH/config/cadence.json"
ln -s "$ROOT/bin" "$TMPH/bin"
printf '{"sources":[{"id":"mail","label":"Mail","type":"jsonl","path":"%s/dummy.jsonl"}]}' "$TMPH" > "$TMPH/sources.json"
: > "$TMPH/dummy.jsonl"
STUB="$(bash bin/bc-brief.sh daily --home "$TMPH" --sources "$TMPH/sources.json" 2>/dev/null || true)"
check "missing source id gets a stub block"      'grep -q "missing source" <<<"$STUB"'
check "the stub names the section and the id"     'grep -q "names source \"calendar\"" <<<"$STUB"'
rm -rf "$TMPH"

echo "== mail/calendar cache (hosted connectors are agent-only)"
CACHE_HOME="$(mktemp -d)"
mkdir -p "$CACHE_HOME/state"
CC="python3 bin/bc-connector-cache.py"
# The committed fixtures carry fixed dates; shift them to "recently" so the window checks do not
# rot as the calendar moves on (the day the suite turns a month old, every window test would fail).
python3 - "$CACHE_HOME" <<'PY'
import json, os, sys
from datetime import datetime, timedelta, timezone
home = sys.argv[1]
now = datetime.now(timezone.utc)
mail = json.load(open("tests/fixtures/connectors/mail-payload.json"))
for i, msg in enumerate(mail["data"]["messages"]):
    if msg.get("messageTimestamp"):
        msg["messageTimestamp"] = (now - timedelta(hours=2 + i)).isoformat().replace("+00:00", "Z")
json.dump(mail, open(os.path.join(home, "mail.json"), "w"))
cal = json.load(open("tests/fixtures/connectors/calendar-payload.json"))
for i, ev in enumerate(cal["data"]["summary_view"]):
    if ev.get("start") and len(str(ev["start"])) > 10:
        ev["start"] = (now + timedelta(hours=6 + i)).astimezone().isoformat()
json.dump(cal, open(os.path.join(home, "cal.json"), "w"))
PY
MAIL_FIX="$CACHE_HOME/mail.json"; CAL_FIX="$CACHE_HOME/cal.json"
export BC_HOME="$CACHE_HOME"
check "write normalises a gmail payload"          '$CC write --source mail --from "$MAIL_FIX" | grep -q "wrote 2 record"'
check "a notification sender is dropped"          '$CC write --source mail --from "$MAIL_FIX" | grep -q "dropped 3"'
check "read returns JSONL inside the window"      '$CC read --source mail --hours 24 | head -1 | python3 -c "import json,sys; r=json.load(sys.stdin); assert r[\"kind\"]==\"mail\" and \"Agensi\" in r[\"title\"]"'
check "write normalises a calendar payload"       '$CC write --source calendar --from "$CAL_FIX" | grep -q "wrote 2 record"'
check "a noise calendar is dropped"               '$CC write --source calendar --from "$CAL_FIX" | grep -q "dropped 2"'
check "write normalises a google items payload"   'CAL="$CACHE_HOME/state/connectors/calendar.jsonl"; out=$($CC write --source calendar --from tests/fixtures/connectors/calendar-items-payload.json); grep -q "wrote 2 record" <<<"$out" && grep -q "\"body\": \"all-day\"" "$CAL"'
check "a cancelled event is dropped"              'CAL="$CACHE_HOME/state/connectors/calendar.jsonl"; out=$($CC write --source calendar --from tests/fixtures/connectors/calendar-items-payload.json); grep -q "dropped 1" <<<"$out" && ! grep -q "cancelada" "$CAL"'
check "the calendar name comes from the payload"  'CAL="$CACHE_HOME/state/connectors/calendar.jsonl"; $CC write --source calendar --from tests/fixtures/connectors/calendar-items-payload.json >/dev/null && grep -q "\"calendar\": \"fabiobahia1980@gmail.com\"" "$CAL"'
check "status reports both sources fresh"         '$CC status | grep -q "mail      ok"'
check "an empty payload is refused"               '! echo "{}" | $CC write --source mail 2>/dev/null'
check "a non-JSON payload is refused"             '! echo "not json" | $CC write --source mail 2>/dev/null'
# age the cache past the limit: the reader must refuse instead of serving yesterday
python3 - "$CACHE_HOME" <<'PY'
import json, os, sys
p = os.path.join(sys.argv[1], "state", "connectors", "mail.meta.json")
m = json.load(open(p)); m["fetched_at"] = "2026-01-01T00:00:00+00:00"; json.dump(m, open(p, "w"))
PY
check "a stale cache is refused, not served"      '! $CC read --source mail --hours 24 --max-age-hours 14 2>/dev/null'
check "the refusal names the age limit"           'out=$($CC read --source mail --hours 24 --max-age-hours 14 2>&1); grep -q "old (limit" <<<"$out"'
check "status flags the stale source"             '! $CC status --max-age-hours 14 >/dev/null'
check "a missing cache never reads as empty"      '! BC_HOME="$(mktemp -d)" $CC read --source calendar --hours 24 2>/dev/null'
unset BC_HOME
rm -rf "$CACHE_HOME"

echo "== local cadence overlay (the home is also the checkout)"
TMPH="$(mktemp -d)"
mkdir -p "$TMPH/config" "$TMPH/notes" "$TMPH/state"
cp config/cadence.json "$TMPH/config/cadence.json"
printf '%s' '{"briefs":{"daily":{"word_ceiling":111,"sections":[{"name":"Today","source":"calendar","max_lines":2,"rule":"time + title"}]}}}' > "$TMPH/config/cadence.local.json"
printf '{"sources":[{"id":"calendar","label":"Calendar","type":"jsonl","path":"%s/c.jsonl"}]}' "$TMPH" > "$TMPH/sources.json"
: > "$TMPH/c.jsonl"
OVER="$(bash bin/bc-brief.sh daily --home "$TMPH" --sources "$TMPH/sources.json" 2>&1 || true)"
check "the overlay overrides a ceiling"           'grep -q "under 111 words" <<<"$OVER"'
check "an overlaid sections list replaces the default" 'grep -q "\*\*Today\*\*" <<<"$OVER" && ! grep -q "Needs a reply" <<<"$OVER"'
check "the merged view is served to callers"      'python3 bin/bc-collect.py cadence --home "$TMPH" --brief daily | grep -q "\"word_ceiling\": 111"'
check "a broken overlay does not break the brief" 'printf "{bad" > "$TMPH/config/cadence.local.json"; bash bin/bc-brief.sh daily --home "$TMPH" --sources "$TMPH/sources.json" >/dev/null 2>&1'
rm -rf "$TMPH"

echo "== watch alerts only on briefs that are actually scheduled"
WHOME="$(mktemp -d)"
mkdir -p "$WHOME/config" "$WHOME/state" "$WHOME/fakebin"
cp config/cadence.json "$WHOME/config/cadence.json"
printf '{"sources":[{"id":"tasks","label":"Tasks","type":"files","path":"%s/state/tasks","glob":"*.md"}]}' "$WHOME" > "$WHOME/config/sources.json"
mkdir -p "$WHOME/state/tasks"
python3 - "$WHOME" <<'PY'
import os, sys, time
stamp = os.path.join(sys.argv[1], "state", "last-daily.stamp")
open(stamp, "w").close()
old = time.time() - 149 * 3600          # the state that spammed 19 alerts
os.utime(stamp, (old, old))
PY
printf '#!/bin/sh\nprintf "Name:      briefcrew-weekly\\n"\n' > "$WHOME/fakebin/hermes"
chmod +x "$WHOME/fakebin/hermes"
check "a stale stamp for an uninstalled brief stays quiet" \
  'out=$(BC_HOME="$WHOME" PATH="$WHOME/fakebin:$PATH" bash bin/bc-watch.sh 2>&1); ! grep -q "daily last ran" <<<"$out"'
printf '#!/bin/sh\nprintf "Name:      briefcrew-weekly\\nName:      briefcrew-daily\\n"\n' > "$WHOME/fakebin/hermes"
check "the same stale stamp alerts once the brief is scheduled" \
  'out=$(BC_HOME="$WHOME" PATH="$WHOME/fakebin:$PATH" bash bin/bc-watch.sh 2>&1); grep -q "daily last ran" <<<"$out"'
rm -rf "$WHOME"

echo "== cadence sanity"
python3 - <<'PY' && ok "cadence windows/ceilings are ordered daily<weekly<monthly" || bad "cadence ordering"
import json
b = json.load(open("config/cadence.json"))["briefs"]
assert b["daily"]["window_hours"] < b["weekly"]["window_hours"] < b["monthly"]["window_hours"]
assert b["daily"]["word_ceiling"] < b["weekly"]["word_ceiling"]
assert all(s.get("source") for s in b["daily"]["sections"])
PY

echo
printf '%d passed, %d failed\n' "$PASS" "$FAIL"
if (( FAIL )); then printf 'failed: %s\n' "${FAILED[*]}"; exit 1; fi
