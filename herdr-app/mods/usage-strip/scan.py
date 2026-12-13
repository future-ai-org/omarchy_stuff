#!/usr/bin/env python3
"""Usage strip data: reads Claude Code and Codex transcripts on this machine.

Prints one JSON object. Never reads credentials (auth.json, .credentials.json),
never calls the network. Keeps an incremental cache in ~/.cache/herdr-usage-strip.json
so only new lines of growing transcripts are parsed on each refresh.

Claude Code: no quota percentage is stored locally, so this reports tokens
(input + output + cache writes; cache reads left out) for an estimated 5-hour
block, today and the last 7 days, plus any recent "limit" error the CLI logged.
Codex: rollout files carry the server's rate_limits (used %, window, reset) on
each token_count event; the newest non-empty one is reported with its age.
"""
import glob
import json
import os
import sys
import time

HOME = os.path.expanduser("~")
CACHE = os.path.join(HOME, ".cache", "herdr-usage-strip.json")
NOW = time.time()
WEEK = 7 * 86400
CODEX_KEEP = 35 * 86400  # Codex windows can be 30 days long


def iso(ts):
    # "2026-12-13T19:58:05.569Z" -> epoch seconds
    try:
        from datetime import datetime
        return datetime.fromisoformat(ts.replace("Z", "+00:00")).timestamp()
    except Exception:
        return None


def load_cache():
    try:
        with open(CACHE) as f:
            c = json.load(f)
        if c.get("v") == 2:
            return c
    except Exception:
        pass
    return {"v": 2, "claude": {}, "codex": {}}


def read_new(path, entry):
    """Yields complete new lines since entry['off']; resets if the file shrank."""
    size = os.path.getsize(path)
    if size < entry.get("off", 0):
        entry.clear()
    off = entry.get("off", 0)
    if size == off:
        return
    with open(path, "rb") as f:
        f.seek(off)
        data = f.read()
    end = data.rfind(b"\n")
    if end < 0:
        return
    entry["off"] = off + end + 1
    for raw in data[: end + 1].splitlines():
        if raw.strip():
            yield raw


def scan_claude(cache):
    files = glob.glob(os.path.join(HOME, ".claude", "projects", "**", "*.jsonl"), recursive=True)
    seen_paths = set()
    for p in files:
        try:
            if NOW - os.path.getmtime(p) > WEEK + 86400:
                continue
        except OSError:
            continue
        seen_paths.add(p)
        e = cache.setdefault(p, {})
        ev = e.setdefault("ev", {})  # message id -> [ts, tokens]
        for raw in read_new(p, e):
            if b'"assistant"' not in raw:
                continue
            try:
                d = json.loads(raw)
            except Exception:
                continue
            if d.get("type") != "assistant":
                continue
            m = d.get("message") or {}
            ts = iso(d.get("timestamp", ""))
            if ts is None:
                continue
            if d.get("isApiErrorMessage"):
                text = " ".join(c.get("text", "") for c in (m.get("content") or []) if isinstance(c, dict))
                if "limit" in text.lower():
                    e["err"] = [ts, text.strip()[:160]]
                continue
            u = m.get("usage") or {}
            tok = (u.get("input_tokens") or 0) + (u.get("output_tokens") or 0) + (u.get("cache_creation_input_tokens") or 0)
            mid = m.get("id") or d.get("uuid")
            if tok and mid:
                ev[mid] = [ts, tok]  # streamed copies of one message share an id: last wins
    for p in list(cache):
        if p not in seen_paths:
            del cache[p]

    events = sorted(v for e in cache.values() for v in e.get("ev", {}).values())
    midnight = time.mktime(time.localtime(NOW)[:3] + (0, 0, 0, 0, 0, -1))
    today = sum(t for ts, t in events if ts >= midnight)
    week = sum(t for ts, t in events if ts >= NOW - WEEK)
    # 5-hour block, estimated like ccusage: starts at the hour of the first message
    # after the previous block ended; the server's real window may differ.
    start = None
    for ts, _ in events:
        if start is None or ts >= start + 5 * 3600:
            start = ts - ts % 3600
    block = None
    if start is not None and NOW < start + 5 * 3600:
        block = {
            "start": start,
            "end": start + 5 * 3600,
            "tokens": sum(t for ts, t in events if ts >= start),
        }
    errs = [e["err"] for e in cache.values() if e.get("err")]
    err = max(errs) if errs else None
    if err and NOW - err[0] > 6 * 3600:
        err = None
    return {"today": today, "week": week, "block": block, "limit_message": err, "messages_week": len(events)}


def scan_codex(cache):
    files = glob.glob(os.path.join(HOME, ".codex", "sessions", "**", "*.jsonl"), recursive=True)
    files += glob.glob(os.path.join(HOME, ".codex", "archived_sessions", "**", "*.jsonl"), recursive=True)
    seen_paths = set()
    for p in files:
        try:
            if NOW - os.path.getmtime(p) > CODEX_KEEP:
                continue
        except OSError:
            continue
        seen_paths.add(p)
        e = cache.setdefault(p, {})
        ev = e.setdefault("ev", [])
        for raw in read_new(p, e):
            if b'"token_count"' not in raw:
                continue
            try:
                d = json.loads(raw)
            except Exception:
                continue
            pl = d.get("payload") or {}
            if pl.get("type") != "token_count":
                continue
            ts = iso(d.get("timestamp", ""))
            if ts is None:
                continue
            info = pl.get("info") or {}
            tot = info.get("total_token_usage") or {}
            total = (tot.get("input_tokens") or 0) - (tot.get("cached_input_tokens") or 0) + (tot.get("output_tokens") or 0)
            prev = e.get("total", 0)
            if total > prev:
                ev.append([ts, total - prev])
                e["total"] = total
            rl = pl.get("rate_limits") or {}
            if rl.get("primary") or rl.get("secondary"):
                e["rl"] = [ts, {k: rl.get(k) for k in ("limit_id", "primary", "secondary", "plan_type", "rate_limit_reached_type")}]
    for p in list(cache):
        if p not in seen_paths:
            del cache[p]

    events = [v for e in cache.values() for v in e.get("ev", [])]
    midnight = time.mktime(time.localtime(NOW)[:3] + (0, 0, 0, 0, 0, -1))
    rls = [e["rl"] for e in cache.values() if e.get("rl")]
    latest = max(rls, key=lambda r: r[0]) if rls else None
    limits = []
    if latest:
        for slot in ("primary", "secondary"):
            w = latest[1].get(slot)
            if w:
                limits.append({
                    "window_minutes": w.get("window_minutes"),
                    "used_percent": w.get("used_percent"),
                    "resets_at": w.get("resets_at"),
                })
    return {
        "today": sum(t for ts, t in events if ts >= midnight),
        "week": sum(t for ts, t in events if ts >= NOW - WEEK),
        "limits": limits,
        "as_of": latest[0] if latest else None,
        "plan": latest[1].get("plan_type") if latest else None,
        "reached": latest[1].get("rate_limit_reached_type") if latest else None,
    }


def main():
    cache = load_cache()
    out = {"now": NOW}
    try:
        out["claude"] = scan_claude(cache["claude"])
    except Exception as ex:
        out["claude"] = {"error": str(ex)}
    try:
        out["codex"] = scan_codex(cache["codex"])
    except Exception as ex:
        out["codex"] = {"error": str(ex)}
    if "--no-write" not in sys.argv:
        try:
            os.makedirs(os.path.dirname(CACHE), exist_ok=True)
            tmp = CACHE + ".tmp"
            with open(tmp, "w") as f:
                json.dump(cache, f)
            os.replace(tmp, CACHE)
        except Exception:
            pass
    json.dump(out, sys.stdout)


main()
