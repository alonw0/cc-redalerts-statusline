#!/usr/bin/env bash
# Pikud HaOref Red Alert Status Line for Claude Code
# Reads alert state from cache written by oref-poller.py

POLLER="$HOME/.claude/oref-poller.py"
PID_FILE="/tmp/oref-poller.pid"
CACHE_FILE="/tmp/oref-alerts-cache.json"
DISABLE_FLAG="$HOME/.claude/oref-disabled"
CITY_FILTER_FILE="$HOME/.claude/oref-city"
STALE_THRESHOLD=30  # seconds

# ── ANSI helpers ──────────────────────────────────────────────────────────────
RED_FLASH='\033[5;31m'
YELLOW_FLASH='\033[5;33m'
RED='\033[31m'
GREEN='\033[32m'
YELLOW='\033[33m'
CYAN='\033[36m'
GRAY='\033[90m'
BOLD='\033[1m'
RESET='\033[0m'

# ── Disable flag check ────────────────────────────────────────────────────────
# Touch ~/.claude/oref-disabled to suppress the alert indicator entirely
if [[ -f "$DISABLE_FLAG" ]]; then
    cat  # drain stdin
    exit 0
fi

# ── City filter ───────────────────────────────────────────────────────────────
city_filter=""
[[ -f "$CITY_FILTER_FILE" ]] && city_filter=$(tr -d '\n\r' < "$CITY_FILTER_FILE")

# ── Parse stdin (Claude Code session JSON) ────────────────────────────────────
if [[ -t 0 ]]; then
    session_json="{}"
else
    session_json=$(cat)
fi

model=""
ctx_pct=""
cost_str=""

if command -v python3 &>/dev/null; then
    parsed=$(echo "$session_json" | python3 -c "
import sys, json
try:
    d = json.load(sys.stdin)
    model = d.get('model', {}).get('display_name', '') if isinstance(d.get('model'), dict) else ''
    ctx = d.get('context_window', {})
    pct = ctx.get('used_percentage', '') if isinstance(ctx, dict) else ''
    cost = d.get('cost', {})
    usd = cost.get('total_cost_usd', '') if isinstance(cost, dict) else ''
    parts = []
    if model: parts.append('MODEL:' + str(model))
    if pct != '': parts.append('PCT:' + str(round(float(pct))))
    if usd != '': parts.append('COST:' + str(round(float(usd), 3)))
    print('|'.join(parts))
except Exception:
    pass
" 2>/dev/null)

    while IFS='|' read -ra fields; do
        for field in "${fields[@]}"; do
            key="${field%%:*}"
            val="${field#*:}"
            case "$key" in
                MODEL) model="$val" ;;
                PCT)   ctx_pct="$val" ;;
                COST)  cost_str="$val" ;;
            esac
        done
    done <<< "$parsed"
fi

# ── Build session info string ─────────────────────────────────────────────────
session_info=""
[[ -n "$model" ]] && session_info="[${model}]"

if [[ -n "$ctx_pct" ]]; then
    # Build a 10-char progress bar
    filled=$(( ctx_pct / 10 ))
    [[ $filled -gt 10 ]] && filled=10
    bar=""
    for ((i=0; i<filled; i++)); do bar="${bar}▓"; done
    for ((i=filled; i<10; i++)); do bar="${bar}░"; done
    [[ -n "$session_info" ]] && session_info="${session_info} ${bar} ${ctx_pct}%"
fi

[[ -n "$cost_str" && -n "$session_info" ]] && session_info="${session_info} | \$${cost_str}"

# ── Ensure poller is running ──────────────────────────────────────────────────
if [[ -f "$PID_FILE" ]]; then
    pid=$(cat "$PID_FILE" 2>/dev/null)
    if ! kill -0 "$pid" 2>/dev/null; then
        rm -f "$PID_FILE"
        python3 "$POLLER" &>/dev/null &
    fi
else
    python3 "$POLLER" &>/dev/null &
fi

# ── Read cache ────────────────────────────────────────────────────────────────
if [[ ! -f "$CACHE_FILE" ]]; then
    # Cache not yet created — poller just started
    printf "${YELLOW}⚠ OREF: starting...${RESET}"
    [[ -n "$session_info" ]] && printf " | %s" "$session_info"
    printf '\n'
    exit 0
fi

# Check staleness
now=$(date +%s)
cache_mtime=$(stat -f %m "$CACHE_FILE" 2>/dev/null || stat -c %Y "$CACHE_FILE" 2>/dev/null)
age=$(( now - cache_mtime ))

if (( age > STALE_THRESHOLD )); then
    printf "${YELLOW}⚠ OREF: no data${RESET}"
    [[ -n "$session_info" ]] && printf " | %s" "$session_info"
    printf '\n'
    exit 0
fi

# Parse cache with python3
cache_parsed=$(OREF_CITY_FILTER="$city_filter" python3 -c "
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
    active = 'true' if (d.get('active') and matched) else 'false'
    geo = 'true' if d.get('geo_blocked') else 'false'
    cities = ' | '.join(c[::-1] for c in reversed(matched))
    title = d.get('title', '')
    title_lower = title.lower()
    safe_phrases = ['\u05e0\u05d9\u05ea\u05df \u05dc\u05e6\u05d0\u05ea', 'can exit',
                    '\u05d4\u05d0\u05d9\u05e8\u05d5\u05e2 \u05d4\u05e1\u05ea\u05d9\u05d9\u05dd',
                    '\u05d0\u05d9\u05e8\u05d5\u05e2 \u05d4\u05e1\u05ea\u05d9\u05d9\u05dd',
                    'event ended', 'ended']
    pre_phrases = ['\u05d1\u05d3\u05e7\u05d5\u05ea \u05d4\u05e7\u05e8\u05d5\u05d1\u05d5\u05ea \u05e6\u05e4\u05d5\u05d9\u05d5\u05ea',
                   '\u05e6\u05e4\u05d5\u05d9\u05d5\u05ea \u05dc\u05d4\u05ea\u05e7\u05d1\u05dc \u05d4\u05ea\u05e8\u05e2\u05d5\u05ea',
                   'expected alerts']
    if any(p in title_lower for p in safe_phrases):
        alert_type = 'SAFE'
    elif any(p in title_lower for p in pre_phrases):
        alert_type = 'PREALERT'
    else:
        alert_type = 'ACTIVE'
    print('ACTIVE:' + active)
    print('GEO:' + geo)
    print('CITIES:' + cities)
    print('TITLE:' + title)
    print('TYPE:' + alert_type)
except Exception as e:
    print('ERROR:' + str(e))
" 2>/dev/null)

active="false"
geo_blocked="false"
cities=""
title=""
alert_type="ACTIVE"
parse_error=""

while IFS= read -r line; do
    key="${line%%:*}"
    val="${line#*:}"
    case "$key" in
        ACTIVE) active="$val" ;;
        GEO)    geo_blocked="$val" ;;
        CITIES) cities="$val" ;;
        TITLE)  title="$val" ;;
        TYPE)   alert_type="$val" ;;
        ERROR)  parse_error="$val" ;;
    esac
done <<< "$cache_parsed"

# ── Output ────────────────────────────────────────────────────────────────────
if [[ -n "$parse_error" ]]; then
    printf "${YELLOW}⚠ OREF: cache error${RESET}"
    [[ -n "$session_info" ]] && printf " | %s" "$session_info"
    printf '\n'

elif [[ "$geo_blocked" == "true" ]]; then
    printf "${GRAY}🌐 OREF: geo-blocked${RESET}"
    [[ -n "$session_info" ]] && printf " | %s" "$session_info"
    printf '\n'

elif [[ "$active" == "true" ]]; then
    if [[ "$alert_type" == "PREALERT" ]]; then
        # Pre-alert: incoming expected — blinking yellow, two lines
        if [[ -n "$cities" ]]; then
            printf "${YELLOW_FLASH}⚠ INCOMING: %s${RESET}\n" "$cities"
        else
            printf "${YELLOW_FLASH}⚠ INCOMING ALERT${RESET}\n"
        fi
        [[ -n "$session_info" ]] && printf "%s\n" "$session_info"

    elif [[ "$alert_type" == "SAFE" ]]; then
        # Event ended / can exit — single cyan line
        if [[ -n "$cities" && -n "$session_info" ]]; then
            printf "${CYAN}✅ SAFE TO EXIT: %s${RESET} | %s\n" "$cities" "$session_info"
        elif [[ -n "$cities" ]]; then
            printf "${CYAN}✅ SAFE TO EXIT: %s${RESET}\n" "$cities"
        else
            printf "${CYAN}✅ SAFE TO EXIT${RESET}\n"
        fi

    else
        # ACTIVE: missile/rocket alert — flashing red, two lines
        if [[ -n "$cities" ]]; then
            printf "${RED_FLASH}🔴 TZEVA ADOM: %s${RESET}\n" "$cities"
        else
            printf "${RED_FLASH}🔴 TZEVA ADOM${RESET}\n"
        fi
        [[ -n "$session_info" ]] && printf "%s\n" "$session_info"
    fi

else
    # No active alerts — single line
    if [[ -n "$session_info" ]]; then
        printf "%s 🟢 ALL CLEAR\n" "$session_info"
    else
        printf "🟢 ALL CLEAR\n"
    fi
fi
