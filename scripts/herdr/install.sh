#!/usr/bin/env bash
# install.sh: link the herdr-* scripts into ~/.local/bin (no root, nothing else is touched).
# The config.toml additions and the agent integrations are manual steps: see stuff/herdr.md.
#
# Usage: bash scripts/herdr/install.sh
set -euo pipefail
src=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.local/bin"
for f in "$src"/herdr-*; do
  ln -sfn "$f" "$HOME/.local/bin/$(basename "$f")"
  echo "linked ~/.local/bin/$(basename "$f")"
done
for c in jq fzf gum; do command -v "$c" >/dev/null || echo "⚠ install $c: sudo pacman -S $c"; done
