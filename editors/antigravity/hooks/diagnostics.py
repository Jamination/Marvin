#!/usr/bin/env python3
"""PreInvocation hook: tells the agent what `marvin check` reports that it did not before.

Reads the hook payload on stdin, prints {} or {"injectSteps": [...]} on stdout. For each
workspace with an entry file (src/main.marv, else main.marv) it runs `marvin check --json -W`
when a .marv file is newer than the last run, and reports the diagnostics that were not there
then. The first run of a conversation only records what is there. It never fails the turn:
any problem prints {}.
"""
import hashlib
import json
import os
import subprocess
import sys

MARVIN = os.environ.get("MARVIN", "marvin")
SKIP = {".git", "build", "node_modules", "tmp", "target"}
LIMIT = 20


def entry_of(ws):
    for rel in ("src/main.marv", "main.marv"):
        if os.path.isfile(os.path.join(ws, rel)):
            return rel
    return None


def newest(ws):
    best = 0.0
    for root, dirs, files in os.walk(ws):
        dirs[:] = [d for d in dirs if d not in SKIP and not d.startswith(".")]
        for f in files:
            if f.endswith(".marv"):
                try:
                    best = max(best, os.stat(os.path.join(root, f)).st_mtime)
                except OSError:
                    pass
    return best


def check(ws, entry):
    r = subprocess.run([MARVIN, "check", "--json", "-W", entry], cwd=ws,
                       capture_output=True, text=True, timeout=10)
    return json.loads(r.stdout or "[]")


def key(d):
    return "%s|%s|%s" % (d.get("file"), d.get("code"), d.get("message"))


def main():
    payload = json.load(sys.stdin)
    base = os.environ.get("PLUGIN_DATA") or os.path.join(
        os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "marvin-antigravity")
    os.makedirs(base, exist_ok=True)
    lines = []
    for ws in payload.get("workspacePaths") or []:
        entry = entry_of(ws)
        if not entry:
            continue
        tag = hashlib.sha1(("%s\0%s" % (payload.get("conversationId"), ws)).encode()).hexdigest()
        path = os.path.join(base, tag + ".json")
        try:
            with open(path) as f:
                state = json.load(f)
        except (OSError, ValueError):
            state = None
        stamp = newest(ws)
        if state and stamp <= state["stamp"]:
            continue
        diags = check(ws, entry)
        keys = sorted({key(d) for d in diags})
        with open(path, "w") as f:
            json.dump({"stamp": stamp, "keys": keys}, f)
        if state is None:
            continue
        old = set(state["keys"])
        new = [d for d in diags if key(d) not in old]
        if new:
            lines.append("marvin check %s: %d new" % (entry, len(new)))
            for d in new[:LIMIT]:
                lines.append("%s:%s:%s: %s %s: %s" % (d.get("file"), d.get("line"), d.get("col"),
                                                      d.get("severity"), d.get("code"),
                                                      d.get("message")))
            if len(new) > LIMIT:
                lines.append("... and %d more" % (len(new) - LIMIT))
        elif old and not keys:
            lines.append("marvin check %s: no errors or warnings left" % entry)
    if not lines:
        return {}
    return {"injectSteps": [{"systemMessage": {"systemMessage": "\n".join(lines)}}]}


if __name__ == "__main__":
    try:
        out = main()
    except Exception:
        out = {}
    print(json.dumps(out))
