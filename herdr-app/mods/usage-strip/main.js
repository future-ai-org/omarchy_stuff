import { View, div } from "gpui-kit";
import { h_flex } from "gpui-base";
import { appHome, checking, exec, settings, theme, window } from "herdr";

// Thin status bar: Claude Code and Codex usage from local transcripts (scan.py).
// Claude keeps no quota % on disk, so it shows tokens; Codex shows the server's
// last-seen rate limits with their age. Nothing here reads credentials or the network.

const REFRESH_MS = 60_000;

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

function fmtTok(n) {
  if (!n) return "0";
  if (n >= 1e9) return (n / 1e9).toFixed(1) + "B";
  if (n >= 1e6) return (n / 1e6).toFixed(n >= 1e7 ? 0 : 1) + "M";
  if (n >= 1e3) return Math.round(n / 1e3) + "k";
  return String(n);
}

function clock(sec) {
  const d = new Date(sec * 1000);
  return `${String(d.getHours()).padStart(2, "0")}:${String(d.getMinutes()).padStart(2, "0")}`;
}

function day(sec) {
  const d = new Date(sec * 1000);
  return `${MONTHS[d.getMonth()]} ${d.getDate()}`;
}

function until(sec, now) {
  const m = Math.max(0, Math.round((sec - now) / 60));
  if (m < 60) return `${m}m`;
  if (m < 48 * 60) return `${Math.floor(m / 60)}h${String(m % 60).padStart(2, "0")}`;
  return `${Math.round(m / 1440)}d`;
}

function windowLabel(min) {
  if (min === 300) return "5h";
  if (min === 10080) return "wk";
  if (min >= 1440 && min % 1440 === 0) return `${min / 1440}d`;
  if (min >= 60) return `${Math.round(min / 60)}h`;
  return `${min}m`;
}

// ▰▰▰▱▱▱ in 8 cells
function bar(pct) {
  const cells = 8;
  const on = Math.max(0, Math.min(cells, Math.round((pct / 100) * cells)));
  return "▰".repeat(on) + "▱".repeat(cells - on);
}

export default class UsageStrip extends View {
  init(_props, cx) {
    this.data = null;
    this.error = null;
    if (checking()) return;
    this.refresh(cx);
    cx.timer.every(REFRESH_MS, (cx) => {
      if (window()?.visible === false) return;
      this.refresh(cx);
    });
  }

  refresh(cx) {
    if (this.busy) return;
    this.busy = true;
    cx.spawn(async (cx) => {
      try {
        const r = await exec("python3", ["-I", `${appHome()}/mods/usage-strip/scan.py`], { timeout: 60_000 });
        if (r.code === 0) { this.data = JSON.parse(r.stdout); this.error = null; }
        else this.error = (r.stderr || "scan failed").trim().split("\n").pop();
      } catch (e) {
        this.error = String(e?.message ?? e);
      }
      this.busy = false;
      cx.notify();
    });
  }

  level(t, pct) {
    if (pct >= 90) return t.blocked;
    if (pct >= 70) return t.ansi3 ?? t.done;
    return t.accent;
  }

  sep(t) {
    return div().text_color(t.border).child("│");
  }

  claude(t, c, now) {
    const parts = [div().text_color(t.foreground).font_medium().child("Claude")];
    if (!c || c.error) return parts.concat(div().text_color(t.dim).child(c?.error ? "unreadable" : "…"));
    if (c.limit_message) {
      parts.push(div().text_color(t.blocked).truncate().max_w(320).child(c.limit_message[1]));
      parts.push(this.sep(t));
    }
    if (c.block) {
      parts.push(h_flex().gap(4)
        .child(div().text_color(t.dim).child("5h~"))
        .child(div().text_color(t.muted).child(fmtTok(c.block.tokens)))
        .child(div().text_color(t.dim).child(`· ends ~${clock(c.block.end)} (${until(c.block.end, now)})`)));
    } else {
      parts.push(div().text_color(t.dim).child("5h idle"));
    }
    parts.push(this.sep(t));
    parts.push(h_flex().gap(4).child(div().text_color(t.dim).child("today")).child(div().text_color(t.muted).child(fmtTok(c.today))));
    parts.push(h_flex().gap(4).child(div().text_color(t.dim).child("7d")).child(div().text_color(t.muted).child(fmtTok(c.week))));
    return parts;
  }

  codex(t, c, now) {
    const parts = [div().text_color(t.foreground).font_medium().child("Codex")];
    if (!c || c.error) return parts.concat(div().text_color(t.dim).child(c?.error ? "unreadable" : "…"));
    if (!c.limits?.length) parts.push(div().text_color(t.dim).child("no limits seen"));
    for (const w of c.limits ?? []) {
      const pct = Math.round(w.used_percent ?? 0);
      const reset = w.resets_at;
      const passed = reset && reset <= now;
      const label = windowLabel(w.window_minutes);
      parts.push(h_flex().gap(4)
        .child(div().text_color(t.dim).child(label))
        .child(div().text_color(passed ? t.dim : this.level(t, pct)).child(bar(pct)))
        .child(div().text_color(passed ? t.dim : t.muted).child(`${pct}%`))
        .child(div().text_color(t.dim).child(passed ? "· reset since" : reset ? `· resets ${until(reset, now)}` : "")));
    }
    if (c.as_of) {
      const age = now - c.as_of;
      parts.push(div().text_color(t.dim).child(`as of ${age < 86400 ? clock(c.as_of) : day(c.as_of)}${c.plan ? ` · ${c.plan}` : ""}`));
    }
    parts.push(this.sep(t));
    parts.push(h_flex().gap(4).child(div().text_color(t.dim).child("today")).child(div().text_color(t.muted).child(fmtTok(c.today))));
    parts.push(h_flex().gap(4).child(div().text_color(t.dim).child("7d")).child(div().text_color(t.muted).child(fmtTok(c.week))));
    return parts;
  }

  render() {
    const t = theme();
    const d = this.data;
    const now = d?.now ?? Date.now() / 1000;
    const font = settings().font_family ?? "JetBrains Mono";
    const tip = "Local transcripts only. Claude: tokens (input+output+cache writes), 5h block estimated from first message per hour; Claude stores no quota % locally. Codex: last rate_limits it logged. Refreshes every minute; click to refresh now.";
    return h_flex().id("usage-strip").size_full().px(14).gap(10).items_center().overflow_hidden()
      .bg(t.chrome).font_family(font).text_size(11).text_color(t.muted)
      .cursor_pointer().tooltip(tip).on_click((_e, cx) => this.refresh(cx))
      .children(this.claude(t, d?.claude, now))
      .child(div().text_color(t.border).child("┃"))
      .children(this.codex(t, d?.codex, now))
      .child(div().flex_1())
      .when(Boolean(this.error), el => el.child(div().text_color(t.blocked).truncate().max_w(260).child(this.error)));
  }
}
