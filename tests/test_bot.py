import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import pytest
from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).parents[1]
MOD = ROOT / "mod/SpeedrunBot"
sys.path.insert(0, str(ROOT / "tools"))
import report  # noqa: E402


@pytest.fixture
def civ():
    lua = LuaRuntime()
    lua.execute((ROOT / "tests/fake_civ.lua").read_text())
    lua.execute('AddUnit(1, "UNIT_SETTLER", 5, 5); AddUnit(2, "UNIT_WARRIOR", 6, 5)')
    lua.execute((MOD / "SpeedrunBot.lua").read_text())
    return lua


def requests(lua):
    return list(lua.eval("REQUESTS").values())


def events(lua):
    return report.parse("\n".join(lua.eval("LOG").values()))


def clicks(lua, n):
    for _ in range(n):
        lua.eval("Click")()


def test_off_by_default(civ):
    civ.eval("Run")(5)
    assert requests(civ) == []


def test_advise_shows_moves_and_never_acts(civ):
    clicks(civ, 1)
    civ.eval("Run")(5)
    assert requests(civ) == []
    text = civ.eval("LABEL.StatusLabel")
    assert "Research: TECH_MINING" in text
    assert "UNIT_SETTLER: found_city" in text


def test_auto_plays_turns(civ):
    clicks(civ, 2)
    civ.eval("Run")(30)
    s = report.summarise(events(civ))
    assert s["last_turn"] > 5
    assert s["errors"] == []
    assert set(s["capabilities"]) == {
        "tick", "found_city", "research", "civic", "production", "move", "end_turn"}
    assert s["start"]["civ"] == "CIVILIZATION_ROME" and s["start"]["tuner"] == 0


def test_switching_back_and_forth(civ):
    run = civ.eval("Run")
    clicks(civ, 2)  # AUTO
    run(10)
    clicks(civ, 1)  # back to ADVISE
    assert civ.eval("LABEL.ToggleButton") == "BOT: ADVISE"
    done = len(requests(civ))
    run(10)
    assert len(requests(civ)) == done
    clicks(civ, 1)  # AUTO resumes the same turn
    run(10)
    assert len(requests(civ)) > done
    civ.eval("RightClick")()
    done = len(requests(civ))
    run(10)
    assert civ.eval("LABEL.ToggleButton") == "BOT: OFF" and len(requests(civ)) == done


def test_auto_follows_the_advice(civ):
    clicks(civ, 1)
    civ.eval("Run")(2)
    assert "TECH_MINING" in civ.eval("LABEL.StatusLabel")
    clicks(civ, 1)
    civ.eval("Run")(2)
    assert next(e for e in events(civ) if e["ev"] == "research")["item"] == "TECH_MINING"


def test_second_settler_moves_then_founds(civ):
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute('AddUnit(3, "UNIT_SETTLER", 6, 6)')
    civ.eval("Run")(5)
    assert civ.eval("#CITIES") == 2


def test_blocked_turn_is_reported_not_ended(civ):
    civ.execute("W.block = 9")
    clicks(civ, 2)
    civ.eval("Run")(10)
    assert "end" not in requests(civ)
    assert "ENDTURN_BLOCKING_PANTHEON" in civ.eval("LABEL.StatusLabel")


def test_one_broken_api_does_not_stop_the_bot(civ):
    civ.execute("W.breakResearch = true")
    clicks(civ, 2)
    civ.eval("Run")(10)
    s = report.summarise(events(civ))
    assert s["last_turn"] > 1
    assert any("no such API" in e for e in s["errors"])


def test_mod_files_are_consistent():
    info = ET.parse(MOD / "SpeedrunBot.modinfo")
    for f in info.iter("File"):
        assert (MOD / f.text).is_file()
    ids = {e.get("ID") for e in ET.parse(MOD / "SpeedrunBot.xml").iter()}
    assert {"ToggleButton", "StatusLabel", "CapsLabel"} <= ids


def test_find_log_and_cut_off_line(tmp_path):
    log = tmp_path / "local/Firaxis Games/Sid Meier's Civilization VI/Logs/Lua.log"
    log.parent.mkdir(parents=True)
    log.write_text('SpeedrunBot: SRBOT {"ev":"turn","turn":3,"t":1}\nSpeedrunBot: SRBOT {"ev":"tu')
    assert report.find_log(tmp_path, tmp_path / "local") == log
    assert report.parse(log.read_text()) == [{"ev": "turn", "turn": 3, "t": 1}]
