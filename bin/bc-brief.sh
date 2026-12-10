#!/usr/bin/env bash
# bc-brief.sh — assemble one brief: identity + standing context + section spec + source blocks.
#
#   bc-brief.sh daily                    # full prompt on stdout (paste into any harness)
#   bc-brief.sh weekly --blocks-only     # just the `## Source` blocks (cron script mode)
#   bc-brief.sh monthly --out /tmp/m.txt # write the prompt to a file
#
# The brief is written by a model, but nothing about *what* it may say is left to the model:
# the sections, their line caps and the word ceiling all come from config/cadence.json.
set -uo pipefail

BRIEF="${1:?usage: bc-brief.sh <daily|weekly|monthly> [--blocks-only] [--out FILE] [--home DIR]}"
shift || true
# CODE_DIR is this checkout; HOME_DIR is the data home. They are the same directory by default,
# but --home may point at a bare data dir, so the engine is always loaded from the code.
CODE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOME_DIR="${BC_HOME:-$CODE_DIR}"
MODE="prompt"; OUT=""; SOURCES=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --blocks-only) MODE="blocks" ;;
    --out) OUT="$2"; shift ;;
    --home) HOME_DIR="$2"; shift ;;
    --sources) SOURCES="--sources $2"; shift ;;
    *) echo "bc-brief: unknown flag $1" >&2; exit 2 ;;
  esac
  shift
done

CADENCE="$(python3 "$CODE_DIR/bin/bc-collect.py" cadence --home "$HOME_DIR" --brief "$BRIEF" 2>&1)" || {
  echo "bc-brief: $CADENCE" >&2; exit 2; }
read -r HOURS CEILING TITLE < <(printf '%s' "$CADENCE" | python3 -c 'import json,sys; b=json.load(sys.stdin); print(b["window_hours"], b["word_ceiling"], b["title"].replace(" ","_"))')

BLOCKS="$(bash "$CODE_DIR/bin/bc-collect.sh" "$HOURS" --home "$HOME_DIR" $SOURCES)"
mkdir -p "$HOME_DIR/state" && : > "$HOME_DIR/state/last-$BRIEF.stamp" 2>/dev/null || true

# A section that names a source with no block is the silent gap this distro exists to prevent:
# the section simply would not render, and the reader would read that as "nothing there".
STUBS="$(BC_CADENCE="$CADENCE" python3 - "$HOME_DIR" "$BRIEF" "$BLOCKS" <<'PY'
import json, os, sys
home, brief, blocks = sys.argv[1], sys.argv[2], sys.argv[3]
cfg = json.loads(os.environ["BC_CADENCE"])
have = {line.split("## ", 1)[1].split(" (window")[0] for line in blocks.splitlines() if line.startswith("## ")}
out = []
for sec in cfg["sections"]:
    src = sec.get("source")
    if not src:
        continue
    label = None
    try:
        sources = json.load(open(os.path.join(home, "config", "sources.json"), encoding="utf-8"))["sources"]
        label = next((s.get("label", s["id"]) for s in sources if s.get("id") == src), None)
    except OSError:
        pass
    if label is None:
        out.append('## %s (missing source)\nunavailable: section "%s" names source "%s", which is not in config/sources.json'
                   % (src, sec["name"], src))
    elif label not in have:
        out.append('## %s (missing source)\nunavailable: source "%s" produced no block this run' % (label, src))
print("\n\n".join(out))
PY
)"
[[ -n "$STUBS" ]] && BLOCKS="$BLOCKS"$'\n\n'"$STUBS"

if [[ "$MODE" == "blocks" ]]; then
  printf '%s\n' "$BLOCKS"
  exit 0
fi

emit() {
BC_CADENCE="$CADENCE" python3 - "$HOME_DIR" "$BRIEF" "$HOURS" <<'PY'
import json, os, sys
home, brief, hours = sys.argv[1], sys.argv[2], sys.argv[3]
b = json.loads(os.environ["BC_CADENCE"])

def note(name, fallback):
    """A note is injected verbatim, minus comment lines: template guidance is for humans."""
    path = os.path.join(home, "notes", name)
    try:
        raw = open(path, encoding="utf-8").read()
    except OSError:
        return None
    lines = [ln.rstrip() for ln in raw.splitlines()
             if ln.strip() and not ln.lstrip().startswith("#")]
    return "\n".join(lines) if lines else None

print("Write the user's %s for the last %s hours." % (b["title"].replace("_", " ").lower(), hours))
print()
print("HARD RULES")
print("- READ-ONLY. Send nothing, post nothing, change no file. You are writing one document.")
print("- Word ceiling: under %d words. Count before you finish; going over is a failed run." % b["word_ceiling"])
print("- Use only the source blocks at the end of this prompt. Never invent a sender, date, number or event.")
print("- A block that says `unavailable:` or `quiet:` is reported as a gap in one short clause, never filled in.")
print("- Markdown, no preamble, no sign-off. English.")
print()
sc = note("standing-context.md", None)
if sc:
    print("STANDING CONTEXT (facts that decide what is even possible — do not contradict them)")
    print(sc)
    print()
dec = note("decisions.md", None)
if dec:
    print("STANDING DECISIONS (settled: an item listed here is not a candidate for a priority action)")
    print(dec)
    print()
pri = note("priorities.md", None)
if pri:
    print("PRIORITIES (rank candidates against these, do not restate them)")
    print(pri)
    print()
print("SECTIONS — exactly these, in this order, nothing else")
for sec in b["sections"]:
    src = "no block; derive from the others" if not sec.get("source") else "from the %s block" % sec["source"]
    print("- **%s** (max %d lines, %s) — %s" % (sec["name"], sec["max_lines"], src, sec["rule"]))
print()
print("**Priority actions** — " + b["priority_rule"])
PY
}

{
  emit
  echo
  echo "SOURCE BLOCKS (window ${HOURS}h)"
  echo
  printf '%s\n' "$BLOCKS"
} > "${OUT:-/dev/stdout}"

[[ -n "$OUT" ]] && echo "wrote $OUT ($(wc -w < "$OUT" | tr -d ' ') words of prompt)"
exit 0
