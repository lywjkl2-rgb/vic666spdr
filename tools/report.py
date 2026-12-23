"""Find Civ VI's Lua.log and summarise what the bot did.

Usage: python tools/report.py [path/to/Lua.log]
"""
import json
import os
import sys
from pathlib import Path

MARK = "SRBOT "
GAME = "Sid Meier's Civilization VI"


def find_log(home=None, local=None):
    home = Path(home or Path.home())
    local = Path(local or os.environ.get("LOCALAPPDATA", home / "AppData/Local"))
    places = [
        local / "Firaxis Games" / GAME,
        home / "Documents/My Games" / GAME,
        home / "OneDrive/Documents/My Games" / GAME,
        home / "OneDrive/문서/My Games" / GAME,
    ]
    logs = [p / "Logs/Lua.log" for p in places]
    logs = [p for p in logs if p.is_file()]
    return max(logs, key=lambda p: p.stat().st_mtime) if logs else None


def parse(text):
    events = []
    for line in text.splitlines():
        if MARK in line:
            try:
                events.append(json.loads(line.split(MARK, 1)[1]))
            except json.JSONDecodeError:
                pass  # the last line can be cut off while the game is running
    return events


def summarise(events):
    def of(kind):
        return [e for e in events if e["ev"] == kind]

    secs = [e["seconds"] for e in of("end_turn")]
    starts = [e["t"] for e in of("turn")]
    full = [b - a for a, b in zip(starts, starts[1:]) if b > a]
    return {
        "start": of("start")[-1] if of("start") else None,
        "last_turn": max((e["turn"] for e in events), default=None),
        "capabilities": [e["name"] for e in of("capability")],
        "blocked": sorted({e["by"] for e in of("blocked")}),
        "errors": [f'{e["where"]}: {e["msg"]}' for e in of("error")],
        "bot_seconds_per_turn": round(sum(secs) / len(secs), 2) if secs else None,
        "total_seconds_per_turn": round(sum(full) / len(full), 2) if full else None,
        "victory": of("victory"),
    }


def main(argv):
    path = Path(argv[1]) if len(argv) > 1 else find_log()
    if not path or not path.is_file():
        print("Lua.log not found. The game may not write it on this PC.")
        return 1
    events = parse(path.read_text(encoding="utf-8", errors="replace"))
    print(path)
    if not events:
        print("No bot lines in this log. Is the mod enabled?")
        return 1
    print(json.dumps(summarise(events), indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
