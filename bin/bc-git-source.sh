#!/usr/bin/env bash
# bc-git-source.sh — commits per project inside the window.
#   BC_HOURS=168 bc-git-source.sh ~/Projects
# Prints one JSON record per commit; a directory that is not a repo is skipped silently,
# and a repo that cannot be read prints nothing rather than a fake commit.
set -uo pipefail
HOURS="${BC_HOURS:-24}"
ROOTS=("$@")
[[ ${#ROOTS[@]} -eq 0 ]] && ROOTS=("$HOME/Projects")

for root in "${ROOTS[@]}"; do
  [[ -d "$root" ]] || continue
  while IFS= read -r repo; do
    name="$(basename "$repo")"
    while IFS='|' read -r sha when subject author; do
      [[ -z "$sha" ]] && continue
      python3 - "$sha" "$when" "$subject" "$author" <<'PY'
import json, sys
sha, when, subject, author = sys.argv[1:5]
print(json.dumps({"id": sha, "ts": when, "kind": "commit",
                  "title": "%s: %s" % (subject.replace('"', "'"), author),
                  "body": "", "meta": {"author": author}}))
PY
    done < <(git -C "$repo" log --since="${HOURS} hours ago" --pretty=format:'%h|%aI|%s|%an' 2>/dev/null)
  done < <(find "$root" -maxdepth 2 -name .git -type d 2>/dev/null | sed 's#/\.git$##')
done
