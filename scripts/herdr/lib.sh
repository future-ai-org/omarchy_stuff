# shellcheck shell=bash
# lib.sh: shared helpers for the herdr-* scripts. Sourced, never run.
#
# Every script works from two places:
#   - a normal herdr pane (HERDR_ENV=1, HERDR_PANE_ID is the calling pane)
#   - a [[keys.command]] popup (HERDR_ACTIVE_PANE_ID / HERDR_ACTIVE_PANE_CWD point at the pane under it)

set -euo pipefail

die()  { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }
say()  { printf '\033[35m▸\033[0m %s\n' "$*" >&2; }
ok()   { printf '\033[32m✓\033[0m %s\n' "$*" >&2; }

need() { for c in "$@"; do command -v "$c" >/dev/null || die "missing: $c"; done; }
need herdr jq

# Refuse to drive a herdr session from outside it (same rule as `herdr --skill`).
if [[ "${HERDR_ENV:-}" != 1 && -z "${HERDR_SOCKET_PATH:-}" ]]; then
  die "not inside herdr: run me from a herdr pane or a herdr key binding"
fi

# The pane we act next to, and its directory.
ANCHOR="${HERDR_ACTIVE_PANE_ID:-${HERDR_PANE_ID:-}}"
HERE="${HERDR_ACTIVE_PANE_CWD:-$PWD}"

# Agent kinds I actually have installed, in order of preference.
installed_kinds() {
  local k
  for k in claude codex pi opencode gemini copilot; do
    command -v "$k" >/dev/null && printf '%s\n' "$k"
  done
  return 0
}

# Short random id, so names from two runs never collide (agent names: [a-z][a-z0-9_-]{0,31}).
short_id() { printf '%04x' "$(( (RANDOM << 15 | RANDOM) % 65536 ))"; }

# Turn free text into a branch/agent-safe slug.
slugify() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/^-*//; s/-*$//' | cut -c1-24
}

# herdr returns JSON on stdout; errors are JSON on stderr with exit 1.
h() { herdr "$@"; }

# split <pane> <right|down> <cwd> -> prints the new pane id
split() {
  h pane split "$1" --direction "$2" --cwd "$3" --no-focus | jq -r '.result.pane.pane_id'
}

# new_tab <label> <cwd> -> prints the root pane id of a new, focused tab
new_tab() {
  h tab create --cwd "$2" --label "$1" --focus | jq -r '.result.root_pane.pane_id'
}

# start <name> <kind> <pane> [agent args...]: start an agent and wait until it takes input
start() {
  local name=$1 kind=$2 pane=$3; shift 3
  say "starting $kind as '$name' in $pane"
  if ! h agent start "$name" --kind "$kind" --pane "$pane" --timeout 60000 -- "$@" >/dev/null; then
    # agent_not_ready: usually a trust/login dialog on first run. Hand it to me and wait.
    h notification show "🙋 $name needs you to start" --body "answer its startup dialog" --sound request >/dev/null || true
    h agent wait "$name" --until idle --until done >/dev/null
  fi
}

# turn <name> <prompt>: one full agent turn. If the agent stops at an approval or question,
# ping me and keep waiting until it is idle/done again, then return.
turn() {
  local name=$1 prompt=$2 status
  h agent prompt "$name" "$prompt" --wait --timeout "${TURN_TIMEOUT_MS:-2700000}" >/dev/null || true
  while :; do
    status=$(h agent get "$name" | jq -r '.result.agent.agent_status')
    case $status in
      idle|done) return 0 ;;
      blocked)
        h notification show "🙋 $name is waiting for you" --body "approval or question in its pane" --sound request >/dev/null || true
        h agent wait "$name" --until idle --until done --until working >/dev/null || true ;;
      *) h agent wait "$name" >/dev/null || true ;;
    esac
  done
}

# Keep the handoff folder out of git without touching tracked files.
ignore_locally() {
  local dir=$1 exclude
  exclude=$(git -C "$HERE" rev-parse --git-path info/exclude 2>/dev/null) || return 0
  [[ $exclude = /* ]] || exclude="$HERE/$exclude"
  grep -qxF "$dir/" "$exclude" 2>/dev/null || printf '%s/\n' "$dir" >>"$exclude"
}

notify() { h notification show "$1" --body "${2:-}" --sound "${3:-done}" >/dev/null || true; }
