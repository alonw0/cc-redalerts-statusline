#!/usr/bin/env bash
# uninstall.sh — Remove Oref Status Line from Claude Code
set -e

DEST="$HOME/.claude"

echo "=== Oref Red Alert Status Line — Uninstaller ==="
echo ""

# ── 1. Remove installed files ─────────────────────────────────────────────────
echo "Removing files from $DEST/ ..."
for f in oref-poller.py statusline-command.sh setup-city.sh cities.json; do
    if [[ -f "$DEST/$f" ]]; then
        rm "$DEST/$f"
        echo "  ✓ Removed $f"
    else
        echo "  - $f (not found, skipping)"
    fi
done

# ── 2. Remove statusLine key from settings.json ───────────────────────────────
echo ""
echo "Patching ~/.claude/settings.json ..."
python3 << 'PYEOF'
import json, os
path = os.path.expanduser('~/.claude/settings.json')
if not os.path.exists(path):
    print('  - settings.json not found, skipping.')
else:
    with open(path, encoding='utf-8') as f:
        try:
            data = json.load(f)
        except json.JSONDecodeError:
            print('  Warning: settings.json is malformed, skipping.')
            exit()
    removed = False
    if 'statusLine' in data:
        del data['statusLine']
        removed = True
    with open(path, 'w', encoding='utf-8') as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
    if removed:
        print('  ✓ statusLine key removed from settings.json')
    else:
        print('  - statusLine key was not present in settings.json')
PYEOF

# ── 3. Stop the poller daemon if running ──────────────────────────────────────
PID_FILE="/tmp/oref-poller.pid"
if [[ -f "$PID_FILE" ]]; then
    pid=$(cat "$PID_FILE" 2>/dev/null || true)
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null && echo "  ✓ Stopped oref-poller daemon (PID $pid)"
    fi
    rm -f "$PID_FILE"
fi
rm -f /tmp/oref-alerts-cache.json

echo ""
echo "Note: ~/.claude/oref-city and ~/.claude/oref-disabled were NOT removed"
echo "      (kept in case you reinstall later)."
echo ""
echo "✓ Oref Status Line uninstalled. Restart Claude Code to complete removal."
