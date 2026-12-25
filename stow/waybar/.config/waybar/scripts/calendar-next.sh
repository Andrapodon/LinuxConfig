#!/usr/bin/env bash
set -euo pipefail

CAL_DIR="$HOME/.local/share/vdirsyncer/calendars"
if [ ! -d "$CAL_DIR" ] || ! find "$CAL_DIR" -name '*.ics' -print -quit | grep -q .; then
    printf '{"text":"","class":"empty","tooltip":"Calendar not synced yet (run dav-sync)"}\n'
    exit 0
fi

python3 - <<'PYEOF'
from datetime import datetime
import json
import subprocess

def truncate(text: str, limit: int = 24) -> str:
    text = " ".join(text.split())
    return text if len(text) <= limit else text[: limit - 1] + "…"

def run_khal(args: list[str]) -> list[str]:
    res = subprocess.run(["khal", *args], text=True, capture_output=True)
    if res.returncode != 0:
        return []
    return [line.strip() for line in res.stdout.splitlines() if line.strip()]

upcoming = run_khal(
    ["list", "--notstarted", "--day-format", "", "--format", "{start-date}\t{start-time}\t{title}", "now", "24h"]
)
week = run_khal(
    ["list", "--day-format", "", "--format", "{start-date} {start-time} {title}", "today", "7d"]
)

tooltip = "\n".join(week[:15]) if week else "No events in next 7 days"
if not upcoming:
    print(json.dumps({"text": "", "class": "empty", "tooltip": tooltip}, ensure_ascii=False))
    raise SystemExit(0)

parts = upcoming[0].split("\t", 2)
date_str = parts[0] if len(parts) > 0 else ""
time_str = parts[1] if len(parts) > 1 else ""
title = parts[2] if len(parts) > 2 else ""

cls = "upcoming"
try:
    if time_str:
        dt = datetime.strptime(f"{date_str} {time_str}", "%d.%m.%Y %H:%M")
        delta = (dt - datetime.now()).total_seconds()
        if 0 <= delta <= 3600:
            cls = "soon"
except ValueError:
    pass

label_time = time_str if time_str else "all-day"
text = f" {label_time} {truncate(title)}"
print(json.dumps({"text": text, "class": cls, "tooltip": tooltip}, ensure_ascii=False))
PYEOF
