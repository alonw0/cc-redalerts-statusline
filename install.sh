#!/usr/bin/env bash
# install.sh — Install Oref Status Line for Claude Code
# Works both from a cloned repo and via: curl -fsSL <url>/install.sh | bash
set -e

DEST="$HOME/.claude"
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || pwd)"
BASE_URL="https://raw.githubusercontent.com/alonw0/cc-redalerts-statusline/main"

echo "=== Oref Red Alert Status Line — Installer ==="
echo ""

# fetch <filename> — copy from local repo if present, otherwise download
fetch() {
    local name="$1"
    if [[ -f "$REPO_DIR/$name" ]]; then
        cp "$REPO_DIR/$name" "$DEST/$name"
    else
        curl -fsSL "$BASE_URL/$name" -o "$DEST/$name"
    fi
}

# ── 1. Copy / download files ───────────────────────────────────────────────────
echo "Installing files to $DEST/ ..."
mkdir -p "$DEST"
fetch oref-poller.py
fetch statusline-command.sh
fetch setup-city.sh
fetch cities.json
chmod +x "$DEST/statusline-command.sh" "$DEST/setup-city.sh"
echo "  ✓ oref-poller.py"
echo "  ✓ statusline-command.sh"
echo "  ✓ setup-city.sh"
echo "  ✓ cities.json ($(python3 -c "import json; print(len(json.load(open('$DEST/cities.json'))))" 2>/dev/null || echo "?") areas)"

# ── 2. Patch settings.json ────────────────────────────────────────────────────
echo ""
echo "Patching ~/.claude/settings.json ..."
python3 << 'PYEOF'
import json, os
path = os.path.expanduser('~/.claude/settings.json')
data = {}
if os.path.exists(path):
    with open(path, encoding='utf-8') as f:
        try:
            data = json.load(f)
        except json.JSONDecodeError:
            print("  Warning: settings.json was malformed — starting fresh.")
data.setdefault('statusLine', {})['command'] = 'bash ~/.claude/statusline-command.sh'
with open(path, 'w', encoding='utf-8') as f:
    json.dump(data, f, indent=2, ensure_ascii=False)
print('  ✓ statusLine.command set')
PYEOF

# ── 3. City filter setup ──────────────────────────────────────────────────────
echo ""
echo "=== City / Area Filter Setup ==="
echo "You can filter alerts to your city/area, or show alerts for the entire country."
echo ""
bash "$DEST/setup-city.sh"

# ── 4. macOS notifications ────────────────────────────────────────────────────
echo ""
echo "=== macOS Notifications ==="
echo "Get an instant system notification the moment an alert fires —"
echo "even when the Claude Code status line hasn't refreshed yet."
echo ""
read -rp "Enable macOS notifications? [y/N] " _notify_choice
if [[ "$_notify_choice" =~ ^[Yy]$ ]]; then
    touch "$DEST/oref-notify"
    echo "  ✓ Notifications enabled"
    echo "    To disable later: rm ~/.claude/oref-notify"
else
    rm -f "$DEST/oref-notify"
    echo "  - Notifications disabled"
    echo "    To enable later:  touch ~/.claude/oref-notify"
fi

# ── Done ──────────────────────────────────────────────────────────────────────
echo ""
echo "=============================================="
echo "✓ Oref Status Line installed successfully!"
echo ""
echo "Next steps:"
echo "  • Restart Claude Code to activate the status line."
echo "  • To change your city filter later: bash ~/.claude/setup-city.sh"
echo "  • To disable temporarily:  touch ~/.claude/oref-disabled"
echo "  • To re-enable:            rm ~/.claude/oref-disabled"
echo "  • To uninstall:            curl -fsSL $BASE_URL/uninstall.sh | bash"
echo "=============================================="
