#!/usr/bin/env bash
set -euo pipefail

action="${1:-status}"

emit_status() {
    if ! command -v wlsunset >/dev/null 2>&1; then
        printf '{"text":"","class":"inactive","tooltip":"Night light unavailable (install wlsunset)"}\n'
        return 0
    fi
    if pgrep -x wlsunset >/dev/null 2>&1; then
        printf '{"text":"","class":"active","tooltip":"Night light ON (wlsunset 3800K–6500K, CH)\\nClick to disable"}\n'
    else
        printf '{"text":"","class":"inactive","tooltip":"Night light OFF\\nClick to enable"}\n'
    fi
}

case "$action" in
    status)
        emit_status
        ;;
    toggle)
        if ! command -v wlsunset >/dev/null 2>&1; then
            notify-send -t 2500 "Night light" "wlsunset is not installed yet"
            exit 0
        fi
        if pgrep -x wlsunset >/dev/null 2>&1; then
            pkill -x wlsunset || true
        else
            nohup wlsunset -l 47.4 -L 8.5 -t 3800 -T 6500 >/dev/null 2>&1 &
        fi
        pkill -RTMIN+10 waybar 2>/dev/null || true
        ;;
    *)
        echo "Usage: wlsunset-toggle.sh [status|toggle]" >&2
        exit 2
        ;;
esac
