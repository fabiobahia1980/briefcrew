#!/usr/bin/env python3
"""bc-collect.py — turn declarative sources into brief blocks.

    bc-collect.py --hours 24 [--home DIR] [--json] [--sources FILE] [--only id,id]

Every source produces exactly one block:

    ## <label> (window 24h)
    - <MM-DD HH:MM> <kind> <title>[ — <body>]

or, when it cannot be read:

    ## <label> (window 24h)
    unavailable: <one reason>

The contract that matters: a source that fails prints `unavailable`, never nothing and never a
guess. Exit code is 0 whenever the collector itself did its job, however many sources failed —
a dead feed is data, a crashed collector is a bug.
"""
import argparse
import glob as globmod
import json
import os
import shlex
import subprocess
import sys
from datetime import datetime, timedelta, timezone

KIND_ORDER = {
    "deadline": 0, "dm": 1, "mail": 2, "event": 3, "case": 4,
    "commit": 5, "task": 6, "note": 7, "metric": 8,
}


def now():
    return datetime.now(timezone.utc)


def parse_ts(value):
    """Accept epoch seconds, ISO-8601, or 'YYYY-MM-DD HH:MM:SS'. Naive values are local time."""
    if value is None or value == "":
        return None
    if isinstance(value, (int, float)):
        return datetime.fromtimestamp(float(value), timezone.utc)
    text = str(value).strip().replace("Z", "+00:00")
    for fmt in ("%Y-%m-%dT%H:%M:%S%z", "%Y-%m-%dT%H:%M:%S", "%Y-%m-%d %H:%M:%S%z",
                "%Y-%m-%d %H:%M:%S", "%Y-%m-%d"):
        try:
            dt = datetime.strptime(text, fmt)
        except ValueError:
            continue
        if dt.tzinfo is None:
            dt = dt.astimezone()
        return dt.astimezone(timezone.utc)
    try:
        dt = datetime.fromisoformat(text)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.astimezone()
    return dt.astimezone(timezone.utc)


class Block:
    def __init__(self, src, hours):
        self.id = src["id"]
        self.label = src.get("label") or src["id"]
        self.hours = hours
        self.cap = int(src.get("cap", 12))
        self.records = []
        self.error = None
        self.raw = None          # set by `raw` sources: an existing collector, adopted verbatim
        self.note = src.get("note")
        self.window_start = now() - timedelta(hours=hours)
        # A window is a horizon in both directions: an appointment in four hours belongs to
        # today's brief exactly as much as a message from four hours ago.
        self.window_end = now() + timedelta(hours=hours)

    # --- record intake ---
    def add(self, rec, default_kind="note"):
        ts = parse_ts(rec.get("ts") or rec.get("timestamp") or rec.get("date") or rec.get("time"))
        if ts is None:
            return  # an undated record cannot be placed in a window: dropping it is honest
        if ts < self.window_start or ts > self.window_end:
            return
        title = str(rec.get("title") or rec.get("subject") or rec.get("summary") or "").strip()
        if not title:
            return
        self.records.append({
            "id": str(rec.get("id") or title)[:200],
            "ts": ts,
            "kind": str(rec.get("kind") or default_kind).lower(),
            "title": title,
            "body": str(rec.get("body") or rec.get("snippet") or "").strip(),
            "meta": rec.get("meta") or {},
        })

    def fail(self, reason):
        self.error = " ".join(str(reason).split())[:300]

    # --- output ---
    def render(self, body_chars=160):
        head = "## %s (window %dh)" % (self.label, self.hours)
        if self.error:
            return "%s\nunavailable: %s" % (head, self.error)
        if self.raw is not None:
            return "%s\n%s" % (head, self.raw.strip())
        if not self.records:
            return "%s\nquiet: no records in window" % head
        seen, rows = set(), []
        for rec in sorted(self.records, key=lambda r: (-r["ts"].timestamp(), KIND_ORDER.get(r["kind"], 9))):
            key = (rec["kind"], rec["title"].lower())
            if key in seen:
                continue
            seen.add(key)
            line = "- %s %s %s" % (rec["ts"].astimezone().strftime("%m-%d %H:%M"), rec["kind"], rec["title"])
            if rec["body"]:
                body = " ".join(rec["body"].split())
                if len(body) > body_chars:
                    body = body[: body_chars - 1].rstrip() + "…"
                line += " — " + body
            rows.append(line)
            if len(rows) >= self.cap:
                break
        extra = len(self.records) - len(rows)
        out = [head] + rows
        if extra > 0:
            out.append("(+%d more in window, capped)" % extra)
        return "\n".join(out)

    def as_dict(self):
        return {"id": self.id, "label": self.label, "hours": self.hours,
                "error": self.error,
                "count": len(self.records) if self.raw is None else len(self.raw.splitlines()),
                "records": [{**r, "ts": r["ts"].isoformat()} for r in self.records]}


# --- source types -------------------------------------------------------------------

def load_jsonl(block, spec, home):
    path = spec["path"]
    if not os.path.isabs(path):
        path = os.path.join(home, path)
    if not os.path.exists(path):
        block.fail("%s does not exist" % rel(path, home))
        return
    bad = 0
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for raw in fh:
            raw = raw.strip()
            if not raw:
                continue
            try:
                rec = json.loads(raw)
            except ValueError:
                bad += 1
                continue
            if isinstance(rec, dict):
                block.add(rec, spec.get("kind", "note"))
    if bad and not block.records:
        block.fail("%s has %d malformed line(s) and no readable record" % (rel(path, home), bad))


def load_files(block, spec, home):
    path = spec.get("path", ".")
    if not os.path.isabs(path):
        path = os.path.join(home, path)
    pattern = spec.get("glob", "*")
    if not os.path.isdir(path):
        block.fail("directory %s does not exist" % rel(path, home))
        return
    for item in sorted(globmod.glob(os.path.join(path, pattern))):
        if not os.path.isfile(item):
            continue
        try:
            stat = os.stat(item)
            with open(item, "r", encoding="utf-8", errors="replace") as fh:
                text = fh.read(4000)
        except OSError as exc:
            block.fail("cannot read %s: %s" % (rel(item, home), exc))
            return
        title = os.path.splitext(os.path.basename(item))[0]
        first = next((ln.strip() for ln in text.splitlines() if ln.strip()), "")
        block.add({"id": item, "ts": stat.st_mtime, "kind": spec.get("kind", "note"),
                   "title": title, "body": first}, spec.get("kind", "note"))


def load_cmd(block, spec, home, timeout):
    cmd = spec.get("cmd") or ""
    if not cmd:
        block.fail("cmd source has no command")
        return
    env = dict(os.environ)
    env.setdefault("BC_HOME", home)
    # A source may need to know the brief's window (a cache reader, a windowed API call).
    env["BC_HOURS"] = str(block.hours)
    try:
        proc = subprocess.run(cmd, shell=True, cwd=home, env=env, timeout=timeout,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except subprocess.TimeoutExpired:
        block.fail("command timed out after %ds" % timeout)
        return
    out = proc.stdout.decode("utf-8", "replace")
    err = proc.stderr.decode("utf-8", "replace").strip()
    if proc.returncode != 0:
        first = (err.splitlines() or ["no stderr"])[0]
        block.fail("command exited %d: %s" % (proc.returncode, first))
        return
    parsed = 0
    for raw in out.splitlines():
        raw = raw.strip()
        if not raw or raw.startswith("#"):
            continue
        try:
            rec = json.loads(raw)
        except ValueError:
            continue
        if isinstance(rec, dict):
            block.add(rec, spec.get("kind", "note"))
            parsed += 1
    if parsed == 0 and out.strip():
        block.fail("command printed no JSON record (expected one JSON object per line)")


def load_rss(block, spec, home, timeout):
    import urllib.request
    import xml.etree.ElementTree as ET
    url = spec.get("url") or ""
    if not url:
        block.fail("rss source has no url")
        return
    try:
        with urllib.request.urlopen(url, timeout=timeout) as resp:
            payload = resp.read(2_000_000)
    except Exception as exc:  # noqa: BLE001 - any transport failure is 'unavailable'
        block.fail("fetch failed: %s" % exc)
        return
    try:
        root = ET.fromstring(payload)
    except ET.ParseError as exc:
        block.fail("not valid XML: %s" % exc)
        return
    ns = {"a": "http://www.w3.org/2005/Atom"}
    items = root.findall(".//item") or root.findall(".//a:entry", ns)
    for item in items:
        def text(tag):
            node = item.find(tag) or item.find("a:" + tag, ns)
            return (node.text or "").strip() if node is not None and node.text else ""
        link = text("link") or text("guid")
        block.add({"id": link or text("title"), "ts": text("pubDate") or text("updated") or text("published"),
                   "kind": spec.get("kind", "note"), "title": text("title"), "body": text("description")},
                  spec.get("kind", "note"))


def load_raw(block, spec, home, timeout):
    """Adopt a collector you already have, verbatim.

    Migration path: an existing `## Heading`-printing script becomes a briefcrew source
    without a rewrite. The contract still holds — no output and a non-zero exit are gaps,
    and what the script prints is what the writer sees, unedited.
    """
    cmd = spec.get("cmd") or ""
    if not cmd:
        block.fail("raw source has no command")
        return
    env = dict(os.environ)
    env.setdefault("BC_HOME", home)
    env["BC_HOURS"] = str(block.hours)
    try:
        proc = subprocess.run(cmd, shell=True, cwd=home, env=env, timeout=timeout,
                              stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except subprocess.TimeoutExpired:
        block.fail("command timed out after %ds" % timeout)
        return
    out = proc.stdout.decode("utf-8", "replace").strip()
    err = proc.stderr.decode("utf-8", "replace").strip()
    if proc.returncode != 0:
        first = (err.splitlines() or ["no stderr"])[0]
        block.fail("command exited %d: %s" % (proc.returncode, first))
        return
    if not out:
        block.fail("command printed nothing (an adopted collector must say why it is empty)")
        return
    # A collector that prints its own `## Heading` keeps it; strip the duplicate level only.
    if out.startswith("## "):
        out = "\n".join(out.splitlines()[1:]).strip() or out
    block.raw = out


LOADERS = {"jsonl": load_jsonl, "files": load_files, "rss": load_rss}



def load_cadence(path):
    """cadence.json is tracked; cadence.local.json is the operator's, gitignored.

    The home is also the git checkout, so without this split every local tuning of a window or
    a ceiling shows up as a diff and collides on the next pull.
    """
    cfg = json.load(open(path, encoding="utf-8"))
    local = os.path.join(os.path.dirname(path), "cadence.local.json")
    if os.path.exists(local):
        try:
            over = json.load(open(local, encoding="utf-8"))
        except ValueError as exc:
            sys.stderr.write("cadence.local.json is not valid JSON (%s) — ignoring it\n" % exc)
            return cfg
        defaults = {**cfg.get("defaults", {}), **over.get("defaults", {})}
        briefs = dict(cfg.get("briefs", {}))
        for name, patch in (over.get("briefs") or {}).items():
            merged = dict(briefs.get(name, {}))
            for key, value in patch.items():
                if key == "sections" and isinstance(value, list):
                    merged["sections"] = value          # a list replaces wholesale
                elif isinstance(value, dict) and isinstance(merged.get(key), dict):
                    merged[key] = {**merged[key], **value}
                else:
                    merged[key] = value
            briefs[name] = merged
        cfg = {"defaults": defaults, "briefs": briefs}
    return cfg

def rel(path, home):
    try:
        return os.path.relpath(path, home)
    except ValueError:
        return path


def run(home, sources_path, hours, only=None, defaults=None):
    defaults = defaults or {}
    timeout = int(defaults.get("timeout_seconds", 30))
    body_chars = int(defaults.get("body_chars", 160))
    with open(sources_path, "r", encoding="utf-8") as fh:
        cfg = json.load(fh)
    blocks = []
    for spec in cfg.get("sources", []):
        if only and spec.get("id") not in only:
            continue
        if spec.get("enabled") is False:
            continue
        spec.setdefault("cap", defaults.get("line_cap_per_source", 12))
        # A source may need longer than the global default: a browser-backed collector wakes
        # Chrome, which is a 60-120s first call. Per-source override keeps the default tight.
        timeout = int(spec.get("timeout") or defaults.get("timeout_seconds", 30))
        block = Block(spec, hours)
        stype = spec.get("type", "jsonl")
        try:
            if stype == "raw":
                load_raw(block, spec, home, timeout)
            elif stype == "cmd":
                load_cmd(block, spec, home, timeout)
            elif stype in LOADERS:
                LOADERS[stype](block, spec, home)
            else:
                block.fail("unknown source type %r (jsonl, cmd, raw, files, rss)" % stype)
        except Exception as exc:  # noqa: BLE001 - one bad source must not kill the run
            block.fail("%s: %s" % (type(exc).__name__, exc))
        blocks.append((block, body_chars))
    return blocks


def main(argv=None):
    if argv and argv[0] == "cadence":
        # One merged view of cadence.json + cadence.local.json, so no caller re-implements it.
        argv = argv[1:]
        a = argparse.ArgumentParser(description="print merged cadence")
        a.add_argument("--home", default=os.environ.get("BC_HOME") or os.getcwd())
        a.add_argument("--brief", default=None)
        ns = a.parse_args(argv)
        home_dir = os.path.abspath(os.path.expanduser(ns.home))
        cfg = load_cadence(os.path.join(home_dir, "config", "cadence.json"))
        if ns.brief:
            if ns.brief not in cfg["briefs"]:
                sys.stderr.write("unknown brief %r (have: %s)\n" % (ns.brief, ", ".join(cfg["briefs"])))
                return 2
            print(json.dumps(cfg["briefs"][ns.brief]))
        else:
            print(json.dumps(cfg))
        return 0
    ap = argparse.ArgumentParser(description="collect brief blocks")
    ap.add_argument("--hours", type=int, default=24)
    ap.add_argument("--home", default=os.environ.get("BC_HOME") or os.getcwd())
    ap.add_argument("--sources", default=None)
    ap.add_argument("--only", default=None)
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args(argv)

    home = os.path.abspath(os.path.expanduser(args.home))
    sources_path = args.sources or os.path.join(home, "config", "sources.json")
    cadence_path = os.path.join(home, "config", "cadence.json")
    defaults = {}
    try:
        defaults = load_cadence(cadence_path).get("defaults", {})
    except OSError:
        pass

    if not os.path.exists(sources_path):
        print("## sources (window %dh)\nunavailable: %s missing — copy config/sources.example.json"
              % (args.hours, rel(sources_path, home)))
        return 0

    only = set(x.strip() for x in args.only.split(",") if x.strip()) if args.only else None
    blocks = run(home, sources_path, args.hours, only, defaults)
    if args.json:
        print(json.dumps({"hours": args.hours,
                          "generated": now().isoformat(),
                          "blocks": [b.as_dict() for b, _ in blocks]}, indent=2))
        return 0
    print("\n\n".join(b.render(chars) for b, chars in blocks))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
