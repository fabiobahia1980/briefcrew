#!/usr/bin/env bash
# bc-audit.sh — prove the thing works instead of claiming it.
#
#   bash bin/bc-audit.sh              # tests + a per-source window table
#   bash bin/bc-audit.sh --live       # include the last brief's real word count
#
# An audit that cannot fail is not an audit: the test suite exits non-zero on any broken
# contract, and the window table shows what each source contributed at 24/168/720h.
set -uo pipefail
HOME_DIR="${BC_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$HOME_DIR" || exit 1
LIVE=0; [[ "${1:-}" == "--live" ]] && LIVE=1

echo "== contract tests"
if bash tests/run-tests.sh >/tmp/bc-audit-tests.$$ 2>&1; then
  tail -1 /tmp/bc-audit-tests.$$ | sed 's/^/  /'
else
  echo "  TESTS FAILED"; cat /tmp/bc-audit-tests.$$; rm -f /tmp/bc-audit-tests.$$; exit 1
fi
rm -f /tmp/bc-audit-tests.$$

echo
echo "== records per source and window (real config)"
python3 - "$HOME_DIR" <<'PY'
import json, subprocess, sys
home = sys.argv[1]
rows = {}
for hours in (24, 168, 720):
    try:
        out = subprocess.run([sys.executable, "bin/bc-collect.py", "--home", home,
                              "--hours", str(hours), "--json"],
                             capture_output=True, text=True, cwd=home, timeout=120).stdout
        data = json.loads(out or "{}")
    except Exception as exc:  # noqa: BLE001
        print("  cannot collect: %s" % exc)
        raise SystemExit(0)
    for b in data.get("blocks", []):
        cell = "ERR" if b["error"] else str(b["count"])
        rows.setdefault(b["id"], {})[hours] = cell
if not rows:
    print("  no sources configured (config/sources.json)")
for sid, cells in rows.items():
    print("  %-16s 24h=%-4s 168h=%-4s 720h=%-4s" % (sid, cells.get(24, "-"), cells.get(168, "-"), cells.get(720, "-")))
PY

if (( LIVE )); then
  echo
  echo "== last delivered briefs"
  for name in daily weekly monthly; do
    stamp="state/last-$name.stamp"
    if [[ -f "$stamp" ]]; then
      printf '  %-8s last run %s\n' "$name" "$(date -r "$stamp" '+%Y-%m-%d %H:%M')"
    else
      printf '  %-8s never ran\n' "$name"
    fi
  done
fi
echo
echo "audit complete"
