#!/usr/bin/env bash
# bc-doctor.sh — preflight in one pass. Silent output would be a lie: it prints OK/FAIL per check.
#
#   bash bin/bc-doctor.sh
#
# Exit 0 when the distro can run at all, 1 when a hard dependency is missing. A missing
# optional piece (hermes CLI) is reported but does not fail the run: the engine works in any
# harness, the scheduler is Hermes-specific.
set -uo pipefail
HOME_DIR="${BC_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
FAIL=0
ok()   { printf '  ok    %s\n' "$1"; }
warn() { printf '  warn  %s — %s\n' "$1" "$2"; }
bad()  { FAIL=$((FAIL+1)); printf '  FAIL  %s — %s\n' "$1" "$2"; }

echo "briefcrew doctor — $HOME_DIR"

if command -v python3 >/dev/null; then
  ver="$(python3 -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
  if python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3,8) else 1)'; then
    ok "python3 $ver"
  else
    bad "python3" "$ver < 3.8"
  fi
else
  bad "python3" "not found (the engine is Python, stdlib only)"
fi

for tool in bash git; do
  command -v "$tool" >/dev/null && ok "$tool" || bad "$tool" "not found"
done
command -v hermes >/dev/null && ok "hermes (scheduler available)" \
  || warn "hermes" "not found — bin/bc-schedule.sh cannot install jobs; briefs still render"

for f in config/cadence.json; do
  [[ -f "$HOME_DIR/$f" ]] || bad "$f" "missing"
done
if [[ -f "$HOME_DIR/config/sources.json" ]]; then
  python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$HOME_DIR/config/sources.json" 2>/dev/null \
    && ok "config/sources.json parses" || bad "config/sources.json" "invalid JSON"
else
  warn "config/sources.json" "missing — copy config/sources.example.json and edit it"
fi

mkdir -p "$HOME_DIR/state" "$HOME_DIR/state/tasks" 2>/dev/null
if [[ -w "$HOME_DIR/state" ]]; then ok "state/ is writable"; else bad "state/" "not writable"; fi

if [[ -f "$HOME_DIR/config/sources.json" ]]; then
  echo "  ---  sources"
  python3 "$HOME_DIR/bin/bc-collect.py" --home "$HOME_DIR" --hours 1 --json 2>/dev/null \
    | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except ValueError:
    print("  FAIL  collector — printed no JSON")
    raise SystemExit(0)
if not data["blocks"]:
    print("  warn  no sources configured")
for b in data["blocks"]:
    if b["error"]:
        print("  warn  %-14s %s" % (b["id"], b["error"]))
    else:
        print("  ok    %-14s %d record(s) in the last hour" % (b["id"], b["count"]))
'
fi

echo
if (( FAIL )); then echo "doctor: $FAIL hard failure(s)"; exit 1; fi
echo "doctor: ready (warnings are the parts you have not pointed at real data yet)"
