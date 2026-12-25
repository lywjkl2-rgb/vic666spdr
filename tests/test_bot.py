import re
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
    # The scenes below are built around a force of six; the mod's own number is tuned and moves.
    code, n = re.subn(r"^ASSAULT_UNITS = \d+", "ASSAULT_UNITS = 6", (MOD / "SpeedrunBot.lua").read_text(), flags=re.M)
    assert n == 1
    # Most scenes are about the rush; those about growing first set GROW_TURN back.
    lua.execute(code + "\nGROW_TURN = 999")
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
    assert "연구: TECH_MINING" in text
    assert "UNIT_SETTLER: 도시 건설" in text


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


def test_dropped_production_is_retried(civ):
    civ.execute("W.buildDrops = 2")
    clicks(civ, 2)
    civ.eval("Run")(10)
    assert "production" in report.summarise(events(civ))["capabilities"]


def test_rejected_production_asks_player_and_is_not_marked_ok(civ):
    civ.execute("W.buildDrops = 99; W.block = 9")
    clicks(civ, 2)
    civ.eval("Run")(20)
    assert "생산 명령이 적용되지 않음" in civ.eval("LABEL.StatusLabel")
    civ.execute("CITIES[1].prod = 424242")  # the player picks something else
    civ.eval("Run")(3)
    assert "production" not in report.summarise(events(civ))["capabilities"]


def test_fills_policies_government_and_pantheon(civ):
    civ.execute("W.slots = {[0] = -1, [1] = -1}; W.govOpen = true; W.pantheon = true; W.titles = 1")
    clicks(civ, 2)
    civ.eval("Run")(10)
    assert (civ.eval("W.slots[0]"), civ.eval("W.slots[1]")) == (0, 2)
    assert civ.eval("W.gov") == 1 and not civ.eval("W.pantheon")
    assert civ.eval("W.titles") == 0
    assert "policy" in report.summarise(events(civ))["capabilities"]


@pytest.mark.parametrize("screen", ["GovernmentScreen", "DiplomacyActionView"])
def test_waits_while_player_has_a_screen_open(civ, screen):
    clicks(civ, 2)
    run = civ.eval("Run")
    run(5)
    civ.execute(f'OPEN["/InGame/{screen}"] = true')
    turn, done = civ.eval("W.turn"), len(requests(civ))
    run(20)
    assert (civ.eval("W.turn"), len(requests(civ))) == (turn, done)
    assert "기다리는 중" in civ.eval("LABEL.StatusLabel")
    civ.execute("OPEN = {}")
    run(10)
    assert civ.eval("W.turn") > turn


@pytest.mark.parametrize("cost, expected", [(0, 2), (35, 1)])
def test_swaps_policy_only_when_free(civ, cost, expected):
    civ.execute(f"W.slots = {{[0] = 0, [1] = 1}}; W.cost = {cost}")
    clicks(civ, 2)
    civ.eval("Run")(10)
    assert civ.eval("W.slots[1]") == expected
    assert requests(civ).count("policy") == (1 if cost == 0 else 0)


@pytest.mark.parametrize("form", [1, 2, 3, 4])
def test_tries_other_policy_request_forms(civ, form):
    civ.execute(f"W.slots = {{[0] = -1, [1] = -1}}; W.block = 9; W.policyForm = {form}")
    clicks(civ, 2)
    civ.eval("Run")(15)
    assert (civ.eval("W.slots[0]"), civ.eval("W.slots[1]")) == (0, 2)
    assert next(e for e in events(civ) if e["ev"] == "policy_ok")["try"] == form


def test_policy_set_by_player_is_not_marked_ok(civ):
    civ.execute("W.slots = {[0] = -1, [1] = -1}; W.block = 9; W.policyForm = 99")
    clicks(civ, 2)
    civ.eval("Run")(15)
    assert "정책 명령이 적용되지 않음" in civ.eval("LABEL.StatusLabel")
    civ.execute("W.slots = {[0] = 0, [1] = 1}")
    civ.eval("Run")(3)
    assert "policy" not in report.summarise(events(civ))["capabilities"]


def test_buys_settler_and_uses_it(civ):
    civ.execute("W.turn = 60")  # expansion only starts once the rush window is over
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("W.canBuy = true")
    civ.eval("Run")(8)
    assert requests(civ).count("buy") == 1 and civ.eval("#CITIES") == 2


def test_closes_popups_only_in_auto_even_between_turns(civ):
    clicks(civ, 1)
    civ.eval("Run")(5)
    assert civ.eval("POPUPS_CLOSED") == 0
    clicks(civ, 1)
    civ.execute("W.active = false")
    civ.eval("Run")(5)
    assert civ.eval("POPUPS_CLOSED") >= 4


@pytest.mark.parametrize("name", ["NaturalWonderPopup", "BoostUnlockedPopup", "TechCivicCompletedPopup"])
def test_popup_hook_closes_only_when_visible(name):
    lua = LuaRuntime()
    lua.execute("""
        closed, hidden, hook = 0, true, nil
        print = function() end
        include = function(f) included = f; OnClose = function() closed = closed + 1 end end
        ContextPtr = { IsHidden = function() return hidden end }
        LuaEvents = { SpeedrunBot_ClosePopups = { Add = function(f) hook = f end } }""")
    lua.execute((MOD / f"SRBot_{name}.lua").read_text())
    lua.execute("hook(); hidden = false; hook()")
    assert lua.eval("included") == name and lua.eval("closed") == 1


def test_disaster_popup_is_replaced_by_an_empty_one():
    # Macedon: the game ignored a ReplaceUIScript for this one, so the file itself is overridden.
    lua = LuaRuntime()
    lua.execute("print = function() end; ContextPtr = { SetHide = function(_, h) hidden = h end }")
    lua.execute((MOD / "NaturalDisasterPopup.lua").read_text())
    assert lua.eval("hidden") is True
    info = ET.parse(MOD / "SpeedrunBot.modinfo")
    assert [f.text for f in info.findall(".//ImportFiles/File")] == ["NaturalDisasterPopup.lua"]


def test_explorers_keep_going_every_turn(civ):
    # Macedon: a unit out of movement fortified, and nobody woke it again.
    civ.execute("W.rough = true; PlayersVisibility[0].IsRevealed = function(_, x, y) return y < 14 end")
    clicks(civ, 2)
    civ.eval("Run")(12)
    turns = [e["turn"] for e in orders(civ, "explore")]
    assert len(set(turns)) >= 5 and set(turns) >= set(range(1, 6))


def test_new_unit_leaves_a_shared_plot(civ):
    # Macedon: a warrior trained on top of another refused every order for 8 turns.
    civ.execute("""PlayersVisibility[0].IsRevealed = function() return true end
        UNITS[2].ready, UNITS[2].asleep = false, true; AddUnit(9, 'UNIT_WARRIOR', UNITS[2].x, UNITS[2].y)""")
    clicks(civ, 2)
    civ.eval("Run")(8)
    assert orders(civ, "make_room")
    assert not any(e["ev"] == "force_end_turn" for e in events(civ))


def test_log_keeps_korean_text(civ):
    clicks(civ, 1)
    civ.eval("Run")(3)
    assert "도시 건설" in next(e for e in events(civ) if e["ev"] == "advice")["text"]


def army(civ, n=6):
    civ.execute("UNITS[2].x, UNITS[2].y = 3, 3; AddEnemy(10, 15)")
    for i in range(n - 1):
        civ.execute(f'AddUnit({10 + i}, "UNIT_WARRIOR", {i}, 2)')


def orders(civ, kind):
    return [e for e in events(civ) if e["ev"] == "unit" and e["order"] == kind]


@pytest.mark.parametrize("form", [1, 3])
def test_rush_musters_declares_war_and_wins(civ, form):
    army(civ)
    civ.execute(f"W.warForm = {form}")
    clicks(civ, 2)
    civ.eval("Run")(40)
    s = report.summarise(events(civ))
    assert {"war", "attack"} <= set(s["capabilities"])
    assert s["victory"][0]["won"] and s["errors"] == []
    assert not any(e["ev"] == "move_failed" for e in events(civ))


def test_nobody_attacks_alone_during_war(civ):
    army(civ, 2)
    civ.execute("W.war = true")
    clicks(civ, 2)
    civ.eval("Run")(20)
    assert orders(civ, "muster") and orders(civ, "advance") == orders(civ, "attack") == []


def place(civ, *spots):
    for i, (x, y) in enumerate(spots, 1):
        civ.execute(f"UNITS[{i + 1}].x, UNITS[{i + 1}].y = {x}, {y}")


AT_RALLY = [(6, 11), (7, 11), (6, 12), (7, 10), (6, 10), (5, 11)]


def test_fortified_units_join_and_wounded_retreat(civ):
    army(civ, 7)
    place(civ, *AT_RALLY, (9, 14))
    civ.execute("W.war = true; for _, u in ipairs(UNITS) do u.ready = false end; UNITS[8].damage = 70")
    clicks(civ, 2)
    civ.eval("Run")(5)
    assert {e["id"] for e in orders(civ, "advance") if e["turn"] == 1} >= {2, 10, 11}
    assert [e["id"] for e in orders(civ, "retreat")][:1] == [15]


def test_queue_through_a_pass_never_walks_back(civ):
    # A wall with one gap: with units in the gap, the others wait instead of turning around.
    army(civ)
    civ.execute("for x = 0, 19 do if x ~= 6 then WALLS[x .. ',6'] = true end end")
    clicks(civ, 2)
    civ.eval("Run")(30)
    ys = {}
    for e in orders(civ, "muster"):
        ys.setdefault(e["id"], []).append(int(e["to"].split(",")[1]))
    assert len(ys) == 6 and not any(e["ev"] == "move_failed" for e in events(civ))
    assert all(max(y) > 6 for y in ys.values())
    assert civ.eval("W.war")


def test_wounded_unit_goes_to_a_farm_and_pillages_it(civ):
    army(civ, 1)
    place(civ, (9, 13))
    civ.execute("W.war = true; UNITS[2].damage = 70; FARMS['8,13'] = 0")
    clicks(civ, 2)
    civ.eval("Run")(6)
    assert [e["to"] for e in orders(civ, "forage")] == ["8,13"]
    assert orders(civ, "pillage")[0]["score"] == 75
    assert "pillage" in requests(civ)


def test_healthy_unit_loots_mine_but_leaves_farm(civ):
    army(civ, 1)
    place(civ, (6, 11))
    civ.execute("W.war = true; FARMS['6,11'] = 0")
    clicks(civ, 2)
    civ.eval("Run")(3)
    assert orders(civ, "pillage") == []
    civ.execute("UNITS[1].x = UNITS[1].x; for _, u in ipairs(UNITS) do FARMS[u.x .. ',' .. u.y] = 1 end")
    civ.eval("Run")(3)
    assert orders(civ, "pillage")


def test_saves_gold_instead_of_buying_scouts(civ):
    civ.execute("W.poor = true")
    clicks(civ, 2)
    civ.eval("Run")(10)
    assert "buy" not in requests(civ)


def test_no_war_with_too_few_units(civ):
    army(civ, 5)      # one short
    clicks(civ, 2)
    civ.eval("Run")(20)
    assert not civ.eval("W.war") and orders(civ, "attack") == []


def test_advice_never_declares_war(civ):
    army(civ)
    place(civ, *AT_RALLY)
    clicks(civ, 1)
    civ.eval("Run")(5)
    assert "전쟁 선포: NETHERLANDS" in civ.eval("LABEL.StatusLabel")
    assert requests(civ) == []


def test_does_not_make_suicidal_attacks(civ):
    army(civ)
    civ.execute("W.war = true; W.lossy = true")
    clicks(civ, 2)
    civ.eval("Run")(40)
    assert orders(civ, "attack") == [] and orders(civ, "advance")


def test_ignored_attack_does_not_hang(civ):
    army(civ)
    civ.execute("W.war = true")
    clicks(civ, 2)
    civ.eval("Run")(1)
    place(civ, *[(9, 14)] * 6)
    civ.execute("W.stuck = true; for i = 20, 25 do AddUnit(i, 'UNIT_WARRIOR', 6, 11) end")
    turn = civ.eval("W.turn")
    civ.eval("Run")(120)
    assert civ.eval("W.turn") > turn and any(e["ev"] == "attack_failed" for e in events(civ))


def test_promotes_units(civ):
    civ.execute("UNITS[2].promo = true")
    clicks(civ, 2)
    civ.eval("Run")(5)
    assert requests(civ).count("promote") == 1


def test_rush_spends_gold_on_units(civ):
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("W.canBuy = true")
    civ.eval("Run")(5)
    assert next(e for e in events(civ) if e["ev"] == "purchase")["item"] == "UNIT_WARRIOR"


def test_unit_that_takes_no_orders_does_not_stop_the_game(civ):
    civ.execute("W.frozen = true")
    clicks(civ, 2)
    civ.eval("Run")(30)
    assert civ.eval("W.turn") > 3
    assert any(e["ev"] == "force_end_turn" for e in events(civ))


def test_asks_player_when_forcing_fails(civ):
    civ.execute("W.frozen = true; W.noForce = true")
    clicks(civ, 2)
    civ.eval("Run")(40)
    assert requests(civ).count("end") == 4
    assert "유닛에 명령을" in civ.eval("LABEL.StatusLabel")


def test_stronger_city_needs_more_units(civ):
    army(civ)
    place(civ, *AT_RALLY)
    civ.execute("W.defence = 33")
    clicks(civ, 2)
    civ.eval("Run")(10)
    assert not civ.eval("W.war") and "집결 6/1" in civ.eval("LABEL.StatusLabel")
    civ.execute("for i = 20, 27 do AddUnit(i, 'UNIT_WARRIOR', 6, 11) end")
    civ.eval("Run")(10)
    assert civ.eval("W.war")
    assert report.summarise(events(civ))["errors"] == []


def test_walls_wait_for_a_ram_which_never_walks_alone(civ):
    army(civ, 8)
    place(civ, *AT_RALLY, (5, 10), (5, 12))
    civ.execute("W.walls = 100")
    clicks(civ, 2)
    civ.eval("Run")(10)
    assert not civ.eval("W.war") and "공성 무기 필요" in civ.eval("LABEL.StatusLabel")
    civ.execute("AddUnit(50, 'UNIT_BATTERING_RAM', 6, 11)")
    civ.eval("Run")(15)
    assert civ.eval("W.war") and orders(civ, "escort") and orders(civ, "attack")
    assert report.summarise(events(civ))["errors"] == []


def test_builds_a_ram_against_walls(civ):
    army(civ)
    civ.execute("W.walls = 100")
    clicks(civ, 2)
    civ.eval("Run")(8)
    assert [e["item"] for e in events(civ) if e["ev"] == "production"] == ["UNIT_BATTERING_RAM"]


def test_takes_the_city_on_the_way_to_a_far_capital(civ):
    # Arabia: marched past two city-states towards Paris for 17 turns.
    army(civ, 9)
    civ.execute("UNITS[1].x, UNITS[1].y = 0, 0; AddEnemy(11, 19); AddCityState(9, 14); W.turn = 24")
    clicks(civ, 2)
    civ.eval("Run")(40)
    assert next(e for e in events(civ) if e["ev"] == "target")["at"] == "9,14"
    assert civ.eval("W.war2") and not civ.eval("W.war")
    assert report.summarise(events(civ))["errors"] == []


@pytest.mark.parametrize("walls, target", [(0, "10,15"), (100, "6,14")])
def test_turns_to_an_open_city_when_the_capital_has_walls(civ, walls, target):
    army(civ, 9)
    civ.execute(f"AddCityState(6, 14); W.turn = 8; W.walls = {walls}")
    clicks(civ, 2)
    civ.eval("Run")(4)
    assert next(e for e in events(civ) if e["ev"] == "target")["at"] == target


def test_first_attackers_wait_for_the_others(civ):
    # Mongolia: one warrior a turn hit the city for 23, which healed 20.
    army(civ, 9)
    place(civ, (8, 14), (9, 13), *[(i, 7) for i in range(4)])
    civ.execute("W.war = true")
    clicks(civ, 2)
    civ.eval("Run")(40)
    storm = next(e for e in events(civ) if e["ev"] == "storm")
    first = next(e for e in orders(civ, "attack") if e["city"])
    assert storm["units"] >= 3 and first["t"] >= storm["t"]
    assert len([e for e in orders(civ, "attack") if e["turn"] <= first["turn"] + 1]) >= 3


def test_ram_at_home_does_not_help_against_new_walls(civ):
    # Mongolia: with the ram 14 tiles away the army stood in front of the walls for 15 turns.
    army(civ, 6)
    place(civ, *AT_RALLY)
    civ.execute("W.war, W.lossy = true, true; WALLS['1,1'], WALLS['1,0'], WALLS['0,1'] = true, true, true")
    clicks(civ, 2)
    civ.eval("Run")(4)
    civ.execute("W.walls = 100; AddUnit(50, 'UNIT_BATTERING_RAM', 0, 0)")
    civ.eval("Run")(4)
    assert [e["assault"] for e in events(civ) if e["ev"] == "phase"] == [True, False]


def test_ram_walks_alone_where_it_is_safe(civ):
    army(civ, 8)
    place(civ, *AT_RALLY, (5, 10), (5, 12))
    civ.execute("W.war, W.walls = true, 100; AddUnit(50, 'UNIT_BATTERING_RAM', 1, 5)")
    clicks(civ, 2)
    civ.eval("Run")(60)
    assert orders(civ, "escort")[0]["x"] == 1 and orders(civ, "attack")


@pytest.mark.parametrize("turn, item", [(10, "UNIT_ARCHER"), (28, "UNIT_ARCHER")])
def test_no_ram_before_there_are_walls(civ, turn, item):
    army(civ, 5)
    civ.execute(f"W.turn = {turn}")
    civ.execute("PlanOpening = function() end")     # the second city is there already
    clicks(civ, 2)
    civ.eval("Run")(8)
    assert next(e for e in events(civ) if e["ev"] == "production")["item"] == item


def test_upgrades_units(civ):
    civ.execute("UNITS[2].old = true")
    clicks(civ, 2)
    civ.eval("Run")(3)
    assert len([e for e in events(civ) if e["ev"] == "upgrade"]) == 1


@pytest.mark.parametrize("cavalry, second", [(True, "TECH_THE_WHEEL"), (False, "TECH_MASONRY")])
def test_cavalry_civ_goes_for_chariots(civ, cavalry, second):
    if cavalry:
        civ.execute("GameInfo.Units.UNIT_SPEARMAN.TraitType = 'TRAIT_ROME'; GameInfo.Units.UNIT_SPEARMAN.PromotionClass = 'PROMOTION_CLASS_LIGHT_CAVALRY'")
    civ.execute("""local get = Players[0].GetTechs
        function Players.x() end; Players[0].GetTechs = function(p) local t = get(p)
            t.HasTech = function(_, i) return i == 1 end; return t end""")
    clicks(civ, 2)
    civ.eval("Run")(3)
    assert next(e for e in events(civ) if e["ev"] == "research")["item"] == second


def test_hits_walls_when_only_they_take_damage(civ):
    # Babylon: ram in place, city at 53 of 200, and nobody attacked: wall damage was not counted.
    army(civ, 8)
    place(civ, *AT_RALLY, (5, 10), (5, 12))
    civ.execute("W.war, W.walls, W.wallHit = true, 50, 25; AddUnit(50, 'UNIT_BATTERING_RAM', 6, 11)")
    clicks(civ, 2)
    civ.eval("Run")(40)
    assert any(e["city"] for e in orders(civ, "attack"))


def test_keeps_attacking_when_more_defenders_show_up(civ):
    # Greece: left the enemy capital for a city-state in the middle of the attack.
    army(civ, 9)
    place(civ, *AT_RALLY)
    civ.execute("AddCityState(6, 15); W.turn = 8; W.lossy = true")
    clicks(civ, 2)
    civ.eval("Run")(6)
    assert civ.eval("W.war")
    civ.execute("for i = 0, 5 do AddEnemyUnit(11, 15 + i % 3) end")
    civ.eval("Run")(4)
    assert [e["at"] for e in events(civ) if e["ev"] == "target"] == ["10,15"] and not civ.eval("W.war2")


def at_the_gates(civ, *enemies, health=1000):
    # Amsterdam: warriors next to the city, their army around it.
    army(civ, 8)
    place(civ, *AT_RALLY, (5, 10), (5, 12))
    civ.execute(f"W.war, W.field, W.cityHP = true, true, {health}")
    clicks(civ, 2)
    civ.eval("Run")(3)
    for i, spot in enumerate([(9, 14), (9, 15), (10, 14), (8, 13), (8, 14)]):
        civ.execute(f"UNITS[{i + 2}].x, UNITS[{i + 2}].y = {spot[0]}, {spot[1]}")
    for x, y, damage in enemies:
        civ.execute(f"AddEnemyUnit({x}, {y}, 'UNIT_WARRIOR', {damage})")
    n = len(events(civ))
    civ.eval("Run")(4)
    return [e for e in events(civ)[n:] if e["ev"] == "unit"]


def test_their_army_comes_before_the_city(civ):
    # Greece v15: hit Amsterdam while five units around it cut our warriors down.
    done = at_the_gates(civ, (11, 14, 0), (9, 13, 0), (8, 15, 0), (11, 15, 0))
    hits = [e for e in done if e["order"] == "attack"]
    assert hits and not any(e["city"] for e in hits)
    assert any(e["clearing"] for e in events(civ) if e["ev"] == "field")


def test_one_straggler_does_not_save_the_city(civ):
    done = at_the_gates(civ, (12, 17, 0))
    assert any(e["city"] for e in done if e["order"] == "attack")


def test_finishes_the_damaged_enemy_first(civ):
    done = at_the_gates(civ, (8, 15, 0), (9, 13, 50), (11, 14, 0), (11, 15, 0))
    # The one at (9, 14) stands next to both (8, 15) and (9, 13).
    assert [e["to"] for e in done if e["order"] == "attack" and (e["x"], e["y"]) == (9, 14)] == ["9,13"]


def test_goes_for_enemies_out_of_reach_instead_of_the_city(civ):
    done = at_the_gates(civ, (12, 12, 0), (12, 13, 0), (13, 13, 0))
    # They turn up in the middle of a turn: what that turn was for stands, from the next one on it is them.
    later = [e for e in done if e["turn"] > done[0]["turn"]]
    assert any(e["order"] == "hunt" for e in later)
    assert not any(e["order"] == "advance" for e in later)


def test_army_that_will_not_fight_does_not_stall_the_attack(civ):
    at_the_gates(civ, (13, 17, 0), (13, 16, 0), (13, 15, 0))
    civ.eval("Run")(60)
    assert any(e["city"] for e in orders(civ, "attack"))


def test_falls_back_when_outnumbered_in_the_field(civ):
    at_the_gates(civ, *[(12, y, 0) for y in range(10, 19)], *[(13, y, 0) for y in range(10, 19)])
    assert any(e["ev"] == "phase" and not e["assault"] for e in events(civ))
    assert report.summarise(events(civ))["errors"] == []


def test_takes_a_weak_city_before_their_army(civ):
    # Greece v16: Amsterdam stood at 13 without walls for 15 turns while we chased its army.
    civ.execute("W.defence = 10")
    done = at_the_gates(civ, (12, 14, 0), (12, 13, 0), (12, 15, 0), (12, 16, 0), health=100)
    assert any(e["city"] for e in done if e["order"] == "attack")


def test_waits_off_the_flood_plain(civ):
    # Greece v16: 100 to 31 in one turn at the meeting place by the river.
    army(civ, 5)
    civ.execute("for x = 5, 7 do for y = 10, 12 do FEATURES[x .. ',' .. y] = 0 end end")
    clicks(civ, 2)
    civ.eval("Run")(40)
    at = [(civ.eval(f"UNITS[{i}].x"), civ.eval(f"UNITS[{i}].y")) for i in range(1, civ.eval("#UNITS") + 1)]
    assert not [p for p in at if 5 <= p[0] <= 7 and 10 <= p[1] <= 12], at


def test_leaves_a_burning_plot(civ):
    army(civ, 5)
    place(civ, *AT_RALLY[:5])
    civ.execute("FEATURES['6,11'] = 1")
    clicks(civ, 2)
    civ.eval("Run")(5)
    assert not civ.eval("(function() for _, u in ipairs(UNITS) do if u.x == 6 and u.y == 11 then return true end end end)()")


def test_builder_skips_what_the_game_greys_out(civ):
    owned_land(civ)
    civ.execute("IRON = '7,5'; W.noTech = true")
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("AddUnit(30, 'UNIT_BUILDER', 7, 5)")
    civ.eval("Run")(4)
    assert orders(civ, "improve") == []


def test_logs_damage_from_disasters(civ):
    army(civ, 5)
    clicks(civ, 2)
    civ.eval("Run")(6)
    civ.execute("UNITS[3].damage = 60")
    civ.eval("Run")(8)
    assert [e["lost"] for e in events(civ) if e["ev"] == "hurt"] == [60]


def test_suggests_where_to_send_envoys(civ):
    # Greece v16: Singapore sided with the Netherlands and shot our army in the back.
    army(civ, 5)
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("AddCityState(6, 15)")
    assert "Bologna" in civ.eval("Envoys()")


def lone_warrior(civ, damage, *enemies, level=1):
    # Greece v17: warriors attacked at 57 to 76 health and got two or three blows on the enemy's turn.
    army(civ, 2)
    civ.execute(f"W.war, W.field = true, true; UNITS[2].x, UNITS[2].y, UNITS[2].damage, UNITS[2].level = 8, 10, {damage}, {level}")
    for x, y, *kind in enemies:
        civ.execute(f"AddEnemyUnit({x}, {y}, '{(kind or ['UNIT_WARRIOR'])[0]}')")
    clicks(civ, 2)
    civ.eval("Run")(3)
    return [e for e in events(civ) if e["ev"] == "unit" and e["id"] == 2 and e["turn"] == 1]


def test_runs_when_the_next_blows_would_kill(civ):
    done = lone_warrior(civ, 45, (9, 10), (9, 11))
    assert done[0]["order"] == "flee"


def test_healthy_unit_fights_on(civ):
    done = lone_warrior(civ, 0, (9, 10))
    assert done[0]["order"] == "attack"


@pytest.mark.parametrize("level, attacks", [(1, True), (4, False)])
def test_veterans_take_fewer_risks(civ, level, attacks):
    done = lone_warrior(civ, 30, (9, 10), level=level)
    assert any(e["order"] == "attack" for e in done) == attacks


def test_wounded_run_instead_of_pillaging_a_mine(civ):
    civ.execute("FARMS['8,10'] = 1")
    done = lone_warrior(civ, 70, (9, 10))
    assert done[0]["order"] == "flee"


def test_plunders_a_trade_route(civ):
    done = lone_warrior(civ, 0, (9, 10, "UNIT_TRADER"))
    assert [e["order"] for e in done][:2] == ["rob", "plunder"]


@pytest.mark.parametrize("damage, asked", [(0, 0), (40, 1)])
def test_keeps_a_promotion_until_it_heals(civ, damage, asked):
    civ.execute("W.defence = 20")
    army(civ, 2)
    civ.execute(f"W.war = true; UNITS[2].damage, UNITS[2].promo = {damage}, true; AddEnemyUnit(UNITS[2].x + 1, UNITS[2].y)")
    clicks(civ, 2)
    civ.eval("Run")(2)
    assert len([e for e in events(civ) if e["ev"] == "promote" and e["turn"] == 1]) == asked


def test_waits_for_archers_against_a_real_army(civ):
    army(civ, 9)
    place(civ, *AT_RALLY, (5, 10), (5, 12), (7, 12))
    civ.execute("for i = 0, 1 do AddEnemyUnit(12, 15 + i) end; W.turn = 8")
    clicks(civ, 2)
    civ.eval("Run")(4)
    assert not civ.eval("W.war")
    civ.execute("AddUnit(60, 'UNIT_ARCHER', 5, 9); AddUnit(61, 'UNIT_ARCHER', 6, 9)")
    civ.eval("Run")(6)
    assert civ.eval("W.war")


def test_weak_unit_does_not_attack(civ):
    army(civ, 6)
    place(civ, *AT_RALLY)
    civ.execute("W.war = true; for i = 2, 7 do UNITS[i].damage = 55 end; AddEnemyUnit(7, 12)")
    clicks(civ, 2)
    civ.eval("Run")(3)
    assert orders(civ, "attack") == []


def test_captured_settler_does_not_found_next_to_the_enemy(civ):
    # Greece: Ephesus, three plots from Amsterdam, broke away.
    civ.execute("AddEnemy(10, 15)")
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("AddUnit(3, 'UNIT_SETTLER', 9, 11)")
    civ.eval("Run")(1.5)
    assert [e["x"] for e in orders(civ, "found_city")] != [9] and not any(
        (e["x"], e["y"]) == (9, 11) for e in orders(civ, "found_city"))


def test_archers_stay_two_plots_away(civ):
    army(civ, 8)
    place(civ, *AT_RALLY, (5, 10), (5, 12))
    civ.execute("W.war = true; AddUnit(60, 'UNIT_ARCHER', 7, 12); W.cityHP = 1000")
    clicks(civ, 2)
    civ.eval("Run")(15)
    shots = [e for e in orders(civ, "attack") if e["id"] == 60]
    assert shots and all((e["x"], e["y"]) not in RING for e in shots)


def test_trains_archers_behind_enough_soldiers(civ):
    army(civ, 5)
    civ.execute("PlanOpening = function() end")     # the second city is there already
    clicks(civ, 2)
    civ.eval("Run")(8)
    assert next(e for e in events(civ) if e["ev"] == "production")["item"] == "UNIT_ARCHER"


def owned_land(civ):
    civ.execute("for x = 4, 8 do for y = 4, 8 do OWNED[x .. ',' .. y] = 0 end end")


@pytest.mark.parametrize("hidden", [False, True])
def test_builder_goes_for_iron_first(civ, hidden):
    owned_land(civ)
    civ.execute(f"IRON = '7,5'; W.hidden = {str(hidden).lower()}")
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("AddUnit(30, 'UNIT_BUILDER', CITIES[1]:GetX(), CITIES[1]:GetY())")
    civ.eval("Run")(8)
    first = orders(civ, "improve")[0]
    assert ((first["x"], first["y"]) == (7, 5)) != hidden
    assert report.summarise(events(civ))["errors"] == []


def test_soldier_captures_a_builder(civ):
    army(civ, 2)
    civ.execute("W.war = true; AddEnemyUnit(4, 3, 'UNIT_BUILDER')")
    clicks(civ, 2)
    civ.eval("Run")(2)
    assert [e["to"] for e in orders(civ, "capture")][:1] == ["4,3"]


def test_spare_gold_buys_a_builder(civ):
    army(civ, 9)
    owned_land(civ)
    civ.execute("IRON = '7,5'; W.turn = 30; AddUnit(50, 'UNIT_BATTERING_RAM', 5, 4)")
    clicks(civ, 2)
    civ.eval("Run")(8)
    made = [e["item"] for e in events(civ) if e["ev"] == "production"]
    assert made == ["UNIT_BUILDER"]
    civ.execute("CITIES[1].prod = GameInfo.Units.UNIT_WARRIOR.Hash; W.canBuy = true")
    civ.eval("Run")(6)
    items = [e["item"] for e in events(civ) if e["ev"] == "purchase"]
    assert items == ["UNIT_BUILDER"]


RING = {(11, 15), (9, 15), (10, 16), (10, 14), (11, 16), (9, 14)}


def test_explorers_spread_out(civ):
    civ.execute("for i = 20, 23 do AddUnit(i, 'UNIT_WARRIOR', 6, 6) end")
    clicks(civ, 2)
    civ.eval("Run")(4)
    goals = {e["to"] for e in orders(civ, "explore") if e["turn"] == 1}
    assert len(goals) >= 4


@pytest.mark.parametrize("enemy, item", [((10, 15), "UNIT_WARRIOR"), ((11, 19), "UNIT_SETTLER")])
def test_far_enemy_means_more_cities(civ, enemy, item):
    civ.execute(f"AddEnemy{enemy}; W.turn = 12")
    clicks(civ, 2)
    civ.eval("Run")(3)
    assert next(e for e in events(civ) if e["ev"] == "production")["item"] == item


def test_takes_and_keeps_a_city_state_while_the_enemy_is_unknown(civ):
    army(civ, 9)
    civ.execute("W.minor = true; W.turn = 12")
    clicks(civ, 2)
    civ.eval("Run")(60)
    assert civ.eval("W.war") and civ.eval("W.kept") == 2 and civ.eval("#CITIES") >= 2
    assert {e["id"] for e in orders(civ, "explore")} >= {2, 10}  # two keep looking for the enemy
    s = report.summarise(events(civ))
    assert s["errors"] == [] and not s["victory"]


@pytest.mark.parametrize("why", ["W.turn = 1", "W.turn = 12; W.suzerain = 0", "W.turn = 12; W.walls = 100",
                                 "W.turn = 12; W.warForm = 99"])
def test_leaves_city_state_alone(civ, why):
    army(civ, 9)
    civ.execute("W.minor = true;" + why)
    clicks(civ, 2)
    civ.eval("Run")(8 if why == "W.turn = 1" else 25)
    assert not civ.eval("W.war") and orders(civ, "attack") == []


def test_goes_on_after_founding_more_cities(civ):
    # Poland: a third city made the bot forget the city-state it was gathering against.
    army(civ, 6)
    civ.execute("W.minor = true; W.turn = 12")
    clicks(civ, 2)
    civ.eval("Run")(6)
    civ.execute("AddUnit(40, 'UNIT_SETTLER', 1, 7); AddUnit(41, 'UNIT_SETTLER', 5, 0)")
    civ.eval("Run")(10)
    assert civ.eval("#CITIES") == 3
    assert [e["at"] for e in events(civ) if e["ev"] == "target"] == ["10,15"]


def test_army_comes_before_settlers_with_a_city_state_near(civ):
    army(civ, 2)
    civ.execute("W.minor = true; W.turn = 12")
    clicks(civ, 2)
    civ.eval("Run")(8)
    civ.execute("CITIES[1].prod = 0")
    civ.eval("Run")(3)
    items = [e["item"] for e in events(civ) if e["ev"] == "production"]
    assert items == ["UNIT_SCOUT", "UNIT_WARRIOR"]  # the scout looks for the real enemy


def test_well_defended_city_state_is_left_alone(civ):
    # Egypt: six warriors against a city-state with five units around it.
    army(civ, 9)
    civ.execute("W.minor = true; W.turn = 12; for i = 0, 4 do AddEnemyUnit(9 + i % 2, 16 + i % 3) end")
    clicks(civ, 2)
    civ.eval("Run")(20)
    assert not civ.eval("W.war")


def test_takes_back_a_city_that_broke_away(civ):
    army(civ, 9)
    civ.execute("W.minor, W.free, W.war, W.turn = true, true, true, 40")
    clicks(civ, 2)
    civ.eval("Run")(1)
    civ.execute("AddUnit(40, 'UNIT_SETTLER', 1, 7); AddUnit(41, 'UNIT_SETTLER', 5, 0)")
    civ.eval("Run")(60)
    assert orders(civ, "attack") and civ.eval("W.kept") == 2


def test_attacks_another_city_when_the_capital_is_unseen(civ):
    army(civ, 9)
    civ.execute("W.lesser = true")
    clicks(civ, 2)
    civ.eval("Run")(40)
    assert civ.eval("W.war") and orders(civ, "attack")


def test_marches_on_borders_when_no_city_is_seen(civ):
    # Gaul: closed borders hid the enemy's cities for 20 turns.
    army(civ, 12)
    civ.execute("""W.turn = 20; ENEMY_CITIES[1] = nil
        for x = 0, 19 do for y = 14, 19 do OWNED[x .. ',' .. y] = 1 end end""")
    clicks(civ, 2)
    civ.eval("Run")(60)
    assert civ.eval("W.war")
    assert report.summarise(events(civ))["errors"] == []


def test_closed_border_is_noticed_and_avoided(civ):
    army(civ, 1)
    civ.execute("""ENEMY_CITIES[1] = nil; W.turn = 1
        PlayersVisibility[0].IsRevealed = function(_, x, y) return y < 9 end
        for x = 0, 19 do for y = 7, 19 do OWNED[x .. ',' .. y] = 1 end end""")
    clicks(civ, 2)
    civ.eval("Run")(30)
    assert len([e for e in events(civ) if e["ev"] == "closed_border"]) == 1
    assert not any(e["ev"] == "move_failed" for e in events(civ))


def test_units_come_home_to_defend(civ):
    army(civ, 3)
    civ.execute("W.war = true; AddEnemyUnit(6, 7)")
    clicks(civ, 2)
    civ.eval("Run")(5)
    assert orders(civ, "defend")


def test_wounded_unit_rests_instead_of_exploring(civ):
    civ.execute("UNITS[2].damage = 70")
    clicks(civ, 2)
    civ.eval("Run")(4)
    assert orders(civ, "explore") == [] and orders(civ, "fortify")


def test_governor_moves_to_the_city_about_to_break_away(civ):
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("AddUnit(3, 'UNIT_SETTLER', 1, 7)")
    civ.eval("Run")(4)
    civ.execute("W.idle = true; W.governed = { [1] = 1 }; W.loyalty = { [2] = 60 }")
    civ.eval("Run")(4)
    assert civ.eval("W.assigned") == 2
    assert len([e for e in events(civ) if e["ev"] == "place_governor"]) == 1


def test_builds_one_scout_while_the_enemy_is_unknown(civ):
    civ.execute("W.turn = 5")
    clicks(civ, 2)
    civ.eval("Run")(4)
    civ.execute("CITIES[1].prod = 0")
    civ.eval("Run")(4)
    items = [e["item"] for e in events(civ) if e["ev"] == "production"]
    assert items == ["UNIT_SCOUT", "UNIT_WARRIOR"]


def test_ignores_a_capital_across_the_sea(civ):
    army(civ)
    civ.execute("for x = 0, 19 do WALLS[x .. ',9'] = true end")
    civ.execute("PlayersVisibility[0].IsRevealed = function(_, x, y) return y < 19 end")
    clicks(civ, 2)
    civ.eval("Run")(20)
    assert not civ.eval("W.war") and orders(civ, "muster") == []


def test_waits_for_movement_at_turn_start(civ):
    army(civ, 3)
    civ.execute("W.lag = 0.3")
    clicks(civ, 2)
    civ.eval("Run")(25)
    turns = {e["turn"] for e in orders(civ, "muster")}
    assert {1, 2, 3, 4, 5} <= turns  # no turn is ended before the units could move


def test_attackers_spread_around_the_city(civ):
    army(civ)
    place(civ, *AT_RALLY)
    civ.execute("W.war = true; W.lossy = true")  # walk up, but do not fight
    clicks(civ, 2)
    civ.eval("Run")(40)
    zone = {(10, 15), (11, 15), (9, 15), (10, 16), (10, 14), (11, 16), (9, 14)}
    at = [(u.x, u.y) for u in civ.eval("UNITS").values()]
    ring = [p for p in at if p in zone]
    steps = [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1)]
    closed = {(x + dx, y + dy) for x, y in ring for dx, dy in steps}
    assert zone <= closed
    assert report.summarise(events(civ))["errors"] == []


def test_stops_after_victory(civ):
    clicks(civ, 2)
    civ.eval("Run")(5)
    civ.execute('Fire("TeamVictory", 0, 2)')
    n = len(requests(civ))
    civ.eval("Run")(10)
    assert len(requests(civ)) == n and "승리" in civ.eval("LABEL.StatusLabel")


def test_goes_straight_for_oligarchy():
    lua = (MOD / "SpeedrunBot.lua").read_text()
    civics = lua.split("local CIVIC_PRIORITY = {")[1].split("}")[0]
    assert civics.index("POLITICAL_PHILOSOPHY") < civics.index("MILITARY_TRADITION")


def test_places_idle_governor(civ):
    civ.execute("W.idle = true; W.block = 10")
    clicks(civ, 2)
    civ.eval("Run")(10)
    assert not civ.eval("W.idle") and civ.eval("W.turn") > 1


def test_warrior_explores_and_stuck_unit_does_not_hang(civ):
    clicks(civ, 2)
    civ.eval("Run")(5)
    assert civ.eval("UNITS[1].x") > 6
    civ.execute("W.stuck = true")
    turn = civ.eval("W.turn")
    civ.eval("Run")(30)
    assert civ.eval("W.turn") > turn + 1
    assert any(e["ev"] == "move_failed" for e in events(civ))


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


def test_simulated_wars_run_without_errors():
    sys.path.insert(0, str(ROOT / "sim"))
    import battle
    code = battle.with_settings(battle.source(), {"HURT": 45})
    results = [battle.play((code, seed, {})) for seed in range(3)]
    assert [e for r in results for e in r["errors"]] == []
    assert all(r["war"] > 0 and sum(v[0] for v in r["stats"].values()) > 20 for r in results)
    assert battle.play((code, 1, {}))["turn"] == results[1]["turn"]      # the same seed gives the same war


def test_every_tunable_setting_exists():
    sys.path.insert(0, str(ROOT / "sim"))
    import battle
    battle.with_settings(battle.source(), {k: a for k, (a, b) in battle.TUNABLE.items()})


def battle_scene(code=None):
    """A simulated war with only the two cities on open ground; `Put(side, kind, x, y, damage)` adds units."""
    sys.path.insert(0, str(ROOT / "sim"))
    import battle
    lua = battle.LuaRuntime()
    lua.execute((ROOT / "tests/fake_civ.lua").read_text())
    lua.execute((ROOT / "sim/world.lua").read_text())
    settings = {**battle.scenario(1), "ours": 0, "theirs": 0, "rough": 0, "floods": 0, "income": 0, "ourRate": 0, "theirRate": 0, "wallTurn": 99}
    lua.eval("SIM.setup")(1, lua.table_from(settings))
    lua.execute((code or battle.source()) + battle.DRIVER)
    lua.execute("""
    CITY = Players[1]:GetCities():FindID(2)
    for i = 0, Map.GetPlotCount() - 1 do local p = Map.GetPlotByIndex(i); if not p.city then p.wall, p.cost, p.bonus, p.feature, p.farm = nil, 1, 0, -1, -1 end end
    SIM.war, SIM.gold, SIM.turn = true, 0, 30
    function Put(side, kind, dx, dy, damage) local u = SIM.spawn(side, kind, CITY.x + dx, CITY.y + dy); u.damage = damage or 0; return u end
    """)
    return lua


def test_archers_shoot_before_the_soldier_takes_the_city():
    lua = battle_scene()
    lua.execute("CITY.health = 45; Put(0, 'UNIT_WARRIOR', -1, 0); Put(0, 'UNIT_ARCHER', -2, 0); SimTurn()")
    assert lua.eval("SIM.won")


def test_archer_without_a_view_looks_for_one():
    lua = battle_scene()
    lua.execute("""
    CITY.health = 95; Put(0, 'UNIT_WARRIOR', 1, 0); A = Put(0, 'UNIT_ARCHER', -2, 0)
    Map.GetPlot(CITY.x - 1, CITY.y).bonus = 3
    SimTurn()
    """)
    assert lua.eval("SIM.stats.city[1]") == 2      # the soldier and the archer


def test_wounded_stay_when_the_city_is_about_to_fall():
    lua = battle_scene()
    lua.execute("""
    CITY.health = 95; W1 = Put(0, 'UNIT_WARRIOR', -1, 0, 60); Put(0, 'UNIT_WARRIOR', 1, 0); Put(0, 'UNIT_ARCHER', 2, 0)
    Put(1, 'UNIT_WARRIOR', -3, 0); X, Y = W1.x, W1.y
    SimTurn()
    """)
    assert lua.eval("SIM.won") or lua.eval("W1.x == X and W1.y == Y")


def test_explorer_does_not_step_back_from_a_flood_plain(civ):
    civ.execute("GameInfo.Features = { [3] = { FeatureType = 'FEATURE_FLOODPLAINS' } }; for i = 0, 399 do FEATURES[(i % 20) .. ',' .. math.floor(i / 20)] = i % 20 >= 7 and 3 or nil end")
    clicks(civ, 2)
    civ.eval("Run")(15)
    assert orders(civ, "explore") and not orders(civ, "evade")


@pytest.mark.parametrize("health, stays", [(20, True), (100, False)])
def test_does_not_leave_a_damaged_city_for_the_capital(civ, health, stays):
    # Greece v18: with Venice nearly taken the army turned to Amsterdam, and Venice healed.
    army(civ, 9)
    civ.execute("W.minor = true; W.turn = 12")
    clicks(civ, 2)
    for _ in range(60):
        civ.eval("Run")(1)
        if civ.eval("W.war"):
            break
    assert civ.eval("W.war")
    civ.execute(f"""
    AddCityState(10, 6); local new = Players[2]; new.IsMajor = function() return true end
    for i = #UNITS, 3, -1 do table.remove(UNITS, i) end
    W.cityHP = {health}
    """)
    before = len(events(civ))
    civ.eval("Run")(3)
    left = [e for e in events(civ)[before:] if e["ev"] == "target" and e["at"] == "10,6"]
    assert bool(left) != stays


def changes_of_mind(code, seed):
    """Turns of a simulated war in which the bot dropped "their army first" and then went back to it."""
    sys.path.insert(0, str(ROOT / "sim"))
    import battle
    lua = battle.LuaRuntime()
    lua.execute((ROOT / "tests/fake_civ.lua").read_text())
    lua.execute((ROOT / "sim/world.lua").read_text())
    lua.eval("SIM.setup")(seed, lua.table_from(battle.scenario(seed)))
    lua.execute(code + battle.DRIVER)
    lua.execute("""BACK, DROPPED = 0, nil
    local log = Log
    function Log(ev, f)
        if ev == "field" and not f.clearing then DROPPED = SIM.turn
        elseif ev == "field" and DROPPED == SIM.turn then BACK = BACK + 1 end
        return log(ev, f)
    end""")
    lua.eval("SimPlay")(65)
    return lua.eval("BACK")


def test_settles_once_a_turn_whether_army_or_city_comes_first():
    # Greece v20, turns 28 and 29: changed its mind up to three times a turn, and nobody struck.
    code = (ROOT / "mod/SpeedrunBot/SpeedrunBot.lua").read_text()
    assert [changes_of_mind(code, seed) for seed in (3, 19)] == [0, 0]      # v20 does it in battle 19


def test_research_goes_on_with_military_techs():
    text = (ROOT / "mod/SpeedrunBot/SpeedrunBot.lua").read_text()
    line = text.split("local TECH_PRIORITY = {")[1].split("}")[0]
    names = [n.strip().strip('"') for n in line.replace("\n", " ").split(",") if "TECH_" in n]
    assert names.index("TECH_IRON_WORKING") < next(i for i, n in enumerate(names) if "TECH_MACHINERY" in n)
    assert "TECH_SAILING" not in line


# The game's own names for these are from memory: the first real game with v22 has to confirm them.
DECISIONS = """
PlayerOperations.GIVE_INFLUENCE_TOKEN, PlayerOperations.COMMEMORATE, PlayerOperations.PARAM_COMMEMORATION_TYPE = "envoy", "commemorate", 21
PlayerOperations.WORLD_CONGRESS_SUBMIT_TURN = "congress"
for i, name in ipairs({ "GIVE_INFLUENCE_TOKEN", "COMMEMORATION_AVAILABLE", "CONSIDER_GOVERNMENT_CHANGE", "WORLD_CONGRESS_SESSION" }) do
    EndTurnBlockingTypes["ENDTURN_BLOCKING_" .. name] = 20 + i
end
TOKENS, GIVEN, CHOSEN = 0, {}, nil
Players[0].GetInfluence = function() return { GetTokensToGive = function() return TOKENS end, CanGiveTokensToPlayer = function(_, id) return id == 2 end } end
GameInfo.CommemorationTypes = { [0] = { CommemorationType = "COMMEMORATION_RELIGIOUS", Hash = 50 }, { CommemorationType = "COMMEMORATION_SCIENTIFIC", Hash = 51 },
    { CommemorationType = "COMMEMORATION_INFRASTRUCTURE", Hash = 52 } }
Game.GetEras = function() return { GetPlayerCommemorateChoices = function() return { 0, 1, 2 } end } end
local culture = Players[0].GetCulture
Players[0].GetCulture = function(self) local c = culture(self); c.SetGovernmentChangeConsidered = function() W.block = nil end return c end
local request = UI.RequestPlayerOperation
UI.RequestPlayerOperation = function(me, op, p)
    if op == "envoy" then GIVEN[#GIVEN + 1] = p[PlayerOperations.PARAM_PLAYER_ONE]; TOKENS = TOKENS - 1; if TOKENS == 0 then W.block = nil end
    elseif op == "commemorate" then CHOSEN = p[21]; W.block = nil
    elseif op == "congress" then W.block = nil
    else return request(me, op, p) end
end
"""


def decide(civ, block):
    civ.execute("AddEnemy(10, 15); AddCityState(6, 15);" + DECISIONS)
    clicks(civ, 2)
    civ.eval("Run")(3)
    turn = civ.eval("W.turn")
    civ.execute(f"W.block = {block}")
    civ.eval("Run")(15)
    assert civ.eval("W.turn") > turn, [e for e in events(civ) if e["ev"] in ("blocked", "decide", "error")]


def test_gives_every_envoy(civ):
    civ.execute("TOKENS = 6")
    decide(civ, "20 + 1; TOKENS = 6")
    assert list(civ.eval("GIVEN").values()) == [2] * 6


@pytest.mark.parametrize("block", [22, 23, 24])
def test_decides_what_holds_up_the_turn(civ, block):
    decide(civ, block)
    if block == 22:
        assert civ.eval("CHOSEN") == 2       # Monumentality


def test_asks_the_player_when_the_game_does_not_take_the_decision(civ):
    civ.execute("AddEnemy(10, 15);" + DECISIONS + "Game.GetEras = nil")
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("W.block = 22")
    civ.eval("Run")(15)
    assert "집중 전략" in civ.eval("LABEL.StatusLabel")
    assert any(e["ev"] == "error" and "COMMEMORATION" in e["where"] for e in events(civ))


@pytest.mark.parametrize("ours", [True, False])
def test_ends_a_leaders_talk_whoever_has_the_turn(civ, ours):
    civ.execute("""AddEnemy(10, 15)
    SESSION, OPEN = 5, true
    ContextPtr = ContextPtr or {}
    ContextPtr.LookUpControl = function(_, path) return { IsHidden = function() return not (OPEN and path == "/InGame/DiplomacyActionView") end } end
    DiplomacyManager.FindOpenSessionID = function(_, id) return id == 1 and SESSION or -1 end
    DiplomacyManager.AddResponse = function() end
    DiplomacyManager.CloseSession = function(id) if id == SESSION then SESSION, OPEN = -1, false end end
    """ + ("" if ours else "Players[0].IsTurnActive = function() return false end"))
    clicks(civ, 2)
    civ.eval("Run")(1)
    assert civ.eval("OPEN")                  # long enough to be seen
    civ.eval("Run")(3)
    assert not civ.eval("OPEN")


@pytest.mark.parametrize("enemy, raze", [((10, 15), False), ((11, 8), True)])
def test_razes_a_city_it_could_not_hold(civ, enemy, raze):
    # Greece v21: the city at 20,14 broke away twice, each time after a hard fight for it.
    civ.execute(f"""CityDestroyDirectives = {{ RAZE = 3 }}; CityManager.CanStartCommand = function() return true end
    AddEnemy{enemy}
    local taken = {{ GetX = function() return 11 end, GetY = function() return 6 end, GetID = function() return 9 end }}
    local cities = Players[0].GetCities
    Players[0].GetCities = function(self) local c = cities(self); c.GetNextCapturedCity = function() return taken end return c end""")
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("W.block = 12")
    civ.eval("Run")(3)
    assert civ.eval("W.kept") == (3 if raze else 2)


def test_picks_the_attacking_promotion(civ):
    civ.execute("""GameInfo.UnitPromotions = { [77] = { UnitPromotionType = "PROMOTION_TORTOISE" }, [78] = { UnitPromotionType = "PROMOTION_BATTLECRY" } }""")
    assert civ.eval("BestPromotion({ 77, 78 })") == 78 and civ.eval("BestPromotion({ 5, 6 })") == 5


def test_no_arrows_at_a_fallen_city():
    # Greece v21, turn 46: three archers shot at a city with nothing left, and the soldier took a promotion.
    lua = battle_scene()
    lua.execute("CITY.health = 1; W1 = Put(0, 'UNIT_WARRIOR', -1, 0); W1.promo = true; W1.damage = 58; Put(0, 'UNIT_ARCHER', 2, 0); SimTurn()")
    assert lua.eval("SIM.won") and lua.eval("SIM.stats.city[1]") == 1


@pytest.mark.parametrize("enemy, item", [((10, 15), "UNIT_SETTLER"), ((9, 9), "UNIT_WARRIOR")])
def test_a_second_city_before_the_army(civ, enemy, item):
    # Greece v22: one city against two or three; from turn 39 on it took more damage than it dealt.
    civ.execute(f"AddEnemy{enemy}; AddUnit(3, 'UNIT_WARRIOR', 5, 6); AddUnit(4, 'UNIT_WARRIOR', 6, 6); W.turn = 8")
    clicks(civ, 2)
    civ.eval("Run")(5)
    assert next(e for e in events(civ) if e["ev"] == "production")["item"] == item


def test_waits_for_movement_that_comes_back_late(civ):
    # Greece v22, turn 31: a new era, nobody could move yet, and the turn was ended.
    civ.execute("AddEnemy(10, 15)")
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("W.lag = 4.5")
    civ.eval("Run")(15)
    ends = [e["seconds"] for e in events(civ) if e["ev"] == "end_turn"]
    assert ends[-1] >= 4.5 and any(e["ev"] == "moves_late" for e in events(civ))


@pytest.mark.parametrize("guards, state, target", [(5, (6, 10), "10,15"), (9, (6, 9), "6,9"), (9, (9, 11), "10,15")])
def test_goes_for_another_city_only_with_good_reason(civ, guards, state, target):
    # Greece v23, turn 31: a few guards (needed 9), and the army at the gates turned round for a city-state that
    # would have broken away at once. It came back on turn 55.
    clicks(civ, 2)
    civ.eval("Run")(3)                       # our first city
    civ.execute(f"AddEnemy(10, 15); AddCityState{state}; W.turn = 14; for i = 0, {guards - 1} do AddEnemyUnit(8 + i % 5, 16 + math.floor(i / 5)) end")
    civ.eval("Run")(5)
    assert [e["at"] for e in events(civ) if e["ev"] == "target"][-1] == target


TRADE = """
UnitOperationTypes.PARAM_X0, UnitOperationTypes.PARAM_Y0, UnitOperationTypes.PARAM_X1, UnitOperationTypes.PARAM_Y1 = 31, 32, 33, 34
UnitOperationTypes.MAKE_TRADE_ROUTE = "trade"
ROUTES = {}
Players[0].GetTrade = function() return { GetNumOutgoingRoutes = function() return #ROUTES end, GetOutgoingRouteCapacity = function() return 1 end } end
local can, request = UnitManager.CanStartOperation, UnitManager.RequestOperation
UnitManager.CanStartOperation = function(u, op, a, p, b) if op == "trade" then return #ROUTES == 0 and (p[31] ~= u:GetX() or p[32] ~= u:GetY()) end return can(u, op, a, p, b) end
UnitManager.RequestOperation = function(u, op, p) if op == "trade" then ROUTES[1] = p[31] .. "," .. p[32]; u.moves = 0; u.ready = false else return request(u, op, p) end end
"""


def test_sends_traders_to_a_city_state_at_peace(civ):
    civ.execute("AddEnemy(10, 15); AddCityState(6, 15); AddUnit(9, 'UNIT_TRADER', 5, 5);" + TRADE)
    assert not civ.eval("WantsTrader(Players[0])")
    clicks(civ, 2)
    civ.eval("Run")(8)
    assert civ.eval("ROUTES[1]") == "6,15", orders(civ, "trade")


def test_wants_a_trader_for_a_free_route(civ):
    civ.execute(TRADE)
    assert civ.eval("WantsTrader(Players[0])")


@pytest.mark.parametrize("war", [True, False])
def test_only_soldiers_while_the_attack_is_on(civ, war):
    # Greece v24, turns 43 to 53: two monuments, a settler, builders and a ram while the army bled at the gates.
    army(civ, 14)
    civ.execute("W.war = true; W.turn = 40; PlanOpening = function() end")
    civ.execute("for i = 2, #UNITS do UNITS[i].x, UNITS[i].y = 5 + i % 4, 10 + math.floor(i / 4) % 3 end")
    clicks(civ, 2)
    civ.eval("Run")(3)
    assert civ.eval("AttackIsOn(Players[0])")
    if not war:
        civ.execute("AttackIsOn = function() return false end")
    row = civ.eval("(PlanProduction(Players[0], { CanProduce = function() return true end }))")
    kind = row["UnitType"] or row["BuildingType"]
    assert (kind in ("UNIT_WARRIOR", "UNIT_ARCHER", "UNIT_SPEARMAN", "UNIT_SWORDSMAN", "UNIT_HORSEMAN")) == war, kind


def test_goes_for_the_capital_when_it_is_nearer_than_the_city_picked_before(civ):
    # Poland v25: (33,15) was seen on turn 30, the capital only on turn 40, one tile nearer.
    army(civ, 6)
    civ.execute("""
        AddEnemy(10, 15)
        ENEMY_CITIES[2] = { GetX = function() return 11 end, GetY = function() return 18 end, GetDistrictID = function() return 7 end,
            IsOriginalCapital = function() return false end }
        W.turn = 40
        IsFar = function() return true end
        CAPITAL, STEP = FindCapital, FindStep
        FindCapital = function() return NearestCity(function(p, city) return city == ENEMY_CITIES[2] end) end
        FindStep = function() return nil end
    """)
    clicks(civ, 2)
    civ.eval("Run")(3)
    assert [e["at"] for e in events(civ) if e["ev"] == "target"] == ["11,18"]
    civ.execute("FindCapital, FindStep = CAPITAL, STEP")
    civ.eval("Run")(3)
    assert [e["at"] for e in events(civ) if e["ev"] == "target"] == ["11,18", "10,15"]


@pytest.mark.parametrize("income, first", [(0, "POLICY_CONSCRIPTION"), (12, "POLICY_URBAN_PLANNING")])
def test_an_army_without_income_gets_conscription(civ, income, first):
    army(civ, 7)
    civ.execute(f"""Players[0].GetTreasury = function() return {{ GetGoldBalance = function() return 0 end,
            GetGoldYield = function() return {income} + 8 end, GetTotalMaintenance = function() return 8 end }} end""")
    assert civ.eval("PolicyPriority()[1]") == first


@pytest.mark.parametrize("rider, name", [(True, "POLICY_MANEUVER"), (False, "POLICY_AGOGE")])
def test_cavalry_civs_get_the_cavalry_policy(civ, rider, name):
    civ.execute(f"IsRider = function() return {str(rider).lower()} end")
    assert name in list(civ.eval("PolicyPriority()").values())


@pytest.mark.parametrize("known", [False, True])
def test_a_guarded_city_state_is_left_only_for_a_known_rival(civ, known):
    # Poland v25 left a city-state at three guards and stood before an American capital without walls on turn 45;
    # v26 to v31 took the city-state first and came to walls 20 turns later.
    army(civ, 7)
    civ.execute("UNITS[1].x, UNITS[1].y = 0, 0; AddEnemy(11, 19); AddCityState(9, 14); W.turn = 24")
    civ.execute(f"""
        local realTarget, realOutlook = AsTarget, CityOutlook
        AsTarget = function(p, x, y, city)
            local t = realTarget(p, x, y, city)
            if t and p:IsMajor() then t.sure = {str(known).lower()} end      -- the way there has been seen
            return t
        end
        CityOutlook = function(t) local o = realOutlook(t); if o and t.minor and MORE then o.needed = 9 end; return o end
    """)
    clicks(civ, 2)
    civ.eval("Run")(3)
    assert [e["at"] for e in events(civ) if e["ev"] == "target"] == ["9,14"]
    civ.execute("MORE = true")
    civ.eval("Run")(4)
    assert [e["at"] for e in events(civ) if e["ev"] == "target"] == ["9,14"] + ["11,19"] * known


@pytest.mark.parametrize("rider, unit", [(True, "UNIT_HEAVY_CHARIOT"), (False, "UNIT_WARRIOR")])
def test_riders_build_chariots_until_walls_stand(rider, unit):
    lua = battle_scene()
    lua.execute(f"""
        SIM.turn, CITY.walls = 30, 0; IsRider = function() return {str(rider).lower()} end
        ExpectsWalls = function() return true end
    """)
    lua.execute("""
        local warrior = GameInfo.Units["UNIT_WARRIOR"]
        local chariot = { UnitType = "UNIT_HEAVY_CHARIOT", FormationClass = warrior.FormationClass, Combat = 28, Cost = 32, PromotionClass = "PROMOTION_CLASS_HEAVY_CAVALRY" }
        GameInfo = setmetatable({ Units = setmetatable({}, { __index = GameInfo.Units, __call = function()
            local i = 0; return function() i = i + 1; return ({ warrior, chariot })[i] end end }) }, { __index = GameInfo })
        BEST = BestMilitary(function() return true end)
    """)
    assert lua.eval("BEST.UnitType") == unit


@pytest.mark.parametrize("gold, bought", [(200, True), (100, False)])
def test_spends_idle_gold_on_what_it_can_afford(civ, gold, bought):
    # Poland v31 kept 200 to 260 gold from turn 74 to 91, because a crossbowman cost more.
    clicks(civ, 2)
    civ.eval("Run")(2)           # the settler founds a city
    civ.execute("AddEnemy(10, 15)")
    civ.execute(f"""
        local player = Players[0]
        player.GetTreasury = function() return {{ GetGoldBalance = function() return {gold} end }} end
        BestMilitary = function(can)
            if can(GameInfo.Units["UNIT_SPEARMAN"]) then return GameInfo.Units["UNIT_SPEARMAN"] end
            return can(GameInfo.Units["UNIT_WARRIOR"]) and GameInfo.Units["UNIT_WARRIOR"] or nil
        end
        WantsRanged, WantsRam, WantsBuilder, WantsSettler = function() end, function() end, function() end, function() end
        local spear = GameInfo.Units["UNIT_SPEARMAN"].Hash
        for _, city in player:GetCities():Members() do city.GetBuildQueue = function() return {{ CanProduce = function() return true end }} end end
        CityManager.CanStartCommand = function(_, _, p) return p[1] ~= spear end
        PLAN = PlanPurchase(player)
    """)
    assert civ.eval("PLAN and PLAN.row.UnitType") == ("UNIT_WARRIOR" if bought else None)


def closed_land(civ):
    """The enemy city at (10,15) in the middle of a wide country of its own."""
    army(civ, 8)
    civ.execute("""
        W.turn = 40
        for x = 0, 25 do for y = 9, 25 do OWNED[x .. "," .. y] = 1 end end
    """)


def test_gathers_in_front_of_the_border_of_the_enemy(civ):
    # Poland v26: the only free land near the city lay behind the enemy's country, and 20 units got stuck on the way there.
    closed_land(civ)
    civ.execute('OWNED["10,19"], OWNED["10,20"], OWNED["9,19"] = nil, nil, nil')
    clicks(civ, 2)
    civ.eval("Run")(3)
    rally = next(e for e in events(civ) if e["ev"] == "rally")
    assert rally["y"] == 8


def test_an_army_that_stands_still_attacks_from_there(civ):
    army(civ, 9)
    civ.execute("""
        FindRally = function() return { x = 0, y = 15 } end    -- out of reach
        PlanStep = function() return nil end
        W.turn = 40
    """)
    clicks(civ, 2)
    for turn in range(41, 48):
        civ.execute(f"W.turn = {turn}")
        civ.eval("Run")(8)
    stuck = [e["turn"] for e in events(civ) if e["ev"] == "stuck"]
    assert stuck and 43 <= stuck[0] <= 46
    assert [e for e in events(civ) if e["ev"] == "phase" and e["assault"]]


def test_a_new_government_gets_every_policy_card_again(civ):
    # Greece v25 and Poland v26: the slots still read as filled, but the upkeep discount was gone after Oligarchy.
    civ.execute("W.slots[0], W.slots[1], W.cost = 0, 2, 0; W.gov, W.govOpen = 0, true")
    clicks(civ, 2)
    civ.eval("Run")(8)
    assert [e for e in events(civ) if e["ev"] == "government"]
    asked = [e["items"].split() for e in events(civ) if e["ev"] == "policy"]
    assert len(asked) == 1 and len(asked[0]) == 2


@pytest.mark.parametrize("walls_there, at", [(50, "10,15"), (0, "11,18")])
def test_a_walled_capital_is_left_only_for_a_city_without_walls(civ, walls_there, at):
    # Poland v27: both had walls, and the army marched past the capital to the lesser city.
    army(civ, 6)
    civ.execute(f"""
        AddEnemy(10, 15)
        ENEMY_CITIES[2] = {{ GetX = function() return 11 end, GetY = function() return 18 end, GetDistrictID = function() return 7 end,
            IsOriginalCapital = function() return false end }}
        W.turn, W.walls, W.war = 40, 50, true
        IsFar = function() return true end
        CountRams = function() return 1 end
        local real = CityOutlook
        CityOutlook = function(t)
            local o = real(t)
            if o then o.needed, o.walls = 8, t.city == ENEMY_CITIES[2] and {walls_there} or 50 end
            return o
        end
        CAPITAL, STEP = FindCapital, FindStep
        FindCapital = function() return NearestCity(function(p, city) return city == ENEMY_CITIES[2] end) end
        FindStep = function() return nil end
    """)
    clicks(civ, 2)
    civ.eval("Run")(3)
    civ.execute("FindCapital, FindStep = CAPITAL, STEP")
    civ.eval("Run")(3)
    assert [e["at"] for e in events(civ) if e["ev"] == "target"][-1] == at


def test_explorers_look_for_the_capital_near_the_cities_they_know(civ):
    # Poland v27 saw an American city on turn 35 and the capital three tiles from it on turn 68.
    civ.execute("W.lesser = true; AddEnemy(10, 15); W.turn = 30; UNITS[2].x, UNITS[2].y = 3, 3")
    def goal():
        civ.execute("m = {FindExplorePlot(UNITS[2])}")
        return civ.eval("Map.GetPlotDistance(m[1], m[2], 10, 15)")
    near = goal()
    assert near <= 3, near


@pytest.mark.parametrize("kind, n, goes", [("UNIT_ARCHER", 6, True), ("UNIT_ARCHER", 3, False), ("UNIT_CATAPULT", 2, True)])
def test_archers_and_catapults_attack_walls_without_a_ram(kind, n, goes):
    # Poland v28: 36 units stood before 50 points of wall for 17 turns, because the ram was gone.
    lua = battle_scene()
    lua.execute("CITY.walls = 50; SIM.noRam, SIM.wallTurn = true, 1")
    lua.execute(f"""
        for i = 1, 8 do Put(0, "UNIT_WARRIOR", -4 - i % 2, i - 4) end
        for i = 1, {n} do Put(0, "{kind}", -5, i - 3) end
    """)
    lua.execute("SHOTS = Firepower(Players[0]); BREACH = CanBreach(Players[0])")
    assert lua.eval("BREACH") == goes


@pytest.mark.parametrize("walls, ram, item", [(50, False, "UNIT_CATAPULT"), (50, True, "UNIT_BATTERING_RAM"), (0, False, None)])
def test_catapults_where_no_ram_is_to_be_had(walls, ram, item):
    lua = battle_scene()
    lua.execute(f"""
        CITY.walls, SIM.turn = {walls}, 60
        for i = 1, 8 do Put(0, "UNIT_WARRIOR", -4 - i % 2, i - 4) end
        PlanOpening, WantsSettler = function() end, function() return false end
        BUILT = PlanProduction(Players[0], {{ CanProduce = function(_, hash) return {str(ram).lower()} or hash ~= GameInfo.Units["UNIT_BATTERING_RAM"].Hash end }})
    """)
    built = lua.eval("BUILT.UnitType")
    built = "UNIT_CATAPULT" if built == "UNIT_TREBUCHET" else built       # any engine will do
    assert built == item if item else built not in ("UNIT_CATAPULT", "UNIT_BATTERING_RAM")


def test_does_not_wait_for_ever_for_the_last_soldiers(civ):
    army(civ, 9)
    place(civ, *AT_RALLY, (5, 10), (5, 12), (7, 12))
    civ.execute("""
        W.turn = 40
        local real = CityOutlook
        CityOutlook = function(t) local o = real(t); if o then o.needed = 18 end; return o end
        StoodStill = function() return 0 end
    """)
    clicks(civ, 2)
    for turn in range(40, 62):
        civ.execute(f"W.turn = {turn}")
        civ.eval("Run")(4)
    war = [e["turn"] for e in events(civ) if e["ev"] == "phase" and e["assault"]]
    assert war and 50 <= war[0] <= 56, war


def test_leaves_room_below_the_limit_of_200_locals():
    # v29 had 193 and its button never appeared in the game.
    text, n = (MOD / "SpeedrunBot.lua").read_text(), 0
    for line in text.splitlines():
        if line.startswith("local "):
            n += 1 if line.startswith("local function") else len(line[6:].split("=")[0].split("--")[0].split(","))
    assert n <= 130, n


def test_goes_straight_on_to_the_capital_when_it_turns_up(civ):
    # Poland v30: at war since a moment, the capital came into sight and the ten who were there were called off.
    army(civ, 10)
    place(civ, *AT_RALLY, (5, 10), (5, 12), (7, 12), (6, 13))
    clicks(civ, 2)
    civ.eval("Run")(6)
    assert civ.eval("W.war")
    civ.execute("""
        local real = FindTarget
        FindTarget = function()
            local t = real(); if not t then return t end
            local o = {}; for k, v in pairs(t) do o[k] = v end
            o.x = o.x - 1; return o
        end
    """)
    civ.eval("Run")(3)
    changed = [e for e in events(civ) if e["ev"] == "target"]
    assert changed[-1].get("carry_on") is True
    assert not [e for e in events(civ) if e["ev"] == "phase" and not e["assault"]]


def test_the_wounded_stay_and_heal_on_a_flood_plain(civ):
    # Poland v30: a chariot with 29 health walked to and fro between two plots from turn 50 to 64 and never healed.
    civ.execute("""
        GameInfo.Features = { [3] = { FeatureType = 'FEATURE_FLOODPLAINS' } }
        FEATURES["6,10"] = 3
        AddUnit(40, "UNIT_WARRIOR", 6, 10)
        UNIT = Players[0]:GetUnits():FindID(40)
        Explores = function() return false end
    """)
    healthy = civ.eval("PlanEvade(UNIT) ~= nil")
    civ.execute("""
        for i = 1, 60 do
            local name, value = debug.getupvalue(PlanEvade, i)
            if name == "m_healing" then value[40] = true end
        end
    """)
    assert healthy and not civ.eval("PlanEvade(UNIT) ~= nil")


GROWTH = """
    GROW_TURN, W.turn = 15, 20
    GOOD = function(x, y) return true end           -- grassland there, tundra elsewhere
    GameInfo.Yields = { YIELD_FOOD = { Index = 0 }, YIELD_PRODUCTION = { Index = 1 }, YIELD_GOLD = { Index = 2 }, YIELD_SCIENCE = { Index = 3 } }
    local function rows(list, key)
        local t = {}
        for i, r in ipairs(list) do r.Index = i - 1; r.Hash = 5000 + i + (key == "DistrictType" and 100 or key == "T" and 200 or 0); r.Name = r[key]; t[r[key]] = r; t[i - 1] = r end
        return setmetatable(t, { __call = function() local i = 0; return function() i = i + 1; return list[i] end end })
    end
    GameInfo.Districts = rows({ { DistrictType = "DISTRICT_CAMPUS" }, { DistrictType = "DISTRICT_ENCAMPMENT" }, { DistrictType = "DISTRICT_SEOWON" } }, "DistrictType")
    GameInfo.Buildings = rows({ { BuildingType = "BUILDING_MONUMENT" }, { BuildingType = "BUILDING_LIBRARY" }, { BuildingType = "BUILDING_BARRACKS" } }, "BuildingType")
    GameInfo.UnitCommands = rows({ { T = "UNITCOMMAND_ACTIVATE_GREAT_PERSON" } }, "T")
    CityOperationTypes.PARAM_DISTRICT_TYPE, CityOperationTypes.PARAM_X, CityOperationTypes.PARAM_Y = 11, 12, 13
    CityOperationResults = { PLOTS = 1 }
    PLOTS = { 6 * 20 + 5, 6 * 20 + 6 }
    CityManager.GetOperationTargets = function() return { PLOTS } end
    BUILT, BROKEN, SENT = {}, {}, {}
    CityManager.RequestOperation = function(c, _, p) SENT[#SENT + 1] = { unit = p[1], building = p[2], district = p[11], x = p[12], y = p[13] }; c.prod = p[1] or p[2] or p[11] end
    local byIndex = Map.GetPlotByIndex
    Map.GetPlotByIndex = function(i)
        local p = byIndex(i)
        function p.GetYield(_, y) return y == 0 and (GOOD(p.GetX(), p.GetY()) and 3 or 1) or 0 end
        function p.IsCoastalLand() return false end
        function p.IsFreshWater() return GOOD(p.GetX(), p.GetY()) end
        function p.GetAdjacencyYield(_, _, _, _, y) return y == 3 and i == PLOTS[2] and 3 or 0 end
        return p
    end
    function Equip()
        for _, c in Players[0]:GetCities():Members() do
            c.GetDistricts = function() return { HasDistrict = function(_, i) return BUILT[GameInfo.Districts[i].DistrictType] or false end,
                IsPillaged = function(_, i) return BROKEN[GameInfo.Districts[i].DistrictType] or false end } end
            c.GetBuildings = function() return { HasBuilding = function(_, i) return BUILT[GameInfo.Buildings[i].BuildingType] or false end,
                IsPillaged = function(_, i) return BROKEN[GameInfo.Buildings[i].BuildingType] or false end } end
            c.GetBuildQueue = function() return { GetCurrentProductionTypeHash = function() return c.prod end, CanProduce = function(_, hash)
                for name in pairs(BUILT) do local r = GameInfo.Districts[name] or GameInfo.Buildings[name]; if r and r.Hash == hash then return BROKEN[name] or false end end
                return hash ~= GameInfo.Districts.DISTRICT_SEOWON.Hash or SEOUL or false end } end
        end
    end
"""


def growing(civ, soldiers=5):
    """One city at (5,5) and an army; the rival has not been found."""
    clicks(civ, 2)
    civ.eval("Run")(2)
    civ.execute(GROWTH)
    for i in range(soldiers):
        civ.execute(f'AddUnit({30 + i}, "UNIT_WARRIOR", {i}, 1)')
    civ.execute("Equip(); m_test = FindTarget(); Fire('LocalPlayerTurnBegin'); CITIES[1].prod = 0")


def plan(civ):
    civ.execute("ROW, KIND, PLOT = PlanProduction(Players[0], CITIES[1]:GetBuildQueue(), CITIES[1])")
    return civ.eval("ROW.UnitType or ROW.BuildingType or ROW.DistrictType")


def test_grows_when_no_rival_is_near(civ):
    growing(civ)
    civ.eval("Run")(1)
    assert civ.eval("IsGrowing()") and civ.eval("FindTarget()") is None
    assert [e["on"] for e in events(civ) if e["ev"] == "growth"] == [True]


@pytest.mark.parametrize("turn, city, on", [(20, (10, 15), False), (20, (18, 19), True), (40, (10, 15), True)])
def test_rushes_only_what_is_near_and_known_early(civ, turn, city, on):
    clicks(civ, 2)
    civ.eval("Run")(2)
    civ.execute(f"GROW_TURN, W.turn = 15, 20; RUSH_DISTANCE = 12; Fire('LocalPlayerTurnBegin'); FindTarget(); AddEnemy{city}; W.turn = {turn}; Fire('LocalPlayerTurnBegin'); m = FindTarget()")
    assert civ.eval("IsGrowing()") == on


def test_growth_ends_with_an_army_and_crossbows(civ):
    growing(civ, 10)
    assert civ.eval("IsGrowing()")
    civ.execute("""
        AddEnemy(18, 19)
        GameInfo.Technologies.TECH_MACHINERY = { Index = 99 }
        local techs = Players[0]:GetTechs()
        Players[0].GetTechs = function() techs.HasTech = function(_, i) return i == 99 end; return techs end
        Fire('LocalPlayerTurnBegin')
    """)
    civ.eval("FindTarget()")
    assert not civ.eval("IsGrowing()") and [e["why"] for e in events(civ) if e["ev"] == "growth"] == ["far", "strong"]


def test_settler_walks_to_good_land_and_founds_there(civ):
    # Poland v32 founded on the first plot allowed: rows 0 and 4 at the edge of the map, in the tundra.
    growing(civ)
    civ.execute("""
        GOOD = function(x, y) return x >= 10 and y >= 8 end
        m_none = nil; Fire('LocalPlayerTurnBegin')
        AddUnit(60, "UNIT_SETTLER", 9, 5); SETTLER = Players[0]:GetUnits():FindID(60)
        SITE, WORTH = FindCitySite(SETTLER); FIRST = PlanUnit(SETTLER, 0).name
    """)
    assert civ.eval("SITE.GetX()") >= 10 and civ.eval("SITE.GetY()") >= 8 and civ.eval("WORTH") >= 14
    assert civ.eval("FIRST") == "move"
    civ.execute("SETTLER.x, SETTLER.y = SITE.GetX(), SITE.GetY(); THEN = PlanUnit(SETTLER, 0).name")
    assert civ.eval("THEN") == "found_city"


@pytest.mark.parametrize("good, wanted", [("true", True), ("false", False)])
def test_no_settlers_for_the_tundra(civ, good, wanted):
    growing(civ)
    civ.execute(f"GOOD = function() return {good} end; Fire('LocalPlayerTurnBegin')")
    assert civ.eval("WantsSettler(Players[0])") == wanted


def test_growing_city_builds_campus_library_and_encampment(civ):
    growing(civ, 2)
    civ.execute("WantsSettler, WantsBuilder, WantsTrader = function() return false end, function() return false end, function() return false end")
    done = []
    for _ in range(6):
        item = plan(civ)
        done.append(item)
        if item.startswith("UNIT"):
            for i in range(3):
                civ.execute(f'AddUnit({70 + i}, "UNIT_WARRIOR", {i}, 3)')
        else:
            civ.execute(f'BUILT["{item}"] = true')
    assert done == ["BUILDING_MONUMENT", "DISTRICT_CAMPUS", "BUILDING_LIBRARY", "UNIT_ARCHER", "DISTRICT_ENCAMPMENT", "BUILDING_BARRACKS"]


def test_campus_goes_where_the_neighbours_help(civ):
    growing(civ)
    civ.execute("""WantsSettler, WantsBuilder = function() return false end, function() return false end
        BUILT.BUILDING_MONUMENT = true""")
    civ.eval("Run")(8)
    sent = civ.eval("SENT[1]")
    assert (sent["district"], sent["x"], sent["y"]) == (civ.eval("GameInfo.Districts.DISTRICT_CAMPUS.Hash"), 6, 6)
    assert report.summarise(events(civ))["errors"] == []


def test_uses_the_district_of_its_own_civ(civ):
    growing(civ)
    civ.execute("""WantsSettler, WantsBuilder = function() return false end, function() return false end
        BUILT.BUILDING_MONUMENT, SEOUL = true, true
        GameInfo.DistrictReplaces = function() local list = { { CivUniqueDistrictType = "DISTRICT_SEOWON", ReplacesDistrictType = "DISTRICT_CAMPUS" } }
            local i = 0; return function() i = i + 1; return list[i] end end""")
    assert plan(civ) == "DISTRICT_SEOWON"


def test_city_mends_what_was_pillaged_first(civ):
    growing(civ)
    civ.execute("BUILT.DISTRICT_CAMPUS, BROKEN.DISTRICT_CAMPUS = true, true")
    assert plan(civ) == "DISTRICT_CAMPUS" and civ.eval("PLOT") is None


def test_builder_repairs_a_wrecked_farm(civ):
    clicks(civ, 2)
    civ.eval("Run")(2)
    civ.execute('OWNED["6,6"], FARMS["6,6"], PILLAGED["6,6"] = 0, 1, true; AddUnit(40, "UNIT_BUILDER", 6, 6)')
    civ.eval("Run")(3)
    assert "repair" in requests(civ) and not civ.eval('PILLAGED["6,6"]')
    assert civ.eval("PlotValue(Map.GetPlot(6, 6))") is None


def test_recruits_whoever_can_be_had(civ):
    civ.execute("GREAT = { { Individual = 0, may = true }, { Individual = 5, may = false } }")
    clicks(civ, 2)
    civ.eval("Run")(3)
    assert requests(civ).count("recruit") == 1
    assert [(e["who"], e["class"]) for e in events(civ) if e["ev"] == "recruit"] == [("GREAT_PERSON_INDIVIDUAL_SUN_TZU", "GREAT_PERSON_CLASS_GENERAL")]


def test_scientist_goes_to_the_campus_and_is_used(civ):
    growing(civ)
    civ.execute("""
        AddUnit(50, "UNIT_GREAT_SCIENTIST", 5, 5); G = Players[0]:GetUnits():FindID(50)
        local info = UnitInfo
        UnitInfo = function(u) if u == G then return { UnitType = "UNIT_GREAT_SCIENTIST", Combat = 0, FormationClass = "FORMATION_CLASS_CIVILIAN" } end; return info(u) end
        G.GetGreatPerson = function() return { GetActivationHighlightPlots = function() return { 8 * 20 + 5 } end } end
        USE = GameInfo.UnitCommands.UNITCOMMAND_ACTIVATE_GREAT_PERSON.Hash
        local may = UnitManager.CanStartCommand
        UnitManager.CanStartCommand = function(u, c, ...) if c == USE then return u.x == 5 and u.y == 8 end; return may(u, c, ...) end
        FIRST = PlanUnit(G, 0); G.y = 8; THEN = PlanUnit(G, 0)
    """)
    assert civ.eval("FIRST.name") == "great_move"
    assert civ.eval("THEN.name") == "great" and civ.eval("THEN.command == USE")


def test_no_building_before_its_technology(civ):
    # Poland v33, turn 65: CanProduce said yes to a university without Education, and production stood still.
    growing(civ)
    civ.execute("""WantsSettler, WantsBuilder = function() return false end, function() return false end
        for _, n in ipairs({ "BUILDING_MONUMENT", "DISTRICT_CAMPUS", "DISTRICT_ENCAMPMENT", "BUILDING_LIBRARY" }) do BUILT[n] = true end
        GameInfo.Buildings.BUILDING_BARRACKS.PrereqTech = "TECH_MASONRY" """)
    for i in range(4):
        civ.execute(f'AddUnit({70 + i}, "UNIT_WARRIOR", {i}, 3)')
    assert plan(civ).startswith("UNIT")


def test_a_refused_item_does_not_hold_up_the_city(civ):
    growing(civ)
    civ.execute("""WantsSettler, WantsBuilder = function() return false end, function() return false end
        EndTurnBlockingTypes.ENDTURN_BLOCKING_PRODUCTION = 99; W.block = 99
        CityManager.RequestOperation = function(c, _, p)
            if p[2] ~= GameInfo.Buildings.BUILDING_MONUMENT.Hash then c.prod = p[1] or p[2] or p[11]; W.block = nil end end""")
    civ.eval("Run")(15)
    assert [e["item"] for e in events(civ) if e["ev"] == "refused"] == ["BUILDING_MONUMENT"]
    assert civ.eval("CITIES[1].prod == GameInfo.Districts.DISTRICT_CAMPUS.Hash")


@pytest.mark.parametrize("turn, soldier", [(40, False), (62, True)])
def test_soldiers_come_first_when_the_march_is_near(civ, turn, soldier):
    growing(civ, 6)
    civ.execute(f"""WantsSettler, WantsBuilder = function() return false end, function() return false end
        W.turn = {turn}""")
    assert plan(civ).startswith("UNIT") == soldier


@pytest.mark.parametrize("people, wanted", [(1, False), (5, True)])
def test_no_more_fields_than_people(civ, people, wanted):
    growing(civ)
    civ.execute(f"""CITIES[1].people = {people}
        for x = 3, 8 do OWNED[x .. ",7"] = 0; if x < 6 then FARMS[x .. ",7"] = 1 end end""")
    assert civ.eval("WantsBuilder(Players[0])") == wanted


def test_a_new_city_leaves_builders_to_the_others(civ):
    growing(civ)
    civ.execute("""WantsSettler, WantsBuilder = function() return false end, function() return true end
        CountCities = function() return 2 end; CITIES[1].people = 1""")
    assert plan(civ) == "BUILDING_MONUMENT"
    civ.execute("CITIES[1].people = 3")
    assert plan(civ) == "UNIT_BUILDER"


BROKE = """
    Players[0].GetTreasury = function() return { GetGoldBalance = function() return 0 end, GetGoldYield = function() return 5 end,
        GetTotalMaintenance = function() return 15 end } end
"""


def marching(civ, soldiers=5):
    """The growth phase is over; the capital at (18,18) lies behind a lesser city at (12,12)."""
    growing(civ, soldiers)
    civ.execute("""
        PlayersVisibility[0].IsRevealed = function() return true end
        AddEnemy(18, 18)
        local capital, p = ENEMY_CITIES[1], nil
        W.lesser = true; AddEnemy(12, 12); W.lesser = nil
        local first = ENEMY_CITIES[1]
        first.IsOriginalCapital = function() return false end
        capital.IsOriginalCapital = function() return true end
        ENEMY_CITIES[1], ENEMY_CITIES[2] = first, capital
        GROW_UNTIL, RUSH_DISTANCE = 1, 5; Fire('LocalPlayerTurnBegin'); m = FindTarget(); Fire('LocalPlayerTurnBegin')
    """)


def test_no_soldiers_without_money(civ):
    growing(civ, 2)
    civ.execute("WantsSettler, WantsBuilder = function() return false end, function() return false end; BUILT.BUILDING_MONUMENT = true")
    civ.execute("W.turn = 65; GROW_UNTIL = 99")
    assert plan(civ).startswith("UNIT")
    civ.execute(BROKE)
    assert plan(civ) == "DISTRICT_CAMPUS"
    civ.execute("m_x = PlanPurchase(Players[0])")
    assert civ.eval("m_x") is None


def test_cities_grow_on_during_the_war(civ):
    marching(civ, 16)
    civ.execute("WantsSettler, WantsBuilder, WantsSiege = function() return false end, function() return false end, function() return false end")
    assert not civ.eval("IsGrowing()")
    assert plan(civ) == "BUILDING_MONUMENT"


def test_siege_engines_before_all_else_when_walls_stand(civ):
    marching(civ, 16)
    civ.execute("WantsSiege = function() return true end; BestSiege = function() return GameInfo.Units.UNIT_ARCHER end")
    assert plan(civ) == "UNIT_ARCHER"


def test_takes_the_city_in_front_of_the_capital_first(civ):
    marching(civ)
    assert (civ.eval("FindTarget().x"), civ.eval("FindTarget().y")) == (12, 12)


def test_a_queue_counts_as_gathered(civ):
    growing(civ)
    civ.execute("""U = Players[0]:GetUnits():FindID(30); R = { x = U.x + 6, y = U.y }
        A = Queued(U, R); W.turn = W.turn + 2; B = Queued(U, R); C = Queued(U, { x = U.x + 15, y = U.y })
        U.x = U.x + 1; D = Queued(U, R)""")
    assert [civ.eval(v) for v in "ABCD"] == [False, True, False, False]


GOVERNORS = """
    GameInfo.Governors = { { GovernorType = "GOVERNOR_THE_EDUCATOR", Hash = 501, Index = 1 }, { GovernorType = "GOVERNOR_THE_RESOURCE_MANAGER", Hash = 502, Index = 2 } }
    for _, r in ipairs(GameInfo.Governors) do GameInfo.Governors[r.GovernorType] = r end
    setmetatable(GameInfo.Governors, { __call = function() local i = 0; return function() i = i + 1; return GameInfo.Governors[i] end end })
    local list = {}
    GameInfo.GovernorPromotions = {}
    for i, n in ipairs({ "GOVERNOR_PROMOTION_EDUCATOR_CONNOISSEUR", "GOVERNOR_PROMOTION_EDUCATOR_RESEARCHER", "GOVERNOR_PROMOTION_EDUCATOR_GRANTS" }) do
        GameInfo.GovernorPromotions[n] = { GovernorPromotionType = n, Hash = 600 + i, Index = i }
        list[i] = { GovernorType = "GOVERNOR_THE_EDUCATOR", GovernorPromotion = n }
    end
    GameInfo.GovernorPromotionSets = function() local i = 0; return function() i = i + 1; return list[i] end end
    PlayerOperations.PROMOTE_GOVERNOR, PlayerOperations.PARAM_GOVERNOR_PROMOTION_TYPE = "promote_governor", 88
    TITLES, HAS, GOT, CITY_HAS = 1, { [501] = true }, {}, false
    Players[0].GetGovernors = function() return { CanAppoint = function() return TITLES > 0 end, HasGovernor = function(_, h) return HAS[h] or false end,
        CanEarnPromotion = function(_, g, p) return g == 501 and not GOT[p] end,
        GetGovernor = function() return { GetAssignedCity = function() return CITIES[1] end } end } end
    local ask = UI.RequestPlayerOperation
    UI.RequestPlayerOperation = function(me, op, p)
        if op == "promote_governor" then
            REQUESTS[#REQUESTS + 1] = op
            if not DEAF then GOT[600 + p[88]] = true; TITLES = TITLES - 1 end
        elseif op == "governor" then REQUESTS[#REQUESTS + 1] = op; HAS[502] = true; TITLES = TITLES - 1
        else ask(me, op, p) end
    end
    for _, c in ipairs(CITIES) do c.GetAssignedGovernor = function() return CITY_HAS and {} or nil end end
"""


def test_titles_promote_the_educator_first(civ):
    clicks(civ, 2)
    civ.eval("Run")(2)
    civ.execute(GOVERNORS + "TITLES = 3; Fire('LocalPlayerTurnBegin')")
    civ.eval("Run")(12)
    assert [e["item"].split("_")[-1] for e in events(civ) if e["ev"] == "governor_promotion"] == ["RESEARCHER", "CONNOISSEUR"]
    assert civ.eval("HAS[502]")          # the third title: somebody new, for a city without a governor


def test_no_new_governor_when_every_city_has_one(civ):
    clicks(civ, 2)
    civ.eval("Run")(2)
    civ.execute(GOVERNORS + "GOT[601], GOT[602], CITY_HAS = true, true, true; Fire('LocalPlayerTurnBegin')")
    civ.eval("Run")(8)
    assert civ.eval("GOT[603]") and not civ.eval("HAS[502]")


def test_a_refused_promotion_does_not_hold_up_the_game(civ):
    clicks(civ, 2)
    civ.eval("Run")(2)
    civ.execute(GOVERNORS + "DEAF = true; Fire('LocalPlayerTurnBegin')")
    civ.eval("Run")(15)
    assert civ.eval("HAS[502]")


def test_recruits_everybody_on_offer_in_one_turn(civ):
    civ.execute("""
        GREAT = { { Individual = 0, may = true }, { Individual = 5, may = true } }
        EndTurnBlockingTypes.ENDTURN_BLOCKING_CLAIM_GREAT_PERSON = 98; W.block = 98
        local ask = UI.RequestPlayerOperation
        UI.RequestPlayerOperation = function(id, op, p)
            if op == PlayerOperations.RECRUIT_GREAT_PERSON then
                for _, g in ipairs(GREAT) do if g.Individual == p[PlayerOperations.PARAM_GREAT_PERSON_INDIVIDUAL_TYPE] then g.may = false end end
                if not GREAT[1].may and not GREAT[2].may then W.block = nil end
                REQUESTS[#REQUESTS + 1] = "recruit"
                return
            end
            return ask(id, op, p)
        end
    """)
    clicks(civ, 2)
    turn = civ.eval("W.turn")
    civ.eval("Run")(6)
    got = [e for e in events(civ) if e["ev"] == "recruit"]
    assert len(got) == 2 and {e["turn"] for e in got} == {turn}


@pytest.mark.parametrize("known", [True, False])
@pytest.mark.parametrize("what, state, api, has, block", [
    ("research", "tech", "GetTechs", "HasTech", "ENDTURN_BLOCKING_RESEARCH"),
    ("civic", "civic", "GetCulture", "HasCivic", "ENDTURN_BLOCKING_CIVIC")])
def test_chooses_again_when_a_great_person_finished_it(civ, what, state, api, has, block, known):
    """The game goes on naming the old technology; either it is known already, or the game says that it waits."""
    clicks(civ, 2)
    civ.eval("Run")(3)
    before = requests(civ).count(what)
    civ.execute(f"""
        Fire('LocalPlayerTurnBegin'); W.{state} = 0
        PickByPriority = function(_, _, ok) for i = 0, 1 do if ok({{ Index = i }}) then
            return {{ Index = i, Hash = 1001 + i, TechnologyType = "T" .. i, CivicType = "C" .. i }} end end end
        local get = Players[0].{api}
        Players[0].{api} = function(self) local t = get(self); t.{has} = function(_, i) return {str(known).lower()} and i == 0 end; return t end
        EndTurnBlockingTypes.{block} = 97; W.block = {"nil" if known else 97}
    """)
    civ.eval("Run")(2)
    assert requests(civ).count(what) > before
    assert [e["done"] for e in events(civ) if e["ev"] == "needs_choice"] == [known]


def test_goes_on_towards_artillery_after_the_list(civ):
    growing(civ)
    civ.execute("""
        local list = { "TECH_SAILING", "TECH_BANKING", "TECH_PRINTING", "TECH_STEEL" }
        local rows = {}
        for i, n in ipairs(list) do rows[i] = { TechnologyType = n, Index = 50 + i, Hash = 950 + i }; rows[n] = rows[i] end
        GameInfo.Technologies = setmetatable(rows, { __call = function() local i = 0; return function() i = i + 1; return rows[i] end end })
        local needs = { { Technology = "TECH_BANKING", PrereqTech = "TECH_PRINTING" } }
        GameInfo.TechnologyPrereqs = function() local i = 0; return function() i = i + 1; return needs[i] end end
        TECHS = { HasTech = function() return false end, GetResearchCost = function(_, i) return i end,
            CanResearch = function(_, i) return i == rows.TECH_SAILING.Index or i == rows.TECH_PRINTING.Index end }
        NEXT = PlanResearch({ GetTechs = function() return TECHS end })
    """)
    assert civ.eval("NEXT.TechnologyType") == "TECH_PRINTING"


def test_crossbows_do_not_scout_during_the_war(civ):
    marching(civ, 0)
    civ.execute('GameInfo.Units.UNIT_ARCHER.Combat = 30; AddUnit(60, "UNIT_ARCHER", 5, 6); AddUnit(61, "UNIT_WARRIOR", 6, 6); FindGoal = function() end')
    civ.execute("A, B = Explores(Players[0]:GetUnits():FindID(60)), Explores(Players[0]:GetUnits():FindID(61))")
    assert not civ.eval("A") and civ.eval("B")


NARROW = """
    -- A road one plot wide: (5,6) behind, (6,7) in front, the city further on.
    BACK, FRONT = Players[0]:GetUnits():FindID(60), Players[0]:GetUnits():FindID(61)
    local can = UnitManager.CanStartOperation
    UnitManager.CanStartOperation = function(u, op, x, p) if op == "swap" then return ALLOWED ~= false end return can(u, op, x, p) end
    Field = function() return setmetatable({ [Map.GetPlot(5, 6):GetIndex()] = 9, [Map.GetPlot(6, 7):GetIndex()] = 8 }, nil) end
"""


@pytest.mark.parametrize("damage, allowed, swaps", [(70, True, True), (0, True, False), (70, False, False)])
def test_trades_places_with_the_wounded(civ, damage, allowed, swaps):
    marching(civ, 0)
    civ.execute('AddUnit(60, "UNIT_WARRIOR", 5, 6); AddUnit(61, "UNIT_WARRIOR", 6, 7)')
    civ.execute(f"Players[0]:GetUnits():FindID(61).GetDamage = function() return {damage} end; ALLOWED = {str(allowed).lower()}; UpdatePhase(Players[0])")
    civ.execute(NARROW)
    civ.execute("PLAN = Swap(BACK, { x = 12, y = 12 }); AGAIN = Swap(BACK, { x = 12, y = 12 })")
    assert (civ.eval("PLAN and PLAN.op") == "swap") == swaps
    assert not civ.eval("AGAIN")          # once a turn, or they would go round in circles


def test_no_swap_where_the_game_does_not_know_it(civ):
    marching(civ, 0)
    civ.execute('AddUnit(60, "UNIT_WARRIOR", 5, 6); AddUnit(61, "UNIT_WARRIOR", 6, 7)')
    civ.execute("Players[0]:GetUnits():FindID(61).GetDamage = function() return 70 end; UpdatePhase(Players[0])")
    civ.execute(NARROW + "UnitOperationTypes.SWAP_UNITS = nil")
    assert not civ.eval("Swap(BACK, { x = 12, y = 12 })")


def test_commercial_hub_before_more_soldiers_when_income_is_low(civ):
    growing(civ, 5)
    civ.execute("""
        WantsSettler, WantsBuilder, WantsTrader = function() return false end, function() return false end, function() return false end
        local i = #GameInfo.Districts + 1
        local hub = { DistrictType = "DISTRICT_COMMERCIAL_HUB", Index = i, Hash = 7000 }
        GameInfo.Districts.DISTRICT_COMMERCIAL_HUB = hub
        W.turn = 62; BUILT.BUILDING_MONUMENT, BUILT.BUILDING_LIBRARY, BUILT.BUILDING_MARKET = true, true, true
        HasDistrict = function(_, name) return name == "DISTRICT_CAMPUS" end
        DistrictPlot = function() return Map.GetPlot(6, 6) end
        Income = function() return GAIN end
        GAIN = 5
    """)
    assert plan(civ) == "DISTRICT_COMMERCIAL_HUB"
    civ.execute("GAIN = 20")
    assert plan(civ).startswith("UNIT")


def test_soldiers_in_production_count_against_the_income(civ):
    growing(civ, 5)
    civ.execute("""
        Income = function() return 1 end
        Players[0].GetTreasury = function() return { GetGoldBalance = function() return 15 end } end
        CITIES[1].prod = 0; FREE = IsBroke(Players[0])
        CITIES[1].prod = GameInfo.Units.UNIT_WARRIOR.Hash; BUSY = IsBroke(Players[0])
    """)
    assert not civ.eval("FREE") and civ.eval("BUSY")


def test_archers_in_the_queue_count_against_walls(civ):
    marching(civ, 0)
    for i in range(9):
        civ.execute(f'AddUnit({60 + i}, "UNIT_ARCHER", {i % 3}, {i // 3})')
    civ.execute("""
        CityOutlook = function() return { walls = 50, defence = 30, needed = 8, defenders = 0, district = nil } end
        LogSiege = function() end
        FindRally = function() return { x = 8, y = 8 } end          -- further away than the others may stand
        Queued = function() return true end
        for t = 70, 73 do W.turn = t; Fire('LocalPlayerTurnBegin'); UpdatePhase(Players[0]) end
    """)
    waits = [e for e in events(civ) if e["ev"] == "waiting"]
    assert waits and waits[-1]["shooters"] == 9 and waits[-1]["possible"]
    assert [e["assault"] for e in events(civ) if e["ev"] == "phase"] == [True]


GOVERNMENTS = """
    local rows = {}
    for i, n in ipairs({ "CHIEFDOM", "OLIGARCHY", "MONARCHY", "MERCHANT_REPUBLIC" }) do
        rows[i - 1] = { GovernmentType = "GOVERNMENT_" .. n, Index = i - 1, Hash = 1000 + i }; rows["GOVERNMENT_" .. n] = rows[i - 1] end
    GameInfo.Governments = rows
    OPEN, FREE, GOV = {}, true, 1
    CULTURE = { GetCurrentGovernment = function() return GOV end, IsGovernmentUnlocked = function(_, h) return OPEN[h] or false end,
        GetCostToUnlockPolicies = function() return FREE and 0 or 50 end, PolicyChangeMade = function() return false end }
    PLAYER = { GetCulture = function() return CULTURE end, GetUnits = function() return Players[0]:GetUnits() end,
        GetCities = function() return Players[0]:GetCities() end }
    local function has(u) return u and u.GovernmentType end
    function Next() return has(PlanGovernment(PLAYER)) end
"""


def test_takes_a_later_government_when_it_is_free(civ):
    civ.execute(GOVERNMENTS)
    assert civ.eval("Next()") is None
    civ.execute("OPEN[1003], OPEN[1004] = true, true")
    assert civ.eval("Next()") == "GOVERNMENT_MONARCHY"
    civ.execute("FREE = false")
    assert civ.eval("Next()") is None
    civ.execute("FREE, GOV = true, 3")          # never sideways or back
    assert civ.eval("Next()") is None


@pytest.mark.parametrize("throne", [False, True])
def test_foot_soldiers_keep_oligarchy_until_its_card_is_there(civ, throne):
    civ.execute(GOVERNMENTS)
    for i in range(4):
        civ.execute(f'AddUnit({40 + i}, "UNIT_WARRIOR", {i}, 1)')
    civ.execute(f"""
        GameInfo.Units.UNIT_WARRIOR.PromotionClass = "PROMOTION_CLASS_MELEE"
        OPEN[1003] = true; HasThrone = function() return {str(throne).lower()} end
    """)
    assert civ.eval("Next()") == ("GOVERNMENT_MONARCHY" if throne else None)


@pytest.mark.parametrize("foot, first", [(True, True), (False, False)])
def test_legacy_card_only_for_an_army_on_foot(civ, foot, first):
    civ.execute(f"""
        local rows = {{ {{ PolicyType = "POLICY_GOV_OLIGARCHY", Index = 7 }} }}
        GameInfo.Policies = setmetatable({{}}, {{ __call = function() local i = 0; return function() i = i + 1; return rows[i] end end }})
        CountFoot = function() return {4 if foot else 0} end
        LIST = PolicyPriority()
    """)
    names = list(civ.eval("LIST").values())
    assert "POLICY_GOV_OLIGARCHY" in names and (names[-1] != "POLICY_GOV_OLIGARCHY") == first


def test_builds_one_government_plaza_and_the_throne(civ):
    growing(civ, 5)
    civ.execute("""
        WantsSettler, WantsBuilder, WantsTrader = function() return false end, function() return false end, function() return false end
        W.turn = 50; BUILT.BUILDING_MONUMENT, BUILT.BUILDING_LIBRARY = true, true
        GROW_ARMY, INCOME_WANTED = 0, -99
        HAVE = { DISTRICT_CAMPUS = true }
        HasDistrict = function(_, name) return HAVE[name] or false end
        DistrictPlot = function() return Map.GetPlot(6, 6) end
        GameInfo.Districts.DISTRICT_GOVERNMENT = { DistrictType = "DISTRICT_GOVERNMENT", Index = 60, Hash = 7100 }
        GROW_ARM = 99; CountArmy = function() return 99 end
    """)
    assert plan(civ) == "DISTRICT_GOVERNMENT"
    civ.execute("HAVE.DISTRICT_GOVERNMENT = true")
    assert plan(civ) != "DISTRICT_GOVERNMENT"


def test_keeps_the_city_under_attack_as_its_target(civ):
    marching(civ)
    civ.execute("""
        GROW_ARCHERS = 0
        AtWarWith = function() return true end
        UpdatePhase(Players[0])
        CityOutlook = function() return { walls = 0, defence = 5, needed = 1, defenders = 0 } end
        for i = 1, 9 do AddUnit(80 + i, "UNIT_WARRIOR", 10 + i % 3, 9 + i % 2) end
        StoodStill = function() return 0 end
        Queued = function() return true end
        Fire('LocalPlayerTurnBegin'); UpdatePhase(Players[0])
        BEFORE = FindTarget()
        FIRST_CITY_GAIN = 99            -- as if our own crowd had made the way there longer
        Fire('LocalPlayerTurnBegin')
        AFTER = FindTarget()
    """)
    assert [e["assault"] for e in events(civ) if e["ev"] == "phase"] == [True]
    assert (civ.eval("BEFORE.x"), civ.eval("AFTER.x")) == (12, 12)


@pytest.mark.parametrize("seen, wants", [(True, False), (False, True)])
def test_engines_for_a_city_last_seen_without_walls(civ, seen, wants):
    marching(civ)
    civ.execute(f"X = WantsSiege(Players[0], {{ walls = 0, defence = 30, seen = {str(seen).lower()} }})")
    assert civ.eval("X") == wants


@pytest.mark.parametrize("walls, swaps", [(50, True), (0, False)])
def test_engines_go_past_idle_soldiers_while_walls_stand(civ, walls, swaps):
    marching(civ, 0)
    civ.execute('AddUnit(60, "UNIT_ARCHER", 5, 6); AddUnit(61, "UNIT_WARRIOR", 6, 7)')
    civ.execute(f"""
        CityOutlook = function() return {{ walls = {walls}, defence = 1, needed = 1, defenders = 0 }} end
        IsSiege = function(u) return u:GetID() == 60 end
        CanBreach, Firepower = function() return true end, function() return 99 end
        ASSAULT_UNITS, GROW_PATIENCE, GROW_ARCHERS = 1, 0, 0; Queued = function() return true end
        FindRally = function() return {{ x = 5, y = 7 }} end
        UpdatePhase(Players[0])
    """)
    assert [e["assault"] for e in events(civ) if e["ev"] == "phase"] == [True]
    civ.execute(NARROW)
    civ.execute("PLAN = Swap(BACK, { x = 12, y = 12 })")
    assert (civ.eval("PLAN and PLAN.op") == "swap") == swaps


def test_enough_soldiers_is_enough(civ):
    marching(civ, 0)
    civ.execute("""
        WantsSettler, WantsBuilder, WantsTrader = function() return false end, function() return false end, function() return false end
        WantsSiege = function() return false end
        CityOutlook = function() return { walls = 50, defence = 80, needed = 18, defenders = 4 } end
        CountArmy = function() return ARMY end
        ARMY = 19
    """)
    assert not plan(civ).startswith("UNIT")
    civ.execute("ARMY = 12")
    assert plan(civ).startswith("UNIT")


def test_five_engines_after_a_growth_phase(civ):
    marching(civ, 0)
    civ.execute("IsSiege = function() return true end; O = { walls = 50, defence = 30 }")
    n = civ.eval("CountArmy(Players[0])")
    for i in range(4 - n):
        civ.execute(f'AddUnit({70 + i}, "UNIT_ARCHER", {i}, 3)')
    civ.execute("""
        local real = Players[0]:GetUnits()
        N = 4
        P = { GetCities = function() return Players[0]:GetCities() end, GetUnits = function() return { Members = function()
            local i = 0; return function() i = i + 1; if i <= N then return i, {} end end end } end }
    """)
    assert civ.eval("WantsSiege(P, O)")
    civ.execute("N = 5")
    assert not civ.eval("WantsSiege(P, O)")


def test_waits_for_archers_before_the_war(civ):
    # Poland v39 went with two crossbows; warriors and chariots died in front of the city.
    marching(civ)
    civ.execute("""
        CityOutlook = function() return { walls = 0, defence = 5, needed = 1, defenders = 0 } end
        for i = 1, 9 do AddUnit(80 + i, "UNIT_WARRIOR", 10 + i % 3, 9 + i % 2) end
        StoodStill = function() return 0 end
        Queued = function() return true end
        function Next() W.turn = W.turn + 1; Fire('LocalPlayerTurnBegin'); UpdatePhase(Players[0]) end
        Next(); Next()
    """)
    phases = lambda: [e["assault"] for e in events(civ) if e["ev"] == "phase"]
    assert phases() == []
    civ.execute("for i = 1, GROW_ARCHERS_WAIT do Next() end")
    assert phases() == [True]


def test_goes_at_once_with_enough_archers(civ):
    marching(civ)
    civ.execute("""
        CityOutlook = function() return { walls = 0, defence = 5, needed = 1, defenders = 0 } end
        for i = 1, 9 do AddUnit(80 + i, "UNIT_ARCHER", 10 + i % 3, 9 + i % 2) end
        StoodStill = function() return 0 end
        Queued = function() return true end
        FindRally = function() return { x = 11, y = 10 } end
        W.turn = W.turn + 1; Fire('LocalPlayerTurnBegin'); UpdatePhase(Players[0])
    """)
    assert [e["assault"] for e in events(civ) if e["ev"] == "phase"] == [True]


def test_keeps_the_target_between_two_attacks(civ):
    marching(civ)
    civ.execute("""
        GROW_ARCHERS = 0
        AtWarWith = function() return true end
        UpdatePhase(Players[0])
        CityOutlook = function() return { walls = 0, defence = 5, needed = 1, defenders = 0 } end
        for i = 1, 9 do AddUnit(80 + i, "UNIT_WARRIOR", 10 + i % 3, 9 + i % 2) end
        StoodStill = function() return 0 end
        Queued = function() return true end
        Fire('LocalPlayerTurnBegin'); UpdatePhase(Players[0])
        BEFORE = FindTarget()
        Hopeless = function() return true end
        function Next(n) W.turn = W.turn + n; Fire('LocalPlayerTurnBegin'); UpdatePhase(Players[0]) end
        Next(1)
        FIRST_CITY_GAIN = 99
        Fire('LocalPlayerTurnBegin')
        AFTER = FindTarget()
        Next(1); Next(HOLD - 1)
    """)
    # Called off, and the next attack only after the pause.
    assert [(e["turn"], e["assault"]) for e in events(civ) if e["ev"] == "phase"] == [(20, True), (21, False), (31, True)]
    assert (civ.eval("BEFORE.x"), civ.eval("AFTER.x")) == (12, 12)


def test_war_alone_does_not_fix_the_target(civ):
    # Poland v42: war over a missionary on turn 71, the capital in sight on 72, and the lesser city stayed the target.
    marching(civ)
    civ.execute("""
        AtWarWith = function() return true end
        CityOutlook = function() return { walls = 50, defence = 90, needed = 18, defenders = 4 } end
        UpdatePhase(Players[0])
        BEFORE = FindTarget()
        FIRST_CITY_GAIN = 99
        Fire('LocalPlayerTurnBegin')
        AFTER = FindTarget()
    """)
    assert (civ.eval("BEFORE.x"), civ.eval("AFTER.x")) == (12, 18)


def test_gives_up_only_without_progress_and_soldiers(civ):
    marching(civ)
    civ.execute("""
        O = { walls = 50, district = { GetDamage = function() return 0 end } }
        function Ask(turns, needed) W.turn = W.turn + turns; return Hopeless("a", O, needed, 9) end
        A = Ask(0, 18); B = Ask(GIVE_UP - 1, 18); C = Ask(1, 12); D = Ask(0, 18)
        O.walls = 30; E = Ask(1, 18); F = Ask(GIVE_UP, 18)
        O.walls = 100; G = Ask(1, 18)
    """)
    assert [bool(civ.eval(x)) for x in "ABCDEFG"] == [False, False, False, True, False, True, False]


def test_buys_buildings_with_idle_gold_while_growing(civ):
    growing(civ, 5)
    civ.execute("""
        CityCommandTypes.PARAM_BUILDING_TYPE = 9
        WantsSettler, WantsBuilder = function() return false end, function() return false end
        ALLOWED = GameInfo.Buildings.BUILDING_MONUMENT.Hash
        CityManager.CanStartCommand = function(_, _, p) return p[9] == ALLOWED or p[1] ~= nil end
        A = PlanPurchase(Players[0])
        CITIES[1].prod = ALLOWED                       -- under construction already
        B = PlanPurchase(Players[0])
    """)
    assert civ.eval("A.row.BuildingType") == "BUILDING_MONUMENT"
    assert civ.eval("B") is None                       # saves up instead of buying a chariot


def test_two_engines_for_a_city_without_walls(civ):
    marching(civ, 0)
    civ.execute("""
        IsSiege = function() return true end
        P = { GetCities = function() return Players[0]:GetCities() end, GetUnits = function() return { Members = function()
            local i = 0; return function() i = i + 1; if i <= 2 then return i, {} end end end } end }
        A = WantsSiege(P, { walls = 0, seen = false, defence = 30 }); B = WantsSiege(P, { walls = 50, seen = false, defence = 30 })
    """)
    assert (civ.eval("A"), civ.eval("B")) == (False, True)


def test_enters_a_plot_next_to_it_that_the_game_does_not_list(civ):
    holy(civ, 0, 1, 0, (6, 5))
    civ.execute("""
        AddUnit(60, "UNIT_WARRIOR", 5, 5); WAR = true
        UnitManager.GetReachableMovement = function() return {} end
        PLAN = PlanHeretic(Players[0]:GetUnits():FindID(60))
    """)
    assert (civ.eval("PLAN.name"), civ.eval("PLAN.x"), civ.eval("PLAN.y")) == ("heretic", 6, 5)


def test_engines_still_swap_when_the_city_has_just_gone(civ):
    marching(civ, 0)
    civ.execute('AddUnit(60, "UNIT_ARCHER", 5, 6); AddUnit(61, "UNIT_WARRIOR", 6, 7)')
    civ.execute("""
        CityOutlook = function() return { walls = 50, defence = 1, needed = 1, defenders = 0 } end
        IsSiege = function(u) return u:GetID() == 60 end
        CanBreach, Firepower = function() return true end, function() return 99 end
        ASSAULT_UNITS, GROW_PATIENCE, GROW_ARCHERS = 1, 0, 0; Queued = function() return true end
        FindRally = function() return { x = 5, y = 7 } end
        Players[0]:GetUnits():FindID(61).GetDamage = function() return 70 end
        UpdatePhase(Players[0])
        CityOutlook = function() return false end
    """)
    assert [e["assault"] for e in events(civ) if e["ev"] == "phase"] == [True]
    civ.execute(NARROW)
    civ.execute("PLAN = Swap(BACK, { x = 12, y = 12 })")
    assert civ.eval("PLAN and PLAN.op") == "swap"


HOLY = """
    GameInfo.Units.UNIT_MISSIONARY = { UnitType = "UNIT_MISSIONARY", ReligiousStrength = 100, Combat = 0 }
    GameInfo.UnitCommands = { UNITCOMMAND_CONDEMN_HERETIC = { Hash = 7001 } }
    W.theirFaith = 3; WAR = false
    AtWarWith = function(id) return WAR and id == 1 end
    PlayersVisibility[0].IsVisible = function() return true end
    FOLLOWS = {}
    function Cities(n)
        local real = Players[0]:GetCities()
        local list = {}
        for i = 1, n do
            list[i] = setmetatable({ GetReligion = function() return { GetMajorityReligion = function() return FOLLOWS[i] or -1 end } end }, { __index = CITIES[1] })
        end
        Players[0].GetCities = function() return { Members = function() return ipairs(list) end } end
    end
"""


def holy(civ, soldiers, cities, converted, preacher=None):
    growing(civ, soldiers)
    civ.execute("AddEnemy(18, 18)")
    civ.execute(HOLY)
    civ.execute(f"Cities({cities}); for i = 1, {converted} do FOLLOWS[i] = 3 end")
    if preacher:
        civ.execute(f'AddEnemyUnit({preacher[0]}, {preacher[1]}, "UNIT_MISSIONARY")')


@pytest.mark.parametrize("soldiers, converted, preacher, war", [
    (5, 0, None, False), (5, 1, None, True), (5, 0, (8, 5), True), (5, 0, (17, 17), False),
    (1, 1, None, False),            # too few, and nothing is lost yet
    (1, 2, None, True),             # one more city and the game is lost
])
def test_war_on_a_rival_religion(civ, soldiers, converted, preacher, war):
    # Poland v41: a religious victory on turn 78, three of five cities converted.
    holy(civ, soldiers, 5, converted, preacher)
    civ.execute("PLAN = PlanWar(Players[0])")
    assert civ.eval("PLAN and PLAN.player") == (1 if war else None)
    assert [e["converted"] for e in events(civ) if e["ev"] == "faith"][-1] == converted
    civ.execute("WAR = true; PLAN = PlanWar(Players[0])")
    assert civ.eval("PLAN") is None


def test_no_war_over_our_own_religion(civ):
    holy(civ, 5, 5, 3)
    civ.execute("W.theirFaith = nil; W.ownFaith = 3; PLAN = PlanWar(Players[0])")
    assert civ.eval("PLAN") is None


def test_soldiers_walk_onto_missionaries_and_condemn_them(civ):
    holy(civ, 0, 1, 0, (6, 5))
    civ.execute('AddUnit(60, "UNIT_WARRIOR", 5, 5); U = Players[0]:GetUnits():FindID(60)')
    civ.execute("PLAN = PlanHeretic(U)")
    assert civ.eval("PLAN") is None                     # at peace they are out of reach
    civ.execute("WAR = true; PLAN = PlanHeretic(U)")
    assert (civ.eval("PLAN.name"), civ.eval("PLAN.x"), civ.eval("PLAN.y")) == ("heretic", 6, 5)
    civ.execute("""
        U.x, U.y = 6, 5
        local hash = GameInfo.UnitCommands.UNITCOMMAND_CONDEMN_HERETIC.Hash
        UnitManager.CanStartCommand = function(_, c) return c == hash end
        PLAN = PlanUnit(U, 0); HASH = hash
    """)
    assert civ.eval("PLAN.name") == "condemn" and civ.eval("PLAN.command == HASH")


def test_two_soldiers_are_enough_for_one_missionary(civ):
    # The warrior the city made at the start stands at (8,5), next to the missionary.
    holy(civ, 0, 1, 0, (9, 5))
    civ.execute("""
        WAR = true
        AddUnit(61, "UNIT_WARRIOR", 7, 5); AddUnit(62, "UNIT_WARRIOR", 5, 5)
        A, B = PlanHeretic(Players[0]:GetUnits():FindID(61)), PlanHeretic(Players[0]:GetUnits():FindID(62))
    """)
    assert civ.eval("A and A.name") == "heretic"
    assert civ.eval("B") is None
