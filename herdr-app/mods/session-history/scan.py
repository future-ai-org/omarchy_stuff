#!/usr/bin/env python3
"""Session history: past Claude Code and Codex sessions on this machine, newest first.

Claude Code: ~/.claude/projects/<project>/<session>.jsonl (subagent transcripts skipped).
  Title: /rename title > Claude's auto title > first prompt. Folder: the session's cwd.
Codex: ~/.codex/sessions/**/rollout-*.jsonl, user threads only (guardian/subagent
  reviews skipped). Title: session_index.jsonl thread name > first prompt.
Prints JSON {"sessions": [...]}. Caches per file (mtime, size) in
~/.cache/herdr-session-history.json. Reads no credentials, no network.
"""
import glob
import json
import os
import sys

HOME = os.path.expanduser("~")
CACHE = os.path.join(HOME, ".cache", "herdr-session-history.json")
LIMIT = int(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1].isdigit() else 300


def clean(text):
    text = " ".join(str(text).split())
    return text[:200]


def prompt_text(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        for c in content:
            if isinstance(c, dict) and c.get("type") in ("text", "input_text"):
                return c.get("text", "")
    return ""


def is_noise(text):
    t = text.lstrip()
    return (not t or t.startswith("<") or t.startswith("# AGENTS.md") or t.startswith("Caveat:")
            or t.startswith("[Request interrupted"))


def scan_claude_file(path):
    sid = os.path.splitext(os.path.basename(path))[0]
    cwd = branch = first = ai = custom = None
    with open(path, "rb") as f:
        for raw in f:
            try:
                d = json.loads(raw)
            except Exception:
                continue
            t = d.get("type")
            if t == "custom-title" and d.get("customTitle"):
                custom = d["customTitle"]
            elif t == "ai-title" and d.get("aiTitle"):
                ai = d["aiTitle"]
            elif t == "user" and first is None and not d.get("isMeta") and not d.get("isSidechain"):
                text = prompt_text((d.get("message") or {}).get("content"))
                if not is_noise(text):
                    first = text
            if cwd is None and d.get("cwd"):
                cwd = d["cwd"]
                branch = d.get("gitBranch")
            if d.get("sessionId") and d.get("sessionId") != sid and t in ("user", "assistant"):
                sid = d["sessionId"]
    if first is None and not (ai or custom):
        return None  # never got a real prompt
    return {"agent": "claude", "id": sid, "cwd": cwd, "branch": branch,
            "title": clean(custom or ai or first), "prompt": clean(first or "")}


def scan_codex_file(path):
    sid = cwd = first = branch = None
    with open(path, "rb") as f:
        for i, raw in enumerate(f):
            try:
                d = json.loads(raw)
            except Exception:
                continue
            p = d.get("payload") or {}
            if d.get("type") == "session_meta":
                if p.get("thread_source") not in (None, "user") or isinstance(p.get("source"), dict):
                    return {"skip": True}
                sid = p.get("id") or p.get("session_id")
                cwd = p.get("cwd")
                branch = (p.get("git") or {}).get("branch")
            elif p.get("type") == "user_message" and first is None:
                text = p.get("message") or ""
                if not is_noise(text):
                    first = text
            elif (d.get("type") == "response_item" and p.get("type") == "message" and p.get("role") == "user"
                  and first is None):
                text = prompt_text(p.get("content"))
                if not is_noise(text):
                    first = text
            if sid and first:
                break
    if not sid or first is None:
        return {"skip": True}
    return {"agent": "codex", "id": sid, "cwd": cwd, "branch": branch, "title": clean(first), "prompt": clean(first)}


def main():
    try:
        with open(CACHE) as f:
            cache = json.load(f)
        if cache.get("v") != 1:
            raise ValueError
    except Exception:
        cache = {"v": 1, "files": {}}
    files = cache["files"]
    fresh = {}
    out = []

    def visit(path, scanner):
        try:
            st = os.stat(path)
        except OSError:
            return
        key = [int(st.st_mtime), st.st_size]
        hit = files.get(path)
        if hit and hit.get("key") == key:
            rec = hit.get("rec")
        else:
            try:
                rec = scanner(path)
            except Exception:
                rec = None
        fresh[path] = {"key": key, "rec": rec}
        if rec and not rec.get("skip"):
            out.append(dict(rec, ts=st.st_mtime))

    for p in glob.glob(os.path.join(HOME, ".claude", "projects", "*", "*.jsonl")):
        visit(p, scan_claude_file)
    for p in glob.glob(os.path.join(HOME, ".codex", "sessions", "**", "*.jsonl"), recursive=True):
        visit(p, scan_codex_file)

    names = {}
    try:
        with open(os.path.join(HOME, ".codex", "session_index.jsonl")) as f:
            for line in f:
                try:
                    d = json.loads(line)
                except Exception:
                    continue
                if d.get("id") and d.get("thread_name"):
                    names[d["id"]] = d["thread_name"]
    except OSError:
        pass

    # Claude sessions still running: ~/.claude/sessions/<pid>.json (the .key files are never read).
    live = set()
    for p in glob.glob(os.path.join(HOME, ".claude", "sessions", "*.json")):
        try:
            pid = int(os.path.basename(p).split(".")[0])
            os.kill(pid, 0)
            with open(p) as f:
                sid = json.load(f).get("sessionId")
            if sid:
                live.add(sid)
        except Exception:
            continue

    for s in out:
        s["live"] = s["id"] in live
        if s["agent"] == "codex" and names.get(s["id"]):
            s["title"] = clean(names[s["id"]])
        s["exists"] = bool(s.get("cwd")) and os.path.isdir(s["cwd"])

    out.sort(key=lambda s: s["ts"], reverse=True)
    cache["files"] = fresh
    try:
        os.makedirs(os.path.dirname(CACHE), exist_ok=True)
        with open(CACHE + ".tmp", "w") as f:
            json.dump(cache, f)
        os.replace(CACHE + ".tmp", CACHE)
    except Exception:
        pass
    json.dump({"home": HOME, "sessions": out[:LIMIT], "total": len(out)}, sys.stdout)


main()
