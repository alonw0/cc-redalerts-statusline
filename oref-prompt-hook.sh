#!/usr/bin/env bash
# oref-prompt-hook.sh — UserPromptSubmit hook: blocks prompts during active TZEVA ADOM
# Claude Code hook: silent exit 0 = allow; print {"decision":"block","reason":"..."} = block

CACHE_FILE="/tmp/oref-alerts-cache.json"
CITY_FILTER_FILE="$HOME/.claude/oref-city"
STALE_THRESHOLD=30

# ── Read hook JSON from stdin ──────────────────────────────────────────────────
hook_json=$(cat)

# ── Extract prompt field ───────────────────────────────────────────────────────
prompt=$(echo "$hook_json" | python3 -c "
import sys, json
try:
    d = json.load(sys.stdin)
    print(d.get('prompt', '').strip())
except Exception:
    pass
" 2>/dev/null)

# ── Allow --oref bypass ────────────────────────────────────────────────────────
if [[ "$prompt" == "--oref"* ]]; then
    exit 0
fi

# ── Cache existence and staleness checks ──────────────────────────────────────
if [[ ! -f "$CACHE_FILE" ]]; then
    exit 0
fi

now=$(date +%s)
cache_mtime=$(stat -f %m "$CACHE_FILE" 2>/dev/null || stat -c %Y "$CACHE_FILE" 2>/dev/null)
age=$(( now - cache_mtime ))
if (( age > STALE_THRESHOLD )); then
    exit 0
fi

# ── Load city filter ───────────────────────────────────────────────────────────
city_filter=""
[[ -f "$CITY_FILTER_FILE" ]] && city_filter=$(tr -d '\n\r' < "$CITY_FILTER_FILE")

# ── Classify alert; print block JSON if active ────────────────────────────────
OREF_CITY_FILTER="$city_filter" python3 -c "
import sys, json, os

try:
    with open('$CACHE_FILE', encoding='utf-8') as f:
        d = json.load(f)

    city_filter = os.environ.get('OREF_CITY_FILTER', '').strip().lower()
    all_cities = d.get('cities', [])
    if city_filter:
        matched = [c for c in all_cities if city_filter in c.lower()]
    else:
        matched = all_cities

    if not d.get('active') or not matched:
        sys.exit(0)

    title = d.get('title', '').lower()
    safe_phrases = ['\u05e0\u05d9\u05ea\u05df \u05dc\u05e6\u05d0\u05ea', 'can exit',
                    '\u05d4\u05d0\u05d9\u05e8\u05d5\u05e2 \u05d4\u05e1\u05ea\u05d9\u05d9\u05dd',
                    '\u05d0\u05d9\u05e8\u05d5\u05e2 \u05d4\u05e1\u05ea\u05d9\u05d9\u05dd',
                    'event ended', 'ended']
    pre_phrases = ['\u05d1\u05d3\u05e7\u05d5\u05ea \u05d4\u05e7\u05e8\u05d5\u05d1\u05d5\u05ea \u05e6\u05e4\u05d5\u05d9\u05d5\u05ea',
                   '\u05e6\u05e4\u05d5\u05d9\u05d5\u05ea \u05dc\u05d4\u05ea\u05e7\u05d1\u05dc \u05d4\u05ea\u05e8\u05e2\u05d5\u05ea',
                   'expected alerts']

    if any(p in title for p in safe_phrases):
        sys.exit(0)
    if any(p in title for p in pre_phrases):
        sys.exit(0)

    # Active alert — build city display string (up to 3, reversed for RTL display)
    display = matched[:3]
    cities_str = ' | '.join(c[::-1] for c in reversed(display))

    if cities_str:
        reason = '\U0001F534 TZEVA ADOM: ' + cities_str + ' \u2014 Blocked during active alert. Start with \'--oref\' to proceed.'
    else:
        reason = '\U0001F534 TZEVA ADOM \u2014 Blocked during active alert. Start with \'--oref\' to proceed.'

    print(json.dumps({'decision': 'block', 'reason': reason}))
except Exception:
    sys.exit(0)
" 2>/dev/null
