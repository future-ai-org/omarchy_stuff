import { View, div, image } from "gpui-kit";
import { h_flex, v_flex, InputState, Input, ScrollHandle } from "gpui-base";
import { appHome, checking, exec, nextCommand, notify, run, settings, theme, window } from "herdr";

// History panel: past Claude Code and Codex sessions (scan.py reads their transcripts),
// newest first. Click or Enter resumes one in a new tab in the session's folder.

const REFRESH_MS = 120_000;
const FILTERS = [["all", "All"], ["claude", "Claude"], ["codex", "Codex"]];

const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

function ago(ts, now) {
  const s = Math.max(0, now - ts);
  if (s < 60) return "now";
  if (s < 3600) return `${Math.floor(s / 60)}m`;
  if (s < 86400) return `${Math.floor(s / 3600)}h`;
  if (s < 7 * 86400) return `${Math.floor(s / 86400)}d`;
  const d = new Date(ts * 1000);
  return `${MONTHS[d.getMonth()]} ${d.getDate()}`;
}

function shortDir(cwd, home) {
  if (!cwd) return "?";
  let p = cwd;
  if (home && (p === home || p.startsWith(home + "/"))) p = "~" + p.slice(home.length);
  const parts = p.split("/").filter(Boolean);
  return parts.length > 3 ? "…/" + parts.slice(-2).join("/") : p;
}

export default class SessionHistory extends View {
  init(_props, cx) {
    this.sessions = [];
    this.home = "";
    this.total = 0;
    this.kind = "all";
    this.query = "";
    this.at = 0;
    this.error = null;
    this.scroll = ScrollHandle.new();
    this.handle = cx.focus_handle();
    this.input = InputState.new({ placeholder: "Filter sessions…" });
    this.input.on("change", (_e, cx) => { this.query = this.input.value(); this.at = 0; cx.notify(); });
    this.input.on("submit", (_e, cx) => this.resume(this.visible()[this.at], cx));
    if (checking()) return;
    this.refresh(cx);
    cx.timer.every(REFRESH_MS, (cx) => {
      if (window()?.visible === false) return;
      this.refresh(cx);
    });
    cx.spawn(async (cx) => {
      for (;;) {
        const c = await nextCommand();
        if (c === "focus") this.input.focus();
        else if (c === "refresh") this.refresh(cx);
        cx.notify();
      }
    });
  }

  refresh(cx) {
    if (this.busy) return;
    this.busy = true;
    cx.notify();
    cx.spawn(async (cx) => {
      try {
        const r = await exec("python3", ["-I", `${appHome()}/mods/session-history/scan.py`, "400"], { timeout: 120_000 });
        if (r.code === 0) {
          const d = JSON.parse(r.stdout);
          this.sessions = d.sessions ?? [];
          this.home = d.home ?? "";
          this.total = d.total ?? this.sessions.length;
          this.error = null;
        } else this.error = (r.stderr || "scan failed").trim().split("\n").pop();
      } catch (e) {
        this.error = String(e?.message ?? e);
      }
      this.busy = false;
      cx.notify();
    });
  }

  visible() {
    const q = this.query.trim().toLowerCase();
    return this.sessions.filter(s => (this.kind === "all" || s.agent === this.kind)
      && (!q || `${s.title} ${s.prompt} ${s.cwd ?? ""} ${s.id}`.toLowerCase().includes(q)));
  }

  resume(s, _cx) {
    if (!s) return;
    if (s.live) {
      notify({ title: "Session still running", body: `"${s.title}" is open in another terminal; look in the Agents list.`, level: "warning", timeout: 5000 });
      return;
    }
    const argv = s.agent === "claude" ? ["claude", "--resume", s.id] : ["codex", "--no-daemon", "resume", s.id];
    const args = { argv };
    if (s.exists) args.folder = s.cwd;
    else notify({ title: "Folder is gone", body: `${s.cwd ?? "Unknown folder"}; resuming from home.`, level: "warning", timeout: 5000 });
    run("tab.new", args);
  }

  chip(t, value, label) {
    const on = this.kind === value;
    return div().id(`hist-kind-${value}`).px(7).py(1).rounded(5).cursor_pointer()
      .text_color(on ? t.foreground : t.dim).when(on, el => el.bg(t.selected))
      .hover(s => s.text_color(t.foreground))
      .on_click((_e, cx) => { this.kind = value; this.at = 0; cx.notify(); })
      .child(label);
  }

  row(t, s, i, now) {
    const sel = i === this.at;
    const icon = `icons/${s.agent}.svg`;
    return h_flex().id(`hist-${s.agent}-${s.id}`).w_full().px(8).py(5).gap(8).items_start().rounded(6)
      .cursor_pointer().when(sel, el => el.bg(t.hover)).hover(st => st.bg(t.hover))
      .tooltip(`${s.agent === "claude" ? "claude --resume" : "codex resume"} ${s.id}\n${s.cwd ?? ""}${s.prompt && s.prompt !== s.title ? `\n\n${s.prompt}` : ""}`)
      .on_click((_e, cx) => { this.at = i; this.resume(s, cx); cx.notify(); })
      .child(image(icon).size(14).mt(2).flex_none().opacity(0.85))
      .child(v_flex().flex_1().min_w(0).gap(1)
        .child(div().truncate().text_size(12.5).text_color(t.foreground).child(s.title || "(untitled)"))
        .child(h_flex().gap(6).text_size(11).text_color(t.dim)
          .child(div().min_w(0).truncate().font_family(settings().font_family ?? "JetBrains Mono")
            .text_color(s.exists ? t.dim : t.blocked).child(shortDir(s.cwd, this.home)))
          .when(Boolean(s.branch) && s.branch !== "HEAD", el => el.child(div().flex_none().text_color(t.dim).child(`⎇ ${s.branch}`)))))
      .child(h_flex().flex_none().gap(5).items_center().text_size(11).text_color(t.dim)
        .when(Boolean(s.live), el => el.child(div().size(6).rounded(3).bg(t.working).tooltip("Running now")))
        .child(ago(s.ts, now)));
  }

  move(by, n) {
    if (!n) return;
    this.at = Math.max(0, Math.min(n - 1, this.at + by));
    this.scroll.scroll_to_item(this.at);
  }

  render() {
    const t = theme();
    const list = this.visible();
    if (this.at >= list.length) this.at = Math.max(0, list.length - 1);
    const now = Date.now() / 1000;
    const shown = list.slice(0, 250);
    return v_flex().id("session-history").size_full().min_h(0).bg(t.background).text_color(t.muted)
      .track_focus(this.handle)
      .on_key_down((e, cx) => {
        if (e.keystroke === "down" || e.keystroke === "ctrl-n") this.move(1, shown.length);
        else if (e.keystroke === "up" || e.keystroke === "ctrl-p") this.move(-1, shown.length);
        else if (e.keystroke === "enter") this.resume(shown[this.at], cx);
        else return;
        cx.stop_propagation();
        cx.notify();
      })
      .child(h_flex().h(32).flex_none().px(12).items_center().justify_between()
        .child(h_flex().gap(6).items_center().text_size(12).font_medium().text_color(t.foreground)
          .child("History").child(div().text_color(t.dim).font_normal().child(String(list.length))))
        .child(h_flex().gap(2).items_center().text_size(11)
          .children(FILTERS.map(([v, l]) => this.chip(t, v, l)))
          .child(div().id("hist-refresh").ml(4).px(5).rounded(5).cursor_pointer().text_color(t.dim)
            .hover(s => s.text_color(t.foreground)).tooltip("Rescan transcripts")
            .on_click((_e, cx) => this.refresh(cx))
            .child(this.busy ? div().frames(["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"], 90) : "↻"))))
      .child(h_flex().h(28).mx(10).mb(6).flex_none().px(8).items_center().rounded(6).border_1().border_color(t.border)
        .child(Input.new(this.input).flex_1().h_full().text_size(12).text_color(t.foreground)))
      .when(Boolean(this.error), el => el.child(div().px(12).pb(6).text_size(11).text_color(t.blocked).child(this.error)))
      .when(!this.busy && !this.error && shown.length === 0, el => el.child(div().px(12).text_size(12).text_color(t.dim)
        .child(this.sessions.length ? "No session matches." : "No Claude Code or Codex sessions found.")))
      .child(v_flex().id("hist-list").flex_1().min_h(0).px(4).pb(6)
        .overflow_y_scrollbar().mode("hover").track_scroll(this.scroll)
        .children(shown.map((s, i) => this.row(t, s, i, now))))
      .child(h_flex().h(24).flex_none().px(12).items_center().border_t(1).border_color(t.border)
        .text_size(10.5).text_color(t.dim)
        .child(div().truncate().child("click or ↵ resumes in a new tab · ↑↓ move")));
  }
}
