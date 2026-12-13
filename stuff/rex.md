# 🦖 [Rex](https://www.superlogical.com/rex) Stuff

<br>

#### My config for Rex, Superlogical's terminal + multiplexer, with the server running on this Omarchy box and the agents living in it.

<br>

---

## Install

<br>

The Linux build is server-only for now: connect from Rex on a Mac, iPhone, iPad or Windows, or drive it with the `rex` CLI. The server reads the config, so it lives here.

```bash
# the package (on Omarchy the script skips the full system upgrade; read it first)
curl -fsSL https://pkgs.superlogical.com/rex/install.sh | sh

# a personal server that starts at boot and keeps running after logout (no sudo)
rex server install
rex server status

# teach the agents on this machine about Rex (skill + session-start hook)
rex skill setup --dry-run
rex skill setup
```

From the Mac / iPad: **Add Remote Host…** → `ssh://me@spaceship`. From any machine with the CLI: `rex -S ssh://me@spaceship ls`.

<br>

---

## Keys

<br>

| Keys | What |
| :--- | :--- |
| `ctrl+b c` / `n` / `p` / `1`…`9` | new tab / next / previous / go to tab |
| `ctrl+b v` / `s` | split right / split down |
| `ctrl+b h j k l` | focus pane (with `shift`: move pane) |
| `ctrl+b z` / `x` / `f` | zoom / close / float pane |
| `ctrl+b w` | switch session |
| `ctrl+b shift+p` / `i` | command palette / key hints |
| `ctrl+b r`, then `hjkl` / `HJKL` / `b` | resize mode: small steps / big steps / balance (`Escape` or `Enter` leaves) |
| `ctrl+b a`, then one key | agents: `c` Claude Code, `x` Codex, `o` OpenCode beside me, `p` Claude/Codex pair, `w` worktree + agent, `f` fleet, `t` tests below, `m` journal + btop |
| `cmd+d` / `cmd+shift+d` | split right / down (Mac, iPad) |

<br>

The actions also work from the shell:

```bash
rex do agent.worktree task=fix-login-redirect agent=codex
rex do agent.fleet tasks=auth-tests,api-docs,flaky-ci
rex do dev.tests cmd="pytest -x"

rex capture -b auth-tests | tail -40       # read an agent's screen
rex send -b auth-tests --submit "Run the full suite before you say you're done."
rex wait tests; echo $?                    # exit status of the test pane
```

<br>

---

## ~/.config/rex/init.lua

<br>

```lua
-- ~/.config/rex/init.lua
--
-- Rex config for an Omarchy box that runs the Rex server and a small fleet of coding agents.
-- The *server* reads this file ($XDG_CONFIG_HOME/rex/init.lua, else ~/.config/rex/init.lua,
-- or whatever REX_CONFIG points to in the server's environment). Rex doesn't watch it:
--
--   rex config check     # load without applying: counts bindings/actions/settings, shows errors
--   rex config reload    # apply (run it on the server's machine)
--   rex keymap           # the merged keymap as the running server sees it
--   rex actions          # the custom actions it loaded
--
-- Load-time code only *defines* things (bindings, actions, settings). Anything that touches a live
-- session happens inside an action's run(), or in a separate script started with `rex do`.

------------------------------------------------------------------------------------------------
-- 0. Helpers
------------------------------------------------------------------------------------------------

local SHELL = "com.superlogical.terminal.shell"

-- The agents I actually run. name -> argv
local AGENTS = {
  claude   = { "claude" },
  codex    = { "codex" },
  pi       = { "pi" },
  opencode = { "opencode" },
}

-- Single-quote a string for sh.
local function quote(s)
  return "'" .. (tostring(s):gsub("'", "'\\''")) .. "'"
end

-- A terminal block that runs one shell line.
local function sh(line)
  return rex.layout.block{ flavor = SHELL, options = { command = { "sh", "-c", line } } }
end

-- Append the items of b to a copy of a.
local function concat(a, b)
  local out = {}
  for _, v in ipairs(a) do out[#out + 1] = v end
  for _, v in ipairs(b) do out[#out + 1] = v end
  return out
end

-- Run argv on the session's host, in the focused terminal's directory. Fails the action loudly.
local function on_host(ctx, argv, timeout)
  local r, err = rex.exec.session(argv, { block = ctx.block_id, timeout = timeout or 30 })
  if not r then error(argv[1] .. ": " .. tostring(err), 0) end
  if not r.ok then error(argv[1] .. " failed: " .. (r.output or ""), 0) end
  return ((r.output or ""):gsub("%s+$", ""))
end

-- Working directory of the focused terminal (nil if there is none).
local function here(ctx)
  if not ctx.block_id then return nil end
  local ok, dir = pcall(on_host, ctx, { "pwd" }, 5)
  if ok and dir ~= "" then return dir end
end

-- Actions get their args as a table; rex.ui.input asks for one when it is missing.
local function ask(value, title, placeholder)
  if value and value ~= "" then return value end
  local answer = rex.ui.input{ title = title, placeholder = placeholder }
  if type(answer) == "table" then answer = answer.value end
  if not answer or answer == "" then error("cancelled", 0) end
  return answer
end

local function agent_argv(name)
  return AGENTS[name or "claude"] or error("unknown agent: " .. tostring(name), 0)
end

------------------------------------------------------------------------------------------------
-- 1. Keys: a tmux-style prefix, so muscle memory from ~/.tmux.conf carries over
------------------------------------------------------------------------------------------------

local P = "ctrl+b>"

rex.bind(P .. "c", "client.tab.new")
rex.bind(P .. "n", "client.tab.next")
rex.bind(P .. "p", "client.tab.previous")
rex.bind(P .. "w", "session.switch")
rex.bind(P .. "shift+p", "client.palette.toggle")
rex.bind(P .. "i", "client.key_hints.show")

rex.bind(P .. "v", "pane.split", { direction = "right" }) -- side by side (tmux: |)
rex.bind(P .. "s", "pane.split", { direction = "down" })  -- stacked      (tmux: -)
rex.bind(P .. "z", "pane.zoom")
rex.bind(P .. "x", "pane.close")
rex.bind(P .. "f", "pane.float")

for key, dir in pairs{ h = "left", j = "down", k = "up", l = "right" } do
  rex.bind(P .. key, "pane.focus", { direction = dir })
  rex.bind(P .. "shift+" .. key, "pane.move", { direction = dir })
end

for i = 1, 9 do
  rex.bind(P .. i, "client.tab.goto", { index = i })
end

-- A couple of one-chord shortcuts for the Mac / iPad client.
rex.bind("cmd+d", "pane.split", { direction = "right" })
rex.bind("cmd+shift+d", "pane.split", { direction = "down" })

------------------------------------------------------------------------------------------------
-- 2. Modes
------------------------------------------------------------------------------------------------

-- resize: ctrl+b r, then hjkl (small steps) or HJKL (big steps); Escape or Enter leaves.
rex.bind(P .. "r", "client.mode.enter", { name = "resize" })
for key, dir in pairs{ h = "left", j = "down", k = "up", l = "right" } do
  rex.bind("resize/" .. key, "pane.resize", { direction = dir, amount = 5 })
  rex.bind("resize/shift+" .. key, "pane.resize", { direction = dir, amount = 15 })
end
rex.bind("resize/b", "pane.balance")
rex.bind("resize/z", "pane.zoom")
rex.bind("resize/enter", "client.mode.exit")
rex.mode("resize", { exclusive = true }) -- keys the mode doesn't bind do nothing while inside it

-- agents: ctrl+b a, then ONE key. `once` drops back out after a single shortcut.
rex.bind(P .. "a", "client.mode.enter", { name = "agents", once = true })
rex.bind("agents/c", "agent.split", { agent = "claude" })
rex.bind("agents/x", "agent.split", { agent = "codex" })
rex.bind("agents/o", "agent.split", { agent = "opencode" })
rex.bind("agents/p", "agent.pair")
rex.bind("agents/w", "agent.worktree")
rex.bind("agents/f", "agent.fleet")
rex.bind("agents/t", "dev.tests")
rex.bind("agents/m", "omarchy.monitor")
rex.mode("agents", { exclusive = true })

------------------------------------------------------------------------------------------------
-- 3. Custom actions (command palette, the agents mode above, or `rex do <name> key=value`)
------------------------------------------------------------------------------------------------

-- An agent in a split beside the focused pane, in the same directory, with a label that
-- scripts and other agents can target (`rex capture -b claude`, `rex send -b claude ...`).
rex.action{
  name = "agent.split",
  title = "Agent: open beside me",
  description = "Start a coding agent in a split, in the focused terminal's directory",
  category = "Agents",
  keywords = { "claude", "codex", "opencode", "pi", "split" },
  args = { agent = "string?", label = "string?" },
  run = function(ctx, args)
    local name = args.agent or "claude"
    local argv = { "rex", "split", "-s", ctx.session_id, "-b", ctx.block_id,
                   "--label", args.label or name }
    local dir = here(ctx)
    if dir then argv = concat(argv, { "-c", dir }) end
    on_host(ctx, concat(concat(argv, { "--" }), agent_argv(name)))
    return { agent = name, dir = dir }
  end,
}

-- Two different agents on the same problem, side by side: useful for comparing plans.
rex.action{
  name = "agent.pair",
  title = "Agent: Claude Code | Codex pair",
  description = "New window with Claude Code on the left and Codex on the right, same directory",
  category = "Agents",
  args = { dir = "string?", ratio = "number?" },
  run = function(ctx, args)
    local dir = args.dir or here(ctx)
    local cd = dir and ("cd " .. quote(dir) .. " && exec ") or "cd && exec "
    local w, err = rex.session.new_window{
      layout = rex.layout.horizontal(args.ratio or 0.5, sh(cd .. "claude"), sh(cd .. "codex")),
    }
    if not w then error(tostring(err), 0) end
    return { window_id = w.window_id }
  end,
}

-- The core multi-agent move: one task = one branch = one worktree = one labeled agent window.
rex.action{
  name = "agent.worktree",
  title = "Agent: new worktree + agent",
  description = "git worktree add -b agent/<task> next to the repo, then start an agent in it",
  category = "Agents",
  keywords = { "worktree", "branch", "parallel" },
  args = { task = "string?", agent = "string?", base = "string?" },
  run = function(ctx, args)
    local task = ask(args.task, "Task (becomes branch agent/<task>)", "fix-login-redirect")
    if not task:match("^[%w][%w%-_]*$") then error("task must be letters, digits, - or _", 0) end

    local root = on_host(ctx, { "git", "rev-parse", "--show-toplevel" })
    local tree = root .. "-" .. task
    local add = { "git", "-C", root, "worktree", "add", "-b", "agent/" .. task, tree }
    if args.base then add[#add + 1] = args.base end
    on_host(ctx, add, 120)

    local name = args.agent or "claude"
    on_host(ctx, concat({ "rex", "run", "-s", ctx.session_id, "--label", task, "-c", tree, "--" },
                        agent_argv(name)))
    return { task = task, branch = "agent/" .. task, worktree = tree, agent = name }
  end,
}

-- Several of the above at once: `rex do agent.fleet tasks=auth-tests,api-docs,flaky-ci`
rex.action{
  name = "agent.fleet",
  title = "Agent: fleet (one worktree per task)",
  description = "Comma-separated tasks; each gets its own branch, worktree and agent window",
  category = "Agents",
  args = { tasks = "string?", agent = "string?" },
  run = function(ctx, args)
    local list = ask(args.tasks, "Tasks, comma-separated", "auth-tests, api-docs, flaky-ci")
    local started = {}
    for task in list:gmatch("[^,%s]+") do
      started[#started + 1] = rex.invoke("agent.worktree", { task = task, agent = args.agent })
    end
    return { started = started }
  end,
}

-- Tests in a labeled split below, so I (or an agent) can `rex wait tests` and `rex capture -b tests`.
rex.action{
  name = "dev.tests",
  title = "Dev: run tests below",
  description = "Run the test command in a split labeled 'tests'",
  category = "Dev",
  args = { cmd = "string?" },
  run = function(ctx, args)
    local argv = { "rex", "run", "-s", ctx.session_id, "-b", ctx.block_id,
                   "--label", "tests", "--split=below", "--keep-open" }
    local dir = here(ctx)
    if dir then argv = concat(argv, { "-c", dir }) end
    on_host(ctx, concat(argv, { "--", "sh", "-c", args.cmd or "make test" }))
    return { label = "tests" }
  end,
}

-- The Omarchy box itself: warnings from the journal next to btop.
rex.action{
  name = "omarchy.monitor",
  title = "Omarchy: journal + btop",
  description = "New window: journalctl warnings (left) and btop (right)",
  category = "Omarchy",
  run = function(ctx, args)
    local w, err = rex.session.new_window{
      layout = rex.layout.horizontal(0.6,
        sh("journalctl -f -p warning --no-hostname -o short-iso"),
        sh("exec btop")),
    }
    if not w then error(tostring(err), 0) end
    return { window_id = w.window_id }
  end,
}

------------------------------------------------------------------------------------------------
-- 4. Resume rules: what Rex may restart on its own after a crash, reboot or server upgrade
------------------------------------------------------------------------------------------------

-- Built-in rules already trust claude, codex, copilot, crush, gemini, opencode and pi.
-- Tighten them: only resume agents that were working inside my code folders...
local CODE = { "~/src", "~/Projects", "~/Work" }
rex.set("resume.trust.claude.dir", CODE)
rex.set("resume.trust.codex.dir", CODE)

-- ...and never bring an agent back with its guard rails off: the flag is dropped on resume.
rex.set("resume.trust.claude.flags.--dangerously-skip-permissions", "drop")
rex.set("resume.trust.codex.flags.--dangerously-bypass-approvals-and-sandbox", "drop")

-- ssh doesn't report a resume command, so let Rex detect `ssh <host>` (and nothing more).
rex.set("resume.trust.ssh", {
  command = { "ssh", rex.match.any },
  detect = true,
})

-- Neovim sessions, but only session files from one directory (needs Neovim to report its
-- session command to Rex; see the Resume Rules docs).
rex.set("resume.trust.nvim", {
  command = { "nvim", "-S", rex.match.under("~/.local/state/nvim/sessions") },
})
```

Check and apply after every edit (Rex doesn't watch the file):

```bash
rex config check
rex config reload
rex keymap
rex actions
```

<br>

---

## ~/.config/rex/scripts/agents-watch.lua

<br>

Desktop notifications (mako) when an agent is blocked on me, done or errored, and a red label on any terminal whose command exits non-zero.

```lua
-- ~/.config/rex/scripts/agents-watch.lua
--
-- Desktop notifications (mako, on Omarchy) when an agent is blocked on me, finishes or errors,
-- and a red label on any terminal whose command exits non-zero.
--
--   rex do ~/.config/rex/scripts/agents-watch.lua --all
--
-- Event handlers can't live in init.lua (Rex ignores rex.on there), so this runs as its own
-- long-lived script. Check the exact payloads on your version with `rex events --all --json`.

local function notify(title, body, urgency)
  rex.exec({ "notify-send", "-a", "Rex", "-u", urgency or "normal", title, body or "" })
end

local function where(ctx)
  return (ctx.session_id or "?") .. (ctx.block_id and (" · " .. ctx.block_id) or "")
end

-- Programs that speak the Program Status Protocol (OSC 7501) report working/blocked/done/error.
rex.on("terminal.program_status_changed", function(ctx, ev)
  local state = ev.state
  if state == "blocked" then
    notify("🙋 An agent needs you", where(ctx), "critical")
  elseif state == "error" then
    notify("💥 An agent hit an error", where(ctx), "critical")
  elseif state == "done" then
    notify("✅ An agent is done", where(ctx))
  end
end)

rex.on("terminal.child_exited", function(ctx, ev)
  if ctx.block_id and ev.exit_code and ev.exit_code ~= 0 then
    rex.session.set_block_label{ block_id = ctx.block_id, label = "❌ exit " .. ev.exit_code }
    notify("Command failed (exit " .. ev.exit_code .. ")", where(ctx))
  end
end)

rex.on("terminal.bell", function(ctx)
  notify("🔔 Bell", where(ctx), "low")
end)
```

Keep it running with a systemd user unit:

```ini
# ~/.config/systemd/user/rex-agents-watch.service
[Unit]
Description=Rex: notify when agents need me
After=graphical-session.target

[Service]
ExecStart=/usr/bin/env rex do %h/.config/rex/scripts/agents-watch.lua --all
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
```

```bash
systemctl --user daemon-reload
systemctl --user enable --now rex-agents-watch
```

<br>

---

## Notes

<br>

- **Resume rules are a security boundary**: Rex runs these commands for you after a crash or reboot. Claude Code and Codex only resume inside `~/src`, `~/Projects` and `~/Work`, and never with their permission checks disabled. Run `rex config check` to see the active rules.
- Payload field names for events can change between versions: check them with `rex events --all --json`.
- If something doesn't resume, `rex block call -b <block> program_resume_records` says why (`no_rule`, `flag_not_listed`, …).

<br>

---

## Docs

<br>

- [Configuration file](https://www.superlogical.com/rex/docs/customize/config) · [Key sequences](https://www.superlogical.com/rex/docs/customize/key-sequences) · [Key modes](https://www.superlogical.com/rex/docs/customize/key-modes) · [Custom actions](https://www.superlogical.com/rex/docs/customize/actions) · [Resume rules](https://www.superlogical.com/rex/docs/customize/resume-rules)
- [CLI reference](https://www.superlogical.com/rex/docs/reference/cli) · [Lua reference](https://www.superlogical.com/rex/docs/reference/lua) · [Lua events](https://www.superlogical.com/rex/docs/automate/lua-events) · [Agents](https://www.superlogical.com/rex/docs/automate/agent-skill)
- [Installing on Linux](https://www.superlogical.com/rex/docs/linux/installation) · [Remote access](https://www.superlogical.com/rex/docs/linux/remote-access) · [Privacy & telemetry](https://www.superlogical.com/rex/docs/security/privacy)
