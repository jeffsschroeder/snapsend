#!/bin/bash
# SnapSend installer. Run with:
#   curl -fsSL https://raw.githubusercontent.com/jeffsschroeder/snapsend/main/install.sh | bash
#
# What it does:
#  1. Installs Hammerspoon with Homebrew if it's missing (or tells you where to get it).
#  2. Puts snapsend.lua in ~/.hammerspoon/ (an existing copy is backed up first).
#  3. Adds the SnapSend setup to ~/.hammerspoon/init.lua, unless it's already there.
#     Your existing init.lua is backed up first and nothing in it is removed.
#  4. Starts Hammerspoon and opens the permission settings it needs.
set -euo pipefail

REPO="${SNAPSEND_RAW:-https://raw.githubusercontent.com/jeffsschroeder/snapsend/main}"
HS_DIR="$HOME/.hammerspoon"
STAMP="$(date +%Y%m%d-%H%M%S)"

say() { printf '\n==> %s\n' "$1"; }

[ "$(uname)" = "Darwin" ] || { echo "SnapSend only runs on macOS."; exit 1; }

fetch() {  # fetch <file> <dest>
  if [ -n "${SNAPSEND_LOCAL:-}" ]; then cp "$SNAPSEND_LOCAL/$1" "$2"
  else curl -fsSL "$REPO/$1" -o "$2"; fi
}

# 1. Hammerspoon
if [ -z "${SNAPSEND_SKIP_APP:-}" ]; then
  if [ -d "/Applications/Hammerspoon.app" ] || [ -d "$HOME/Applications/Hammerspoon.app" ]; then
    say "Hammerspoon is already installed."
  elif command -v brew >/dev/null 2>&1; then
    say "Installing Hammerspoon with Homebrew..."
    brew install --cask hammerspoon
  else
    echo "Hammerspoon is needed. Download it from https://www.hammerspoon.org/ ,"
    echo "drag it to Applications, then run this installer again."
    exit 1
  fi
fi

# 2. snapsend.lua
mkdir -p "$HS_DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
fetch snapsend.lua "$TMP/snapsend.lua"
fetch init.example.lua "$TMP/init.example.lua"
grep -q "function M.start" "$TMP/snapsend.lua" || { echo "Download failed (snapsend.lua looks wrong)."; exit 1; }

if [ -e "$HS_DIR/snapsend.lua" ] || [ -L "$HS_DIR/snapsend.lua" ]; then
  if [ -L "$HS_DIR/snapsend.lua" ]; then
    say "~/.hammerspoon/snapsend.lua is a link to your own copy. Leaving it alone."
  elif cmp -s "$TMP/snapsend.lua" "$HS_DIR/snapsend.lua"; then
    say "snapsend.lua is already up to date."
  else
    cp "$HS_DIR/snapsend.lua" "$HS_DIR/snapsend.lua.bak-$STAMP"
    cp "$TMP/snapsend.lua" "$HS_DIR/snapsend.lua"
    say "Updated snapsend.lua (old copy saved as snapsend.lua.bak-$STAMP)."
  fi
else
  cp "$TMP/snapsend.lua" "$HS_DIR/snapsend.lua"
  say "Installed snapsend.lua."
fi

# 3. init.lua
INIT="$HS_DIR/init.lua"
if [ -f "$INIT" ] && grep -q 'require("snapsend")' "$INIT"; then
  say "init.lua already sets up SnapSend. Left unchanged."
else
  if [ -f "$INIT" ]; then
    cp "$INIT" "$INIT.bak-$STAMP"
    say "Backed up your init.lua as init.lua.bak-$STAMP."
    printf '\n\n-- ===== SnapSend (added by installer %s) =====\n' "$STAMP" >> "$INIT"
  fi
  # Skip the example's two "copy this" comment lines, keep the rest as is.
  grep -v -e '^-- Copy this into' -e '^-- put snapsend.lua in' "$TMP/init.example.lua" >> "$INIT"
  say "Added the SnapSend setup to ~/.hammerspoon/init.lua."
fi

# 4. Start Hammerspoon and open permissions
if [ -z "${SNAPSEND_SKIP_APP:-}" ]; then
  say "Starting Hammerspoon..."
  if pgrep -x Hammerspoon >/dev/null; then
    osascript -e 'quit app "Hammerspoon"' >/dev/null 2>&1 || true
    sleep 1
  fi
  open -a Hammerspoon
  open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility" || true
fi

cat <<'EOF'

==> Almost done. Two permissions, once:
    System Settings > Privacy & Security:
      - Accessibility: turn on Hammerspoon (so it can click and paste)
      - Screen & System Audio Recording: turn on Hammerspoon (so it can screenshot)
    Then click the Hammerspoon menu bar icon > Reload Config.

    Shortcuts:  Shift+Cmd+7 Claude   Shift+Cmd+8 Muse
                Shift+Cmd+9 Messages Shift+Cmd+0 Gmail in Chrome
    Change them, or swap Muse for ChatGPT or any app, in ~/.hammerspoon/init.lua.

    Gmail shortcut only: in Chrome, turn on
    View > Developer > Allow JavaScript from Apple Events.
EOF
