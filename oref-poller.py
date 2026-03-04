#!/usr/bin/env python3
"""
Pikud HaOref alert poller daemon.
Polls the Israeli Home Front Command API every 5 seconds and writes
alert state to /tmp/oref-alerts-cache.json.
"""

import json
import os
import subprocess
import sys
import time
import urllib.request
import urllib.error

PID_FILE = "/tmp/oref-poller.pid"
CACHE_FILE = "/tmp/oref-alerts-cache.json"
POLL_INTERVAL = 5  # seconds
NOTIFY_FLAG = os.path.expanduser("~/.claude/oref-notify")
CITY_FILTER_FILE = os.path.expanduser("~/.claude/oref-city")

# Alert type classification phrases (checked in order; safe must come before active)
_SAFE_PHRASES = ["ניתן לצאת", "can exit", "האירוע הסתיים", "אירוע הסתיים", "event ended", "ended"]
_PRE_PHRASES  = ["בדקות הקרובות צפויות", "צפויות להתקבל התרעות", "expected alerts"]
ALERT_URL = "https://www.oref.org.il/WarningMessages/alert/alerts.json"
HEADERS = {
    "Referer": "https://www.oref.org.il/",
    "X-Requested-With": "XMLHttpRequest",
    "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36",
}


def _load_city_filter() -> str:
    try:
        if os.path.exists(CITY_FILTER_FILE):
            with open(CITY_FILTER_FILE, encoding="utf-8") as f:
                return f.read().strip().lower()
    except Exception:
        pass
    return ""


def _alert_type(state: dict, city_filter: str = "") -> str:
    """Return 'clear', 'prealert', 'active', or 'safe' for a state dict."""
    if not state or not state.get("active"):
        return "clear"
    cities = state.get("cities", [])
    if city_filter:
        cities = [c for c in cities if city_filter in c.lower()]
    if not cities:
        return "clear"
    title = state.get("title", "").lower()
    if any(p in title for p in _SAFE_PHRASES):
        return "safe"
    if any(p in title for p in _PRE_PHRASES):
        return "prealert"
    return "active"


def _send_notification(title: str, body: str, sound: str = "Sosumi") -> None:
    script = (
        f'display notification "{body}" '
        f'with title "{title}" '
        f'sound name "{sound}"'
    )
    try:
        subprocess.run(["osascript", "-e", script], timeout=3, capture_output=True)
    except Exception:
        pass


def notify_if_changed(prev: dict, curr: dict) -> None:
    """Fire a macOS notification when the alert type changes, if enabled."""
    if not os.path.exists(NOTIFY_FLAG):
        return
    city_filter = _load_city_filter()
    prev_type = _alert_type(prev, city_filter) if prev else "clear"
    curr_type = _alert_type(curr, city_filter)
    if prev_type == curr_type:
        return

    cities = curr.get("cities", [])
    if city_filter:
        cities = [c for c in cities if city_filter in c.lower()]
    city_str = " | ".join(cities[:3])

    if curr_type == "active":
        _send_notification("🔴 TZEVA ADOM", city_str or "Rocket/missile alert")
    elif curr_type == "prealert":
        _send_notification("⚠️ INCOMING", city_str or "Expected alerts in your area")
    elif curr_type == "safe":
        _send_notification("✅ SAFE TO EXIT", city_str or "Event ended", sound="Glass")
    elif curr_type == "clear" and prev_type in ("active", "prealert"):
        _send_notification("🟢 ALL CLEAR", "No active alerts", sound="Glass")


def write_cache(state: dict) -> None:
    tmp = CACHE_FILE + ".tmp"
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(state, f, ensure_ascii=False)
        os.replace(tmp, CACHE_FILE)
    except Exception:
        pass


def poll_once() -> dict:
    try:
        req = urllib.request.Request(ALERT_URL, headers=HEADERS)
        with urllib.request.urlopen(req, timeout=4) as resp:
            raw = resp.read().decode("utf-8-sig").strip()
    except urllib.error.HTTPError as e:
        if e.code in (403, 451):  # geo-blocked
            return {
                "active": False,
                "cities": [],
                "title": "",
                "last_checked": time.time(),
                "last_alert_time": None,
                "geo_blocked": True,
            }
        return None
    except Exception:
        return None

    if not raw or raw in ("{}", '""', ""):
        return {
            "active": False,
            "cities": [],
            "title": "",
            "last_checked": time.time(),
            "last_alert_time": None,
            "geo_blocked": False,
        }

    try:
        data = json.loads(raw)
    except json.JSONDecodeError:
        return {
            "active": False,
            "cities": [],
            "title": "",
            "last_checked": time.time(),
            "last_alert_time": None,
            "geo_blocked": False,
        }

    cities = data.get("data", [])
    active = bool(cities)

    # Preserve last_alert_time from existing cache if still active
    last_alert_time = None
    if active:
        try:
            with open(CACHE_FILE, "r", encoding="utf-8") as f:
                prev = json.load(f)
            if prev.get("active"):
                last_alert_time = prev.get("last_alert_time")
        except Exception:
            pass
        if last_alert_time is None:
            last_alert_time = time.time()

    return {
        "active": active,
        "cities": cities,
        "title": data.get("title", ""),
        "last_checked": time.time(),
        "last_alert_time": last_alert_time,
        "geo_blocked": False,
    }


def run_poller() -> None:
    # Write PID
    with open(PID_FILE, "w") as f:
        f.write(str(os.getpid()))

    prev_state = None
    try:
        while True:
            state = poll_once()
            if state is not None:
                write_cache(state)
                notify_if_changed(prev_state, state)
                prev_state = state
            time.sleep(POLL_INTERVAL)
    finally:
        try:
            os.unlink(PID_FILE)
        except Exception:
            pass


def daemonize() -> None:
    """Double-fork to fully detach from parent shell."""
    # First fork
    pid = os.fork()
    if pid > 0:
        sys.exit(0)

    os.setsid()

    # Second fork
    pid = os.fork()
    if pid > 0:
        sys.exit(0)

    # Redirect standard file descriptors to /dev/null
    devnull = os.open(os.devnull, os.O_RDWR)
    for fd in (0, 1, 2):
        os.dup2(devnull, fd)
    os.close(devnull)


def is_running() -> bool:
    try:
        with open(PID_FILE) as f:
            pid = int(f.read().strip())
        os.kill(pid, 0)
        return True
    except Exception:
        return False


if __name__ == "__main__":
    if is_running():
        sys.exit(0)

    # If --foreground flag passed, run without daemonizing (for testing)
    if "--foreground" in sys.argv:
        run_poller()
    else:
        daemonize()
        run_poller()
