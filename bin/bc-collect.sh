#!/usr/bin/env bash
# bc-collect.sh — window wrapper. Cron passes no arguments, so the window lives here.
#   bc-collect.sh 24            → blocks for the daily brief
#   bc-collect.sh 168           → weekly
#   bc-collect.sh 720           → monthly
#   bc-collect.sh 24 --json     → machine-readable, for tests and audit
set -uo pipefail
HOURS="${1:?usage: bc-collect.sh <hours> [--json] [--only id,id]}"
shift || true
HOME_DIR="${BC_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
exec python3 "$HOME_DIR/bin/bc-collect.py" --hours "$HOURS" --home "$HOME_DIR" "$@"
