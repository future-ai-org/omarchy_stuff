# 🐑 [Herdr](https://herdr.dev) Stuff

<br>

#### My multi-agent setup for Herdr, the terminal workspace manager for coding agents that ships with Omarchy.

<br>

---

## The idea

<br>

Herdr already knows what an agent is: it detects Claude Code, Codex, Pi, OpenCode and friends inside panes, tracks whether each one is `working`, `blocked`, `done` or `idle`, and exposes all of it through the `herdr` CLI (JSON in, JSON out). So the setup is just a few small shell scripts on top of that CLI, plus some `config.toml`:

| Script | What it does |
| :--- | :--- |
| `herdr-hub` | a gum menu in a popup (`prefix+a`): every other script from one key |
| `herdr-switch` | an fzf attention queue of all agents, blocked first, with a live preview of each screen (`prefix+j`) |
| `herdr-agent [kind]` | an agent beside the focused pane, same directory, split right or down depending on the pane's shape |
| `herdr-review [kind]` | a second opinion on my uncommitted diff, from a different model family (Codex by default) |
| `herdr-tplan "goal"` | a **task planner** beside me turns a rough goal into a crew `task.md` or a fleet `TASKS.txt`, then launches it |
| `herdr-crew "task"` | a new tab with a **planner**, a **builder** and a **reviewer**, looping until the reviewer approves |
| `herdr-council "question"` | every installed agent answers the same question independently, then a **judge** writes one verdict |
| `herdr-fleet "slug: task" …` | one task = one branch = one git worktree = one herdr workspace = one agent |
| `herdr-status` | agent counts for the tab bar: 🙋 blocked · ⚙️ working · ✅ done |

<br>

The scripts live in [scripts/herdr/](../scripts/herdr/), with the task templates in [scripts/herdr/templates/](../scripts/herdr/templates/). Two rules hold everywhere:

- **Agents hand work over in files, not screens.** The crew writes `.crew/<id>/plan.md`, `build-N.md`, `review-N.md`; the council writes `.council/<id>/<agent>.md` and `verdict.md`; tplan writes `.tplan/<id>/task.md` or `TASKS.txt`. Each script creates its folder in the repo on the first run and adds it to `.git/info/exclude`, so they never land in a commit.
- **Approvals stay on.** No `--dangerously-*` flags anywhere. When an agent stops at a permission or a question, Herdr pings me (mako notification + sound) and the script waits for me.

<br>

---

## Install

<br>

```bash
# jq, fzf and gum (Omarchy ships them, this is just in case)
sudo pacman -S --needed jq fzf gum

# link the scripts into ~/.local/bin
bash ~/src/SCIENCE/omarchy/scripts/herdr/install.sh

# official hooks, so herdr gets exact working/blocked/done states instead of guessing from the screen
herdr integration install claude
herdr integration install codex
herdr integration install pi
herdr integration install opencode
herdr integration status
```

Then merge the config below into `~/.config/herdr/config.toml` and reload with `prefix+q` (or `herdr server reload-config`).

<br>

---

## Keys

<br>

My prefix is `alt+space` (the Omarchy tmux-style config uses `ctrl+space`); everything else from that config stays as it is.

| Keys | What |
| :--- | :--- |
| `prefix+a` | the hub: jump, spawn, review, tplan, crew, council, fleet |
| `prefix+j` | jump to an agent (attention queue; `ctrl-p` in the list sends it a prompt) |
| `prefix+alt+c` / `x` / `p` / `o` | Claude Code / Codex / Pi / OpenCode beside me |
| `prefix+alt+r` | review my diff (Codex, beside me) |
| `prefix+alt+1`…`9` | focus agent 1…9 in the sidebar's order |
| `prefix+o` | jump to whatever sent the last notification (herdr default) |
| `prefix+shift+g` | new worktree workspace (herdr default) |

<br>

**The hub** (`prefix+a`, or `herdr-hub` in any herdr pane) is a gum menu in a popup, titled with the folder I'm in; arrows and `enter` pick. Jump, agent beside me and review run right away. Tplan, crew, council and fleet first open an editor for the goal, task or question (`ctrl+d` sends, `esc` cancels), then run in a new `🎼 conductor` pane under the one I was in, and the popup closes so I can watch them work. Crew, council and fleet pre-fill the editor with their template (`task.md`, `question.md`, `TASKS.txt`); sending a template unchanged cancels. Fleet wants one task per line as `slug: what to do`.

<br>

The scripts also work from any herdr pane:

```bash
herdr-tplan "make the blog build faster and add tests for the RSS feed"
TPLAN_AGENT=codex herdr-tplan -f goal.md

herdr-crew "add rate limiting to the /login endpoint, with tests"
CREW_BUILDER=claude CREW_REVIEWER=codex CREW_ROUNDS=2 herdr-crew -f task.md

herdr-council "is our session cache safe under concurrent writes?"
COUNCIL="claude codex" COUNCIL_JUDGE=pi herdr-council -f question.md

herdr-fleet "auth-tests: add tests for the login flow" "api-docs: document the v2 endpoints"
herdr-fleet -f TASKS.txt --watch      # stays and pings me as each agent finishes

# and the raw herdr CLI, for everything else
herdr agent list
herdr agent read review-ab12 --source recent-unwrapped --lines 80
herdr agent prompt build-ab12 "Run the full suite before you say you're done." --wait
```

<br>

---

## ~/.config/herdr/config.toml (additions)

<br>

```toml
# ~/.config/herdr/config.toml — merge into the Omarchy config, keep its [keys] as they are.

[keys]
# Jump between agents by their place in the sidebar
focus_agent = "prefix+alt+1..9"

# The hub: every multi-agent action from one key
[[keys.command]]
key = "prefix+a"
type = "popup"
command = "~/.local/bin/herdr-hub"
description = "Agents: hub"
width = "70%"
height = "60%"

# Attention queue: blocked agents first, live preview of each screen
[[keys.command]]
key = "prefix+j"
type = "popup"
command = "~/.local/bin/herdr-switch"
description = "Agents: jump"
width = "90%"
height = "80%"

# One agent beside me, per kind
[[keys.command]]
key = "prefix+alt+c"
type = "shell"
command = "~/.local/bin/herdr-agent claude"
description = "Agents: Claude Code beside me"

[[keys.command]]
key = "prefix+alt+x"
type = "shell"
command = "~/.local/bin/herdr-agent codex"
description = "Agents: Codex beside me"

[[keys.command]]
key = "prefix+alt+p"
type = "shell"
command = "~/.local/bin/herdr-agent pi"
description = "Agents: Pi beside me"

[[keys.command]]
key = "prefix+alt+o"
type = "shell"
command = "~/.local/bin/herdr-agent opencode"
description = "Agents: OpenCode beside me"

[[keys.command]]
key = "prefix+alt+r"
type = "shell"
command = "~/.local/bin/herdr-review codex"
description = "Agents: review my diff"

[ui]
# Sidebar as an attention queue: whoever needs me floats to the top
agent_panel_sort = "priority"
status_indicators = "symbols"
show_agent_labels_on_pane_borders = true

# zoom flag · agent counts · hostname (replaces the Omarchy line)
tab_bar_right = [
  { type = "zoom" },
  { type = "command", command = "~/.local/bin/herdr-status", interval_seconds = 3, timeout_seconds = 2 },
  { type = "hostname" },
]
tab_bar_right_separator = "  "

[ui.sidebar.agents]
rows = [["state_icon", "agent", "workspace"], ["terminal_title_stripped"]]

# Background agents notify through mako, like everything else on Omarchy
[ui.toast]
delivery = "system"
delay_seconds = 1

[ui.sound]
enabled = true

[session]
# Bring Claude Code / Codex conversations back after a server restart (needs the integrations)
resume_agents_on_restore = true

[worktrees]
directory = "~/.herdr/worktrees"
```

<br>

---

## How the crew works

<br>

```
┌──────────────┬──────────────┐
│              │ builder      │      1. planner   reads task.md         → writes plan.md   (no code edits)
│ planner      ├──────────────┤      2. builder   implements plan.md    → writes build-N.md (no commit)
│              │ reviewer     │      3. reviewer  reads the git diff    → writes review-N.md
└──────────────┴──────────────┘         VERDICT: APPROVE → done, the diff is mine to commit
                                        VERDICT: CHANGES → back to 2 with the review (3 rounds max)
```

The script is the conductor: from the hub it gets its own pane (`🎼 conductor`) under the one I was in, so I can watch the log while the three agents work in their tab. Every step is `herdr agent prompt <name> "…" --wait`, then a check that the file it asked for exists and isn't empty, so an agent that "finishes" without writing it stops the crew instead of handing the next one nothing.

- **The planner** may explore the whole repo but may only write `plan.md`: the goal, the files to change, numbered steps, the exact commands to verify, and the risks. The builder follows it literally, so the plan is where the thinking goes.
- **The builder** never commits; **the reviewer** never edits code, and style nits alone are no reason to block. When the crew approves, the diff sits uncommitted in my tree.
- After three rounds without approval it pings me and hands over the last review. The roles are env vars: `CREW_PLANNER`, `CREW_BUILDER`, `CREW_REVIEWER`, `CREW_ROUNDS`.
- The first time an agent starts in a new repo it often stops at a trust or login dialog; `herdr agent start` fails with `agent_not_ready`, so the script pings me and waits until I answer it.

<br>

---

## How the council works

<br>

Every member gets its own column and answers at once (each `turn` runs in the background, `wait` collects them). Members may read files and run read-only commands, but not change anything, and each is told the others are answering too and it won't see them, so the answers stay independent. Each answer ends with what would change the agent's mind. Then the judge checks the claims that matter against the code and writes `verdict.md`: the best answer, where the agents agree, where they disagree and who is right, and what all of them missed. By default the council is every installed agent (up to four) with Claude as the judge.

<br>

---

## Planning tasks (tplan)

<br>

Most of the work is picking the right shape for a task:

| The task | Pattern |
| :--- | :--- |
| a rough goal I haven't split yet | **tplan**, which picks crew or fleet |
| one change that has to be right | **crew** |
| a question: a design choice, a bug hunt, "why is this slow" | **council** |
| many small changes that don't touch the same files | **fleet** |
| a diff I already wrote | **review** |

<br>

`herdr-tplan` puts a planner (Claude, or `TPLAN_AGENT`) beside me. It reads `.tplan/<id>/goal.md` and the code, may write nothing outside `.tplan/<id>/`, and writes exactly one of:

- `task.md`, from [templates/task.md](../scripts/herdr/templates/task.md) (task, context with the real file paths, done when), when it is one change or the parts depend on each other;
- `TASKS.txt`, from [templates/TASKS.txt](../scripts/herdr/templates/TASKS.txt), when it splits into 2 to 8 independent tasks: one self-contained `slug: what to do` per line (each fleet agent sees only its line), no two touching the same file.

Then it pings me, shows the file and asks: 🚀 launch (`herdr-crew -f task.md`, or `herdr-fleet -f TASKS.txt --watch`), ✏️ edit it first in `$EDITOR`, or 🛑 stop here (the planner stays open for questions).

In a fleet, the slug becomes the branch (`agent/<slug>`), the workspace label and the agent's name. Each agent works only in its worktree, runs the tests, commits on its branch and replies with three lines: what changed, how it was verified, what is left. Worktrees keep the agents apart while they work, not when I merge, which is why the tasks must touch different files.

<br>

---

## An agent for the Herdr app

<br>

The scripts above drive the herdr TUI. The Herdr desktop app (`herdr-app`) is a different thing: it redraws its whole window from files in `~/.config/herdr-app/`, and on every start it writes an `AGENTS.md` there that explains all of them, and tells any agent to read `AGENTS.local.md` too. So my rules for changing the window live in that local file, and every agent gets the same ones; the repos don't carry that 95 KB guide around:

| File | What it does |
| :--- | :--- |
| `~/.config/herdr-app/AGENTS.local.md` | the shared rules: my setup, how to change things safely, taste and ideas, and a log every agent appends to. Herdr never overwrites it |
| `~/.codex/AGENTS.md`, `~/.config/opencode/AGENTS.md`, `~/.pi/agent/AGENTS.md` | one line pointing each agent to `~/.config/herdr-app` when I ask for a change to the window |

<br>

---

## Usage strip and session history (herdr-app mods)

<br>

Two mods for the app, in [`herdr-app/mods/`](../herdr-app/mods). Both read local files only (no network, never `auth.json` or credentials) through a small `scan.py` with a cache in `~/.cache/`:

| Mod | What it does |
| :--- | :--- |
| [`usage-strip`](../herdr-app/mods/usage-strip) | a 24px bar at the bottom of the window. **Claude**: tokens in the current 5h block (estimated, marked `~`, with its end time), today and 7d, from `~/.claude/projects/**/*.jsonl`; Claude Code keeps no quota % locally. **Codex**: the last rate-limit reading the server logged in `~/.codex/sessions` (% used, reset, how old it is, plan), plus today and 7d. Refreshes every 60s, click to refresh |
| [`session-history`](../herdr-app/mods/session-history) | the **History** button beside **Files** and **Changes** in the main-sessions tab row opens a right panel of past Claude Code and Codex sessions, newest first, with title, folder, branch and age. Search or filter by All/Claude/Codex; click a result or press `enter` to resume it in a new tab in its folder (`claude --resume <id>` / `codex --no-daemon resume <id>`). Running Claude sessions are marked and not resumed twice |

<br>

To install, copy the two folders into `~/.config/herdr-app/mods/`, check them, and add the blocks to a clone of the `main` layout (never to `main` itself):

```bash
cp -r herdr-app/mods/usage-strip herdr-app/mods/session-history ~/.config/herdr-app/mods/
herdr-app check ~/.config/herdr-app/mods/usage-strip
herdr-app check ~/.config/herdr-app/mods/session-history
herdr-app do layout.clone '{"name":"main","as":"main-sessions"}'
```

```json
// in the work column, replacing the empty 8px "work-bottom" spacer
{ "id": "usage", "type": "block", "content": { "mod": "usage-strip" }, "size": { "px": 24 } }

// last child of the "sheet" row, right of the terminals
{ "id": "history", "type": "block", "content": { "mod": "session-history" },
  "size": { "px": 360 }, "min": 260, "max": 640, "hidden": true }
```

```json
// ~/.config/herdr-app/keys.json, under "global"
"ctrl-shift-h": "layout.toggle:history"
```

<br>

---

## Notes

<br>

- Scripts refuse to run outside herdr (`HERDR_ENV` / `HERDR_SOCKET_PATH`), same rule as `herdr --skill`.
- Check field names on a new version with `herdr api schema --json` before trusting the `jq` paths.

<br>
