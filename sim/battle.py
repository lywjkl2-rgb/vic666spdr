"""Many small wars for the real bot. See README.md in this folder.

python sim/battle.py                 win rate of the current mod
python sim/battle.py --rev HEAD~3    the same for an older version
python sim/battle.py --tune 20       look for better settings, 20 rounds
"""
import argparse
import json
import math
import os
import random
import re
import statistics
import subprocess
import time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

try:
    from lupa.luajit21 import LuaRuntime
except ImportError:
    from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).parents[1]
BOT = "mod/SpeedrunBot/SpeedrunBot.lua"
LAST_TURN = 65

# The bot's own turn, without the waiting it does for the game's animations.
DRIVER = """
SIM.errors = {}
function Log(ev, f) if ev == "error" then SIM.errors[#SIM.errors + 1] = f.where .. ": " .. tostring(f.msg) end end
function SimTurn()
	OnTurnBegin()
	for _ = 1, 200 do
		if SIM.over then return end
		m_clock = m_clock + 10
		m_foundAt = nil
		local player = Players[0]
		if not (Try("purchase", function() return DoPurchase(player) end) or Try("production", function() return DoProduction(player) end)
			or Try("promotions", function() return DoPromotions(player) end)) then
			Try("phase", function() UpdatePhase(player) end)
			m_foundAt = nil
			if not Try("war", function() return DoWar(player) end) and not Try("units", function() return DoUnits(player) end) then break end
		end
	end
	SIM.endTurn()
end
function SimPlay(last) while not SIM.over and SIM.turn < last do SimTurn() end return SIM.result() end
"""

# Settings worth tuning, with the range to try.
TUNABLE = {
    "ASSAULT_UNITS": (4, 12), "WAVE_UNITS": (1, 5), "STAGE_UNITS": (2, 7), "HURT": (30, 75), "HEALED": (5, 45),
    "KEEP_HP": (5, 50), "HITS": (1, 4), "MAY_COME": (0.2, 1.0), "COVER": (0.0, 0.6), "VETERAN": (0, 20),
    "QUICK_TURNS": (1, 5), "FIELD_ODDS": (1, 5), "OUTNUMBERED": (0.8, 2.5), "HUNT_PARTY": (1, 5),
    "RANGED_SHARE": (0.1, 0.7), "ARCHERS_FIRST": (0, 5), "FINISH": (0.4, 0.9), "DEFENDERS_FREE": (0, 4),
}
WHOLE = {"ASSAULT_UNITS", "WAVE_UNITS", "STAGE_UNITS", "HITS", "HUNT_PARTY", "ARCHERS_FIRST", "DEFENDERS_FREE"}


def scenario(seed):
    """What differs from game to game. The bot does not know any of it."""
    r = random.Random(seed)
    return dict(start=12, distance=r.choice([9, 10, 11, 12, 13]), rough=r.uniform(0.25, 0.5), ours=3, theirs=r.choice([3, 4, 4, 5]),
                ourRate=r.uniform(5.5, 7.5), theirRate=r.uniform(6.0, 8.5), settler=40, builder=25, income=r.uniform(6, 10), bonus=0,
                wallTurn=r.choice([35, 38, 42, 46, 50, 66]), wallHealth=50, oligarchy=48, horses=r.choice([40, 45, 99]), steel=r.choice([42, 48, 55]), guard=r.uniform(0.4, 0.8),
                floods=0.05, aggression=r.uniform(0.7, 1.0), caution=r.uniform(0.3, 0.8), retreat=r.choice([50, 60, 70]), chase=r.choice([5, 6, 7]))


# A walled city behind a neck of land, met with crossbows and trebuchets around turn 75 (Poland v35).
LATE = dict(late=True, start=75, last=110, distance=14, neck=2, settler=0, builder=0, ourRate=20, theirRate=9, income=5, wallTurn=0)


def source(rev=None):
    if rev:
        return subprocess.run(["git", "show", f"{rev}:{BOT}"], cwd=ROOT, capture_output=True, text=True, check=True).stdout
    return (ROOT / BOT).read_text()


def with_settings(code, settings):
    for name, value in settings.items():
        code, n = re.subn(rf"^((?:local )?){name} = [-\d.]+", rf"\g<1>{name} = {value}", code, flags=re.M)
        assert n == 1, name
    return code


def play(job):
    code, seed, extra = job
    lua = LuaRuntime()
    lua.execute((ROOT / "tests/fake_civ.lua").read_text())
    lua.execute((ROOT / "sim/world.lua").read_text())
    lua.eval("SIM.setup")(seed, lua.table_from({**scenario(seed), **extra}))
    if extra.get("late"):        # such a war follows a growth phase
        code = code.replace("local m_grew = false", "local m_grew = true").replace("GROW_TURN = 15 ", "GROW_TURN = 999 ")
    lua.execute(code + DRIVER)
    won, turn, lost, killed, war, stats, blows, hurt = lua.eval("SimPlay")(extra.get("last", LAST_TURN))
    return dict(seed=seed, won=bool(won), turn=turn, lost=lost, killed=killed, war=war, city=hurt,
                stats={k: list(v.values()) for k, v in stats.items()}, blows=list(blows.values()), errors=list(lua.eval("SIM.errors").values()))


def score(results):
    """Winning counts most, winning early next, units lost a little."""
    return statistics.mean((1 + (LAST_TURN - r["turn"]) / LAST_TURN if r["won"] else 0) - 0.01 * r["lost"] for r in results)


def report(name, results):
    n = len(results)
    wins = [r for r in results if r["won"]]
    rate = len(wins) / n
    total = {k: [sum(r["stats"][k][i] for r in results) for i in range(3)] for k in results[0]["stats"]}
    print(f"{name}: wins {rate:.0%} ±{1.96 * math.sqrt(rate * (1 - rate) / n):.0%}, median win turn "
          f"{statistics.median([r['turn'] for r in wins]) if wins else '-'}, war turn {statistics.median([r['war'] for r in results])}, "
          f"lost {statistics.mean(r['lost'] for r in results):.1f}, killed {statistics.mean(r['killed'] for r in results):.1f}, score {score(results):.3f}")
    print("   ", ", ".join(f"{k} {v[0] / n:.0f}x {v[1] / max(1, v[0]):.0f}/{v[2] / max(1, v[0]):.0f}" for k, v in total.items()),
          "| blows per unit and turn", [sum(r["blows"][i] for r in results) for i in range(4)])
    errors = {e for r in results for e in r["errors"]}
    if errors:
        print("    ERRORS", list(errors)[:5])


def tune(pool, code, rounds, battles, extra, save=None, size=20, keep=5):
    """Cross-entropy search: try settings around the best so far, narrow in on what works."""
    now = {k: float(re.search(rf"^(?:local )?{k} = ([-\d.]+)", code, re.M).group(1)) for k in TUNABLE}
    mean, spread = dict(now), {k: (b - a) / 4 for k, (a, b) in TUNABLE.items()}
    first = 0
    if save and Path(save).exists():          # go on where the last run stopped
        state = json.loads(Path(save).read_text())
        first, mean, spread = state["rounds"], state["mean"], state["spread"]
        print(f"continuing after round {first}")
    for i in range(first, first + rounds):
        seeds = range(10_000 + i * battles, 10_000 + (i + 1) * battles)     # new battles each round, the same for everybody
        tries = [now if not i and not j else {k: min(b, max(a, random.gauss(mean[k], spread[k]))) for k, (a, b) in TUNABLE.items()} for j in range(size)]
        tries = [{k: round(v) if k in WHOLE else round(v, 2) for k, v in t.items()} for t in tries]
        jobs = [(with_settings(code, t), s, extra) for t in tries for s in seeds]
        results = list(pool.map(play, jobs, chunksize=4))
        ranked = sorted(range(size), key=lambda j: -score(results[j * battles:(j + 1) * battles]))
        best = [tries[j] for j in ranked[:keep]]
        for k in TUNABLE:
            values = [t[k] for t in best]
            mean[k] = 0.3 * mean[k] + 0.7 * statistics.mean(values)
            spread[k] = 0.3 * spread[k] + 0.7 * (statistics.pstdev(values) + 0.02 * (TUNABLE[k][1] - TUNABLE[k][0]))
        print(f"round {i + 1}: best {score(results[ranked[0] * battles:(ranked[0] + 1) * battles]):.3f}", flush=True)
        if save:
            Path(save).write_text(json.dumps({"rounds": i + 1, "mean": mean, "spread": spread}))
    return {k: round(v) if k in WHOLE else round(v, 2) for k, v in mean.items()}


def main():
    a = argparse.ArgumentParser()
    a.add_argument("--battles", type=int, default=200)
    a.add_argument("--rev", nargs="*", default=[], help="git revisions to compare with")
    a.add_argument("--tune", type=int, default=0)
    a.add_argument("--extra", default="{}", help='fix parts of the scenario, e.g. \'{"bonus": 4}\'')
    a.add_argument("--save", help="file that keeps the search's progress")
    args = a.parse_args()
    extra = json.loads(args.extra)
    with ProcessPoolExecutor(os.cpu_count()) as pool:
        def run(name, code):
            started = time.time()
            results = list(pool.map(play, [(code, s, extra) for s in range(args.battles)], chunksize=4))
            report(name, results)
            print(f"    {args.battles / (time.time() - started):.1f} battles per second")
        for rev in args.rev:
            run(rev, source(rev))
        run("now", source())
        if args.tune:
            found = tune(pool, source(), args.tune, 40, extra, args.save)
            run("tuned", with_settings(source(), found))        # on battles the search has not seen
            print(json.dumps(found, indent=1))


if __name__ == "__main__":
    main()
