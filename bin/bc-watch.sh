#!/usr/bin/env bash
# bc-watch.sh — zero-token supervision. Prints one line per problem, nothing when healthy.
#
#   bash bin/bc-watch.sh                 # what cron runs with --no-agent
#   bash bin/bc-watch.sh --verbose       # always say what it checked
#
# This is the whole "event-driven, zero-token" idea in twenty lines: a script decides whether
# anything is wrong, so the model is only ever woken by a real gap. Empty stdout = silence,
# which is what a healthy fleet looks like.
set -uo pipefail
HOME_DIR="${BC_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
VERBOSE=0; [[ "${1:-}" == "--verbose" ]] && VERBOSE=1
ALERTS=0
say() { ALERTS=$((ALERTS+1)); printf '%s\n' "$1"; }

# 1. config must parse, or nothing downstream is meaningful
for f in config/cadence.json config/sources.json; do
  if [[ ! -f "$HOME_DIR/$f" ]]; then
    [[ "$f" == config/cadence.json ]] && say "briefcrew: $f missing — the distro is not configured"
    continue
  fi
  python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$HOME_DIR/$f" 2>/dev/null \
    || say "briefcrew: $f is not valid JSON"
done

# 2. every source that failed, by id, with its one reason
PROBE="$(python3 "$HOME_DIR/bin/bc-collect.py" --home "$HOME_DIR" --hours 1 --json 2>/dev/null)"
if [[ -z "$PROBE" ]]; then
  say "briefcrew: collector produced nothing (bug, not a feed problem)"
else
  printf '%s' "$PROBE" | python3 -c '
import json, sys
data = json.load(sys.stdin)
for b in data.get("blocks", []):
    if b.get("error"):
        print("briefcrew: source %s is down — %s" % (b["id"], b["error"]))
'
fi

# 3. a brief that stopped landing is a silent failure of the whole point —
#    but a brief with no scheduled job is not "stopped", it is "not installed yet".
#    Alerting on it turns the watchdog into the noise it exists to prevent.
INSTALLED="$(hermes cron list 2>/dev/null | grep -oE 'briefcrew-(daily|weekly|monthly)' | sort -u || true)"
python3 - "$HOME_DIR" "$INSTALLED" <<'PY' || true
import json, os, sys, time
home = sys.argv[1]
installed = {line.strip() for line in (sys.argv[2] if len(sys.argv) > 2 else "").splitlines() if line.strip()}
cadence_path = os.path.join(home, "config", "cadence.json")
try:
    briefs = json.load(open(cadence_path, encoding="utf-8"))["briefs"]
except Exception:
    sys.exit(0)
budget = {"daily": 26, "weekly": 192, "monthly": 800}  # hours before a missing brief is an alert
for name in briefs:
    if installed and ("briefcrew-%s" % name) not in installed:
        continue                      # not part of this cutover (yet)
    stamp = os.path.join(home, "state", "last-%s.stamp" % name)
    limit = budget.get(name, 48)
    if not os.path.exists(stamp):
        print("briefcrew: %s is scheduled but has never run — no state/last-%s.stamp" % (name, name))
        continue
    age = (time.time() - os.path.getmtime(stamp)) / 3600
    if age > limit:
        print("briefcrew: %s last ran %.0fh ago (limit %dh)" % (name, age, limit))
PY

if (( VERBOSE )); then
  printf 'briefcrew: checked config, %s sources, 3 brief stamps — %d alert(s)\n' \
    "$(printf '%s' "$PROBE" | python3 -c 'import json,sys; print(len(json.load(sys.stdin).get("blocks",[])))' 2>/dev/null || echo '?')" "$ALERTS"
fi
exit 0
