#!/usr/bin/env bash
# setup-city.sh — Interactive city/area picker for Oref Status Line
# Run anytime to change your city filter: bash ~/.claude/setup-city.sh

CITIES_FILE="$HOME/.claude/cities.json"
CITY_OUT="$HOME/.claude/oref-city"

if [[ ! -f "$CITIES_FILE" ]]; then
    echo "Error: $CITIES_FILE not found." >&2
    echo "Please re-run install.sh to restore it." >&2
    exit 1
fi

if ! command -v python3 &>/dev/null; then
    echo "Error: python3 is required." >&2
    exit 1
fi

# Build the choices list (ALL CITIES first, then each city as "Hebrew | English")
choices=$(python3 -c "
import json, sys
data = json.load(open('$CITIES_FILE', encoding='utf-8'))
print('ALL CITIES (no filter) | Show alerts for the entire country')
for c in data:
    print(c['he'] + ' | ' + c['en'])
")

if command -v fzf &>/dev/null; then
    # fzf path: fuzzy search with bilingual display
    selected=$(echo "$choices" | fzf \
        --prompt="Select your city / בחר עיר: " \
        --height=40% \
        --layout=reverse \
        --border \
        --info=inline \
        --no-sort)
else
    # Fallback: bash select menu
    echo ""
    echo "fzf not found — using numbered menu (type number and press Enter)."
    echo "Tip: install fzf for fuzzy search: brew install fzf"
    echo ""

    # Convert choices to array
    mapfile -t menu_items <<< "$choices"

    PS3=$'\nEnter number (or q to quit): '
    select item in "${menu_items[@]}"; do
        if [[ "$REPLY" == "q" ]]; then
            echo "Cancelled."
            exit 0
        fi
        if [[ -n "$item" ]]; then
            selected="$item"
            break
        fi
        echo "Invalid selection. Try again."
    done
fi

# Handle cancellation (fzf exits with non-zero if user pressed Escape/Ctrl-C)
if [[ -z "$selected" ]]; then
    echo "No selection made. City filter unchanged."
    exit 0
fi

# Extract Hebrew name (left of ' | ')
hebrew_name="${selected%% | *}"

if [[ "$hebrew_name" == "ALL CITIES (no filter)" ]]; then
    rm -f "$CITY_OUT"
    echo ""
    echo "✓ City filter removed — alerts for the entire country."
else
    printf '%s' "$hebrew_name" > "$CITY_OUT"
    english_name="${selected#* | }"
    echo ""
    echo "✓ City filter set to: $hebrew_name ($english_name)"
    echo "  Saved to: $CITY_OUT"
fi

echo ""
echo "The status line will apply the new filter immediately."
