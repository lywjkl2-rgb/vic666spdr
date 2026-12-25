-- Speedrun Bot: runs entirely in the InGame UI context, so it does not use FireTuner.
-- ADVISE shows the recommended moves on screen; AUTO plays them (used to test and tune the advice).
-- Plan* functions only decide, Do* functions carry the decision out, so both modes agree.
-- It only reads what the player can see.
-- Functions and numeric settings are global on purpose: Lua allows 200 locals per file (v29 had 193 and did not
-- show up in the game), and this context has its own globals.

local VERSION = 43
TICK_SECONDS = 0.25          -- pause between orders, lets the game core catch up
END_TURN_RETRY_SECONDS = 3
MAX_ORDERS_PER_UNIT = 4      -- per turn, before we stop trying
-- Rush plan: one city, all production and gold into units, take the enemy capital.
RUSH_CITIES = 1
-- Greece v22 fought from one city and was outproduced by turn 40. A second city and a builder come before the
-- army, unless the enemy is close enough to be overrun first.
OPENING_ARMY = 2             -- soldiers to have before that
OPENING_CITIES = 2
WAR_RESERVE = 10             -- soldiers beyond the number needed that are still trained while the attack is on
LOW_INCOME = 5              -- gold per turn below which the upkeep of the army comes first
WAR_GOLD = 4                 -- not with less gold than this: more soldiers could not be paid
OPENING_DISTANCE = 7
RUSH_UNTIL_TURN = 60         -- no win by then: expand to LATE_CITIES as well
LATE_CITIES = 3
FAR_TURN = 12                -- enemy capital still unknown by then, or further away than
FAR_DISTANCE = 12            -- this: more cities first, a one-city rush arrives too late
ASSAULT_UNITS = 8            -- healthy units at the rally point before we attack together, at least
MAX_NEEDED = 18              -- and at most, however strong the city
FIGHT_MARGIN = 5             -- strength the city turns out to have on top of the number shown
HEALING_ALLOWANCE = 1.5      -- damage to plan for, relative to the city's health
HARD = 12                    -- needing this many: look for an easier city first. Well above ASSAULT_UNITS, or any three guards will do
LONG_SIEGE = 9               -- needing this many units: bring a battering ram even without walls in sight
MIN_CITY_DAMAGE = 5          -- hitting a city for less (walls, no ram) only loses units
WAVE_UNITS = 2               -- reinforcements leave the rally point in groups of this size
REGROUP_BELOW = 3            -- healthy units left at the front: fall back and gather again
RALLY_DISTANCE = 4           -- rally point's distance from the enemy capital
RALLY_LIMIT = 14             -- and at most, where their borders keep us from getting closer
RALLY_DETOUR = 5            -- movement points the usual rally point may cost beyond one in front of the border
STEP_GAIN = 8                -- a lesser city of the enemy comes before the capital only if it is this much closer
-- A rush wins against a capital 12 plots away and nearer; at 18 plots it failed in all seven games of Poland. Then grow first.
GROW_TURN = 15                -- no capital within RUSH_DISTANCE known by then: cities, campuses and an encampment first
RUSH_DISTANCE = 14
RUSH_KNOWN_BY = 30            -- one found this near before that turn is rushed after all
GROW_CITIES = 5
GROW_ARMY = 3                 -- soldiers before the first campus; one more for each city later
GROW_ARM = 60                 -- soldiers before anything but settlers from here on, or as soon as crossbows are known
REFUSED_TRIES = 2             -- an item the city did not accept this often is left out for REFUSED_TURNS
REFUSED_TURNS = 5
REFUSED_ITEMS = 6             -- so many in one turn; more, and it is not the items that are wrong
GROW_UNTIL = 70               -- march by then, whatever has been researched
BROKE_TURNS = 10              -- gold that is gone sooner than this at the present loss: no more soldiers, earn some first
QUEUE_RADIUS = 9              -- soldiers held up in a queue this close to the rally point are as good as there
WAIT_FOR_ENGINES = 8         -- turns an army that is big enough waits for something against walls; then MIN_BREAKERS will do
MIN_BREAKERS = 3
GROW_PATIENCE = 2            -- PATIENCE after a growth phase: waiting on in front of a city only helps the city (simulator: 20% -> 32%)
SWAPS = true                 -- units trade places in a narrow road
ENGINES_PASS = true          -- and engines go past everybody else while walls stand
GROW_ENGINES = 5             -- of them after a growth phase: walls are high by then (simulator: no worse than 3, at times better)
GROW_ARCHERS = 4             -- after a growth phase, archers at the rally point before the attack on a city without walls
GROW_ARCHERS_WAIT = 6        -- but no longer than this many turns after there are enough soldiers
OPEN_ENGINES = 2             -- and no more than this while the city shows no walls
GIVE_UP = 20                 -- after a growth phase: turns without progress against a city that needs more than we have
GIVE_UP_ODDS = 1.5           -- that much more (simulator: giving up as soon as it needs more at all loses wars, 73% -> 64%)
HOLD = 10                    -- then the cities grow this many turns before the next attack
GROW_MAX_ARMY = 18           -- no more soldiers than this: v38 had 28 in a road for ten, and lost 18 gold a turn
INCOME_WANTED = 12           -- gold per turn; below it, cities with a library build a commercial hub before more soldiers
HUBS = 2                     -- so many of them
UPKEEP = 3                   -- gold per turn a soldier now in production will cost
QUEUE_TURNS = 2               -- after standing still for so long
FIRST_CITY_GAIN = 4           -- movement points an enemy city must be nearer than the capital to be taken first
GROW_FORCE = 8               -- soldiers to have, with crossbows known, to march earlier
SITE_LEAST = 14               -- a city site worth less is not worth a settler (dry plains 16, tundra on a river 10)
SITE_PLOTS = 7                -- a city lives off its best few plots
IDLE_GOLD = 150               -- with this much unspent, buy what there is money for instead of saving for the best
CARRY_ON = 10                 -- units this close to a new target go straight on to it
RAM_ESCORT = 2                -- soldiers next to a plot that make it safe for the ram during the attack
RAM_SAFE = 1                  -- unless an enemy is this close to it
STALLED_TURNS = 3             -- an attack that has not scratched the walls for so long changes its ways
PATIENCE = 5                 -- turns to wait for the full number once ASSAULT_UNITS are there; then one fewer each turn
STUCK_TURNS = 4              -- the army has not moved for this long: attack from where it stands
RALLY_RADIUS = 2             -- units wait this close to the rally point
MIN_FIGHTER = 20             -- weaker units (scouts, slingers) scout instead of fighting
MAX_ARMY = 12
HURT = 53                    -- damage (of 100) at which a unit rests instead of advancing
-- What each option is worth to a unit, in points of damage.
local WEIGHT = {
	focus = 0.5,                   -- per point of damage an enemy unit already has: finish one before starting on the next
	dealt = 1, taken = 1,          -- per point in the game's combat preview
	kill = 100,
	city = 150,                    -- hitting the city during an assault: taking it wins the game
	heal = 1.5,                    -- per point healed by pillaging
	loot = 25,                     -- pillaging for gold, science, culture or faith
}
SIEGE_STEPS = 2              -- detour, in movement points, worth making per extra tile closed off around the city
LATE_MOVES = 6               -- when a new era begins it can take this many seconds
SETTLE_SECONDS = 0.4         -- after a turn begins, until units have their movement back
ATTACK_SECONDS = 4           -- attacks are animated, their result shows up late
RETRY_SECONDS = 1.5          -- wait this long for an order to take effect
MAX_ATTEMPTS = 4             -- then ask the player
POPUP_SECONDS = 1.0          -- how long AUTO leaves a popup up
MINOR_DISTANCE = 12          -- a city-state this close is worth taking while the enemy is out of reach
KEEP_EXPLORING = 2           -- units that go on looking for the enemy meanwhile
EXPLORERS = 6                -- more units do not find the enemy any sooner
EXPLORE_APART = 8            -- explorers pick goals at least this far from each other
EXPLORE_GAIN = 3             -- goals that uncover less are left for last
DEAD_GOAL_TURNS = 10         -- how long to leave a place alone that nobody could get closer to
local SCOUT_TURN, SCOUT_UNTIL = 5, 25   -- enemy not found: build one scout between these turns
BLIND_TURN = 20              -- no enemy city seen by then: march on their borders
TIRED = 50                   -- damage at which a unit rests instead of exploring
THREAT_DISTANCE = 3          -- enemies this close to one of our cities are fought off
DEFEND_DISTANCE = 8          -- by the units this close to them
DEFENDERS_FREE = 2           -- enemy units the normal army copes with; one more of ours for each beyond
SHAKY_LOYALTY = 90           -- a city falling below this gets a governor, moved there if need be
GOVERNOR_STAY = 10           -- turns before a governor may be moved again
STEP_DETOUR = 6              -- extra distance worth walking to take a city on the way to the enemy capital
WALLS_BY_TURN = 35           -- enemy walls went up on turns 37 and 42: an attack still going by then brings a ram
SIEGE_TURNS = 5              -- what an attack takes once everybody is there
RAM_PARTY = 4                -- units that can use the ram (melee, anti-cavalry) to have when it is needed
STAGE_UNITS = 3              -- wait just outside the city for this many, so that they strike together
STAGE_TURNS = 2              -- or until nobody new has arrived for this long
REFIT = 40                   -- damage above which a unit heals at the rally point before the next attack
WALL_BREAKERS = 5            -- archers (a catapult counts for SIEGE_WORTH) that bring walls down without a ram
SIEGE_WORTH = 3
STRONG_CITY = 50             -- defence from which two more are needed
SIEGE_ENGINES = 3            -- catapults to have against a city with walls
RAM_NEAR = 6                 -- a ram further from the city than this does not count
KEEP_HP = 35                 -- no attack that leaves a unit with less: the enemy finishes it off on their turn
HITS = 3                     -- most enemy blows a unit is expected to take in one turn
MAY_COME = 0.45               -- weight of a blow from an enemy that has to move up first
COVER = 0.19                 -- each friend next to it draws off this much of the fire
HEALED = 33                  -- damage down to which a unit rests once it has pulled out
VETERAN = 8                 -- health a unit keeps in reserve per promotion: four of them give two attacks a turn
PROMOTE_AT = 30              -- damage from which to take a waiting promotion: it also heals 50
FAITH_NEAR = 6               -- a rival's missionary this near to one of our cities means war
FAITH_ARMY = 3               -- with at least this many soldiers, unless the next city lost loses the game
HERETIC_DISTANCE = 8         -- soldiers this near go after it, HUNTERS of them; those in an attack only from next to it
HUNTERS = 2
ARCHERS_FIRST = 2            -- have this many before attacking a capital with an army around it
TRADER = 60                  -- worth of plundering a trade route
QUICK_TURNS = 2.8              -- a city without walls that falls this fast is taken at once, their army or not
HEAL_DISTANCE = 6            -- the wounded go home if our land is this close: units heal faster there
local BURNING, FLOODING, NEAR_FIRE = 6, 2, 3   -- how many movement points it is worth to end a turn elsewhere
FIELD_RADIUS = 5             -- enemy units this close to the city are dealt with before the city
FIELD_ODDS = 3.2               -- unless we have this many healthy units for each of theirs
HUNT_PARTY = 3               -- close in on an enemy unit together, not one by one
OUTNUMBERED = 1.5            -- fall back to gather when their strength in the field is this many times ours
STALEMATE_TURNS = 5          -- without any fighting: go for the city after all
FINISH = 0.6                 -- unless the city is this close to falling
FINISH_TURNS = 2             -- a city at least half down that falls within this: everybody near stays for it, the wounded too
BEGUN = 0.3                  -- a city damaged this much is not left for another target
TOWARDS = 3                  -- explorers: per tile closer to an enemy capital we know no way to yet
MIN_RANGED = 25              -- ranged strength from which a unit counts as part of the army (archers)
RANGED_SHARE = 0.47          -- of the army: they hit from behind, where there is more room, and take no damage back
GUARDS = 2                   -- units sent against each enemy near our cities
MAX_CITIES = 6               -- with a full army, settle up to this many
LOYALTY_RANGE = 9            -- foreign cities press on the loyalty of ours up to this distance
BUILDER_TURN = 30             -- from here on, or once the army is big enough, spare gold buys a builder
CITIES_PER_BUILDER = 2
NO_BUILD_TURNS = 15          -- how long to leave a plot alone where the game offered no improvement
-- What improving a plot is worth: iron and horses make better units possible.
local PLOT_VALUE = { repair = 20, strategic = 30, resource = 15, hills = 8, flat = 5 }
MIN_CITY_DISTANCE = 4
SETTLE_SEARCH_RADIUS = 9

local TECH_PRIORITY = { "TECH_MINING", "TECH_ANIMAL_HUSBANDRY", "TECH_ARCHERY", "TECH_MASONRY", "TECH_BRONZE_WORKING", "TECH_IRON_WORKING",
	-- A longer war needs better soldiers: crossbows, then men-at-arms.
	"TECH_THE_WHEEL", "TECH_ENGINEERING", "TECH_MACHINERY", "TECH_POTTERY", "TECH_WRITING", "TECH_HORSEBACK_RIDING", "TECH_CURRENCY", "TECH_APPRENTICESHIP",
	"TECH_STIRRUPS", "TECH_MATHEMATICS", "TECH_MILITARY_TACTICS" }
-- Civs with cavalry of their own: chariots (strength 28, no resource needed) come first.
local RIDER_TECH_PRIORITY = { "TECH_MINING", "TECH_THE_WHEEL", "TECH_MASONRY", "TECH_ANIMAL_HUSBANDRY", "TECH_ARCHERY", "TECH_BRONZE_WORKING", "TECH_IRON_WORKING",
	"TECH_HORSEBACK_RIDING", "TECH_ENGINEERING", "TECH_MACHINERY",
	-- Then knights, men-at-arms and pikemen, not sailing and astrology.
	"TECH_STIRRUPS", "TECH_WRITING", "TECH_CURRENCY", "TECH_APPRENTICESHIP", "TECH_MATHEMATICS", "TECH_MILITARY_TACTICS" }
local GROW_TECHS = { "TECH_MINING", "TECH_POTTERY", "TECH_WRITING", "TECH_ANIMAL_HUSBANDRY", "TECH_ARCHERY", "TECH_BRONZE_WORKING", "TECH_CURRENCY",
	"TECH_THE_WHEEL", "TECH_IRON_WORKING", "TECH_MASONRY", "TECH_ENGINEERING", "TECH_MACHINERY", "TECH_APPRENTICESHIP", "TECH_MATHEMATICS", "TECH_EDUCATION",
	-- Trebuchets, then bombards: by turn 120 the walls of v34 laughed at crossbows.
	"TECH_HORSEBACK_RIDING", "TECH_CONSTRUCTION", "TECH_MILITARY_ENGINEERING", "TECH_STIRRUPS", "TECH_MILITARY_TACTICS", "TECH_GUNPOWDER", "TECH_METAL_CASTING" }
local TECH_GOALS = { "TECH_METAL_CASTING", "TECH_BANKING", "TECH_MILITARY_SCIENCE", "TECH_CHEMISTRY", "TECH_STEEL" }   -- steel: artillery, and walls are no use any more
-- Straight to Political Philosophy: Oligarchy gives melee and anti-cavalry units +4 strength.
local CIVIC_PRIORITY = { "CIVIC_CODE_OF_LAWS", "CIVIC_CRAFTSMANSHIP", "CIVIC_FOREIGN_TRADE", "CIVIC_STATE_WORKFORCE",
	"CIVIC_EARLY_EMPIRE", "CIVIC_POLITICAL_PHILOSOPHY", "CIVIC_MILITARY_TRADITION",
	-- On to Professional Army: upgrades at half price.
	"CIVIC_GAMES_RECREATION", "CIVIC_MILITARY_TRAINING", "CIVIC_DEFENSIVE_TACTICS", "CIVIC_FEUDALISM", "CIVIC_MERCENARIES" }
-- After a growth phase there are later governments, with more cards: production of what we build, gold and science.
local GROW_POLICIES = { "POLICY_CHIVALRY", "POLICY_URBAN_PLANNING", "POLICY_PROFESSIONAL_ARMY", "POLICY_CONSCRIPTION", "POLICY_AGOGE",
	"POLICY_TOWN_CHARTERS", "POLICY_NATURAL_PHILOSOPHY", "POLICY_MERCHANT_CONFEDERATION", "POLICY_CHARISMATIC_LEADER", "POLICY_DISCIPLINE" }
local POLICY_PRIORITY = { "POLICY_URBAN_PLANNING", "POLICY_AGOGE", "POLICY_PROFESSIONAL_ARMY", "POLICY_CONSCRIPTION", "POLICY_DISCIPLINE" }
-- By tier, best first. Later ones have six and eight cards instead of four; going back to an old one means anarchy.
local GOVERNMENT_TIERS = {
	{ "GOVERNMENT_OLIGARCHY", "GOVERNMENT_CLASSICAL_REPUBLIC", "GOVERNMENT_AUTOCRACY" },
	{ "GOVERNMENT_MONARCHY", "GOVERNMENT_THEOCRACY", "GOVERNMENT_MERCHANT_REPUBLIC" },
	{ "GOVERNMENT_FASCISM", "GOVERNMENT_COMMUNISM", "GOVERNMENT_DEMOCRACY" } }
FOOT_ARMY = 4                -- foot soldiers from which the +4 of Oligarchy is worth more than two more cards
local GOVERNOR_PRIORITY = { "GOVERNOR_THE_EDUCATOR", "GOVERNOR_THE_RESOURCE_MANAGER", "GOVERNOR_THE_DEFENDER",
	"GOVERNOR_THE_BUILDER", "GOVERNOR_THE_MERCHANT", "GOVERNOR_THE_AMBASSADOR", "GOVERNOR_THE_CARDINAL" }
-- Science for every citizen, then culture; matched against the end of the promotion's name.
local GOVERNOR_PROMOTIONS = { "RESEARCHER", "CONNOISSEUR" }
local PANTHEON_PRIORITY = { "BELIEF_GOD_OF_THE_FORGE", "BELIEF_RELIGIOUS_SETTLEMENTS" }

-- What to dedicate a new age to, and which promotion to take first; anything not listed comes last.
local DEDICATION_PRIORITY = { "COMMEMORATION_MILITARY", "COMMEMORATION_INFRASTRUCTURE", "COMMEMORATION_SCIENTIFIC", "COMMEMORATION_ECONOMIC" }
local PROMOTION_PRIORITY = {
	"PROMOTION_ELITE_GUARD", "PROMOTION_EXPERT_MARKSMAN",         -- a second attack each turn
	"PROMOTION_BATTLECRY", "PROMOTION_COMMANDO", "PROMOTION_URBAN_WARFARE", "PROMOTION_ZWEIHANDER", "PROMOTION_TORTOISE",
	"PROMOTION_VOLLEY", "PROMOTION_ARROW_STORM", "PROMOTION_INCENDIARIES", "PROMOTION_EMPLACEMENT",
	"PROMOTION_THRUST", "PROMOTION_SCHILTRON", "PROMOTION_HOLD_THE_LINE", "PROMOTION_CHOKE_POINTS", "PROMOTION_ECHELON" }
SCREEN_SECONDS = 1.5         -- how long a leader stays on screen before AUTO ends the talk

-- AUTO waits while one of these screens is open; the player handles them, leader meetings included.
local PLAYER_SCREENS = { "DiplomacyActionView", "DiplomacyDealView", "GovernmentScreen", "GovernorPanel", "TechTree", "CivicsTree", "ReligionScreen",
	"GreatPeoplePopup", "GreatWorksOverview", "CityStates", "TradeOverview", "WorldRankings", "TopOptionsMenu" }

-- On-screen text. Logs keep the English keys.
local TEXT = {
	tick = "모드", advise = "추천", found_city = "도시 건설", research = "연구", civic = "제도",
	production = "생산", policy = "정책", move = "이동", end_turn = "턴 종료",
	war = "전쟁", attack = "공격", hunt = "적 유닛 정리", advance = "전진", muster = "집결", retreat = "후퇴", pillage = "약탈", forage = "약탈하러 이동",
	explore = "탐험", trade = "교역로 개설", make_room = "자리 비우기", evade = "재해 피하기", flee = "도주", rob = "교역로로 이동", plunder = "교역로 약탈", improve = "시설 건설", build_move = "건설하러 이동", repair = "시설 수리", great = "위인 사용", great_move = "위인 이동", capture = "민간 유닛 포획", heretic = "선교사 추격", condemn = "이단 심판", defend = "도시 방어", escort = "공성추 이동", fortify = "방어 태세", skip = "턴 넘기기",
}

local OFF, ADVISE, AUTO = "OFF", "ADVISE", "AUTO"
ADVISE_SECONDS = 1.0         -- how often the advice is refreshed

local m_mode = OFF
local m_lastAdvice = nil
local m_clock = 0                  -- seconds since load, summed from frame times
local m_sinceTick = 0
local m_sincePopup = 0
local m_turnStart = 0
local m_endTurnAt = nil
local m_unitOrders = {}            -- unitID -> orders given this turn
local m_asked = {}                 -- decision key -> { n = attempts, at = time, what = item } this turn
local m_fields = {}                -- walking distances to a plot, computed once per turn
local m_committed = {}             -- unitID -> sent to the front
local m_failedAttacks = {}         -- "unitID>plot" the game refused this turn
local m_attacked = {}              -- unitID -> already attacked this turn
local m_siegeSpots = {}            -- unitID -> plot next to the enemy capital it is heading for
local m_siegeLogged = nil
local m_over = false               -- the game has been won or lost
local m_still = { turn = 0, n = 0, at = {} }   -- how long the gathering army has stood still, and where
local m_stall = {}                 -- { key, health, since }: how long the attack has not hurt the city
local m_refused = {}               -- "city:item" -> turn until which not to ask for it again
local m_swapped = {}               -- units that have traded places this turn
local m_fought = nil               -- "x,y" of the city last attacked
local m_grind = nil                -- { key, low, walls, since }: how the attack on it goes
m_holdUntil = 0                    -- no attack before this turn
local m_faithLogged = nil          -- the last report on the religions of our cities
local m_waitLogged = 0             -- turn of the last report on the army that gathers
local m_choice = nil              -- the choice already reported this turn
local m_grew = false               -- this game began with a growth phase
local m_standing = {}              -- soldier -> { at = plot, since = turn }
local m_noPromotion = 0            -- turn until which governors are appointed instead of promoted
local m_growth = nil               -- nil: undecided, true: growing, false: done with it or never needed
local m_sites = { value = {}, claim = {} }   -- plot index -> worth as a city site this turn; settler -> plot it is going to
local m_clues = 0                  -- cities known of the rival whose capital is still hidden
local m_refreshed = nil            -- turn on which all policy cards were put in again
local m_rally = nil                -- { x, y, tx, ty }: where the army gathers for that target
local m_assault = false            -- true: everybody advances; false: gather at the rally point
local m_forced = nil               -- forced end-turn requests this turn
local m_target = nil               -- "x,y" of the city the army is after
local m_closings = 0               -- how many borders turned out to be closed so far
local m_closed = {}                -- players whose borders turned out to be closed to us
local m_dead = {}                  -- "x,y" -> turn until which exploring there is given up
local m_defenders = {}             -- "x,y" of a city -> most enemy units seen around it at once
local m_seen = {}                  -- foreign cities already logged
local m_governorMoved = -100
local m_scouted = false            -- the scout has been ordered
local m_blind = nil                -- plot index of the enemy land we march on, their cities unseen
local m_found, m_foundAt = nil, nil   -- FindTarget's answer, and the m_clock it was worked out at
local m_resting = {}               -- unitID -> has nowhere to explore until somebody moves
local m_storm, m_stagedAt, m_staged = false, nil, 0   -- going in together; turn of the last arrival outside; how many
local m_step = nil                 -- how the target looked last time, to log why it was dropped
local m_rider = nil                -- does this civ have a cavalry unit of its own?
local m_lastBuild = nil            -- the last attempt to build: one that did nothing is not repeated
local m_noBuild = {}               -- "x,y" -> turn until which builders leave it alone
local m_exploring = {}             -- unitID -> { x, y } it is exploring towards
local m_refused = {}               -- city-states the game would not let us declare war on
local m_targetOwner = nil
local m_healing = {}               -- unit -> resting until nearly healthy
local m_enemies, m_enemiesAt = {}, nil   -- what can hurt us, worked out once per tick
local m_tradeOp = nil              -- the game's name for plundering a trade route, false if there is none
local m_late = false               -- logged that they do not
local m_moved = false              -- the units have their movement back this turn
local m_openers = 0                -- builders ordered as part of the opening
local m_quick = false              -- the city can be had now
local m_finish = false             -- the city is about to fall
local m_leaderSince, m_leaderTries = nil, 0   -- since when a leader has been on screen; attempts to end the talk
local m_apiLogged = {}
local m_decided = nil             -- turn for which "their army or the city first" is settled
local m_noView = {}                -- "x,y>tx,ty" -> an archer standing there cannot see that target
local m_clearing, m_focus, m_lastFight = false, nil, 0   -- enemy units first; the one to go for; turn of the last combat
local m_health = {}                -- unit -> damage at the start of the turn plus what fighting has added
local m_suzerains = {}             -- city-state -> suzerain last logged
local m_stalemate = 0              -- until this turn the city comes first: their army would not fight
local m_defendersTurn = {}         -- "x,y" of a city -> turn m_defenders was last lowered
local m_outlook = nil              -- what taking the enemy capital needs, for the screen
local m_warAsked = nil             -- player we declared war on
local m_badPlots = {}              -- plots a unit failed to move to this turn
local m_problem = nil              -- last failure, shown on screen
local m_seenErrors = {}
local m_lastBlock = nil

-- What has been seen to WORK (state really changed), not merely requested.
local CAP_ORDER = { "advise", "found_city", "research", "civic", "production", "policy", "move", "war", "attack", "end_turn" }
local m_caps = {}

------------------------------------------------------------------ logging
function Encode(v)
	local t = type(v)
	if t == "number" then return string.format("%.10g", v) end
	if t == "boolean" then return tostring(v) end
	local s = tostring(v):gsub('[%z\1-\31"\\]', " ")   -- not %c: it eats bytes of Korean text
	return '"' .. s .. '"'
end

function Turn()
	local ok, turn = pcall(function() return Game.GetCurrentGameTurn() end)
	return ok and turn or -1
end

-- One line per event: SRBOT {"ev":"...","turn":1,"t":12.5,...}
function Log(ev, fields)
	local parts = { '"ev":' .. Encode(ev), '"turn":' .. Encode(Turn()), '"t":' .. Encode(m_clock) }
	for k, v in pairs(fields or {}) do parts[#parts + 1] = Encode(k) .. ":" .. Encode(v) end
	print("SRBOT {" .. table.concat(parts, ",") .. "}")
end

-- Run fn; on failure log each distinct error once and return nil.
function Try(name, fn)
	local ok, result = pcall(fn)
	if ok then return result end
	local key = name .. ":" .. tostring(result)
	if not m_seenErrors[key] then
		m_seenErrors[key] = true
		Log("error", { where = name, msg = result })
		m_problem = name .. ": " .. tostring(result):sub(-90)
	end
	return nil
end

function SetStatus(text)
	text = "v" .. VERSION .. "  " .. text
	Try("ui_status", function() Controls.StatusLabel:SetText(m_problem and (text .. "[NEWLINE]! " .. m_problem) or text) end)
end

function Confirm(cap)
	if m_caps[cap] then return end
	m_caps[cap] = true
	Log("capability", { name = cap })
	local shown = {}
	for _, name in ipairs(CAP_ORDER) do
		shown[#shown + 1] = TEXT[name] .. (m_caps[name] and "=OK" or "=?")
	end
	Try("ui_caps", function() Controls.CapsLabel:SetText(table.concat(shown, "  ")) end)
end

------------------------------------------------------------------ helpers
function Me() return Game.GetLocalPlayer() end

function CountCities(player)
	local n = 0
	for _ in player:GetCities():Members() do n = n + 1 end
	return n
end

function UnitInfo(unit) return GameInfo.Units[unit:GetUnitType()] end

-- May we (re)issue this decision now? Counts attempts and spaces them out.
function MayAsk(key)
	local a = m_asked[key]
	if not a then
		a = { n = 0, at = -1000 }
		m_asked[key] = a
	end
	if a.n >= MAX_ATTEMPTS or m_clock - a.at < RETRY_SECONDS then return false end
	a.n, a.at = a.n + 1, m_clock
	return true, a
end

function Waiting()
	for _, a in pairs(m_asked) do
		if not a.done and a.n < MAX_ATTEMPTS then return true end
	end
	return false
end

-- The state now matches what we asked for.
function Landed(key, value, cap)
	local a = m_asked[key]
	if not a then return end
	if a.what == value then Confirm(cap) end
	a.done = true
end

function PickByPriority(rows, priority, allowed, cost)
	for _, name in ipairs(priority) do
		local row = rows[name]
		if row and allowed(row) then return row end
	end
	local best, bestCost
	for row in rows() do
		if allowed(row) then
			local c = cost(row)
			if not best or c < bestCost then best, bestCost = row, c end
		end
	end
	return best
end

------------------------------------------------------------------ research and civics
function IsRider()
	if m_rider == nil then
		m_rider = Try("rider", function()
			local config, traits = PlayerConfigurations[Me()], {}
			for row in GameInfo.CivilizationTraits() do
				if row.CivilizationType == config:GetCivilizationTypeName() then traits[row.TraitType] = true end
			end
			for row in GameInfo.LeaderTraits() do
				if row.LeaderType == config:GetLeaderTypeName() then traits[row.TraitType] = true end
			end
			for row in GameInfo.Units() do
				if row.TraitType and traits[row.TraitType] and (row.PromotionClass == "PROMOTION_CLASS_LIGHT_CAVALRY"
					or row.PromotionClass == "PROMOTION_CLASS_HEAVY_CAVALRY") then return true end
			end
			return false
		end) or false
		Log("rider", { cavalry = m_rider })
	end
	return m_rider
end

function PlanResearch(player)
	local techs = player:GetTechs()
	local listed = false
	for _, name in ipairs(GROW_TECHS) do
		local row = GameInfo.Technologies[name]
		listed = listed or row and not techs:HasTech(row.Index) and techs:CanResearch(row.Index)
	end
	-- v35 had no plan after bombards, and went for sailing, astrology and irrigation.
	local path = m_grew and not listed and Try("tech_path", function() return TechPath(techs) end)
	if path then return path end
	return PickByPriority(GameInfo.Technologies, m_grew and GROW_TECHS or IsRider() and RIDER_TECH_PRIORITY or TECH_PRIORITY,
		function(r) return not techs:HasTech(r.Index) and techs:CanResearch(r.Index) end,
		function(r) return techs:GetResearchCost(r.Index) end)
end

function PlanCivic(player)
	local culture = player:GetCulture()
	return PickByPriority(GameInfo.Civics, CIVIC_PRIORITY,
		function(r) return not culture:HasCivic(r.Index) and culture:CanProgress(r.Index) end,
		function(r) return culture:GetCultureCost(r.Index) end)
end

-- A great scientist finished the technology in the middle of the turn (Poland v35, turn 105): the game still names it as
-- the one being researched, and at the same time waits for a new choice.
function NeedsChoice(what, done, current)
	local waits = Try("blocking", BlockingName) == "ENDTURN_BLOCKING_" .. what
	if (done or waits) and m_choice ~= what .. Turn() then
		m_choice = what .. Turn()
		Log("needs_choice", { what = what, current = current, done = done, waits = waits })
	end
	return done or waits
end

-- The next step towards one of these: the first technology on the way that can be researched now.
function TechPath(techs)
	if not GameInfo.TechnologyPrereqs then return nil end
	local needs = {}
	for row in GameInfo.TechnologyPrereqs() do
		needs[row.Technology] = needs[row.Technology] or {}
		table.insert(needs[row.Technology], row.PrereqTech)
	end
	local seen = {}
	local function step(name)
		local row = GameInfo.Technologies[name]
		if not row or seen[name] or techs:HasTech(row.Index) then return nil end
		seen[name] = true
		if techs:CanResearch(row.Index) then return row end
		for _, need in ipairs(needs[name] or {}) do
			local found = step(need)
			if found then return found end
		end
	end
	for _, goal in ipairs(TECH_GOALS) do
		local found = step(goal)
		if found then return found end
	end
end

function DoResearch(player)
	local current = player:GetTechs():GetResearchingTech()
	if current ~= -1 and not NeedsChoice("RESEARCH", player:GetTechs():HasTech(current), current) then Landed("research", current, "research"); return false end
	local row = PlanResearch(player)
	if not row then return false end
	local may, ask = MayAsk("research")
	if not may then return false end
	ask.what = row.Index
	local p = {}
	p[PlayerOperations.PARAM_TECH_TYPE] = row.Hash
	p[PlayerOperations.PARAM_INSERT_MODE] = PlayerOperations.VALUE_EXCLUSIVE
	UI.RequestPlayerOperation(Me(), PlayerOperations.RESEARCH, p)
	Log("research", { item = row.TechnologyType, try = ask.n })
	return true
end

function DoCivic(player)
	local current = player:GetCulture():GetProgressingCivic()
	if current ~= -1 and not NeedsChoice("CIVIC", player:GetCulture():HasCivic(current), current) then Landed("civic", current, "civic"); return false end
	local row = PlanCivic(player)
	if not row then return false end
	local may, ask = MayAsk("civic")
	if not may then return false end
	ask.what = row.Index
	local p = {}
	p[PlayerOperations.PARAM_CIVIC_TYPE] = row.Hash
	p[PlayerOperations.PARAM_INSERT_MODE] = PlayerOperations.VALUE_EXCLUSIVE
	UI.RequestPlayerOperation(Me(), PlayerOperations.PROGRESS_CIVIC, p)
	Log("civic", { item = row.CivicType, try = ask.n })
	return true
end

------------------------------------------------------------------ government, policies, pantheon
function Income(player)
	return Try("income", function()
		local treasury = player:GetTreasury()
		if not treasury.GetGoldYield or not treasury.GetTotalMaintenance then return nil end
		return treasury:GetGoldYield() - treasury:GetTotalMaintenance()
	end)
end

-- Poland v25: eight chariots ate the whole income, and from turn 37 to 53 there was no gold at all. Conscription,
-- known since turn 40, stayed behind Agoge, which does nothing for chariots; once adopted it brought 11 gold a turn.
function PolicyPriority()
	local player, first, list = Players[Me()], {}, {}
	local conscription = GameInfo.Policies["POLICY_CONSCRIPTION"]
	local active = conscription and Try("conscripted", function()
		local culture = player:GetCulture()
		for i = 0, culture:GetNumPolicySlots() - 1 do if culture:GetSlotPolicy(i) == conscription.Index then return true end end
		return false
	end)
	local income = Income(player) or player:GetTreasury():GetGoldBalance()   -- an empty treasury says the same
	if CountArmy(player) >= 5 and (active or income < LOW_INCOME) then first[1] = "POLICY_CONSCRIPTION" end
	for _, name in ipairs(first) do list[#list + 1] = name end
	if IsGrowing() then
		if CountCities(player) < GROW_CITIES then list[#list + 1] = "POLICY_COLONIZATION" end
		list[#list + 1] = "POLICY_NATURAL_PHILOSOPHY"
	end
	local legacy = Try("legacy_card", LegacyCard)
	local foot = legacy and CountFoot(player) >= FOOT_ARMY
	if foot then list[#list + 1] = legacy end
	for _, name in ipairs(m_grew and GROW_POLICIES or POLICY_PRIORITY) do
		if name == "POLICY_AGOGE" and IsRider() then name = "POLICY_MANEUVER" end
		if name == "POLICY_CHIVALRY" and not IsRider() then name = "POLICY_FEUDAL_CONTRACT" end
		if name ~= first[1] then list[#list + 1] = name end
	end
	if legacy and not foot then list[#list + 1] = legacy end
	return list
end

function Rank(policyIndex)
	local list = PolicyPriority()
	for i, name in ipairs(list) do
		local row = GameInfo.Policies[name]
		if row and row.Index == policyIndex then return i end
	end
	return #list + 1
end

-- Policies to slot in: { slotIndex -> policy row }. Fills empty slots, and replaces a
-- card with a better-ranked one only while changing policies costs nothing.
function RefreshPolicies(player, free)
	if m_refreshed == Turn() then return false end
	if m_asked.government and m_asked.government.done then return true end
	local row = GameInfo.Policies["POLICY_CONSCRIPTION"]
	if not free or not row or (Income(player) or 0) >= 0 then return false end
	local culture = player:GetCulture()
	for i = 0, culture:GetNumPolicySlots() - 1 do if culture:GetSlotPolicy(i) == row.Index then return true end end
	return false
end

function PlanPolicies(player)
	local culture = player:GetCulture()
	local used, picks, any = {}, {}, false
	local slots = culture:GetNumPolicySlots()
	local free = Try("policy_cost", function()
		return culture:GetCostToUnlockPolicies() == 0 and not culture:PolicyChangeMade()
	end)
	-- A new government empties the slots, though they still read as filled: Greece v25 and Poland v26 lost the upkeep of
	-- some 16 units, 11 to 16 gold a turn, the turn after Oligarchy. So put every card in again, once.
	local again = RefreshPolicies(player, free)
	for i = 0, slots - 1 do if not again then used[culture:GetSlotPolicy(i)] = true end end
	for i = 0, slots - 1 do
		local current = again and -1 or culture:GetSlotPolicy(i)
		if current == -1 or free then
			local slot = GameInfo.GovernmentSlots[culture:GetSlotType(i)].GovernmentSlotType
			local row = PickByPriority(GameInfo.Policies, PolicyPriority(),
				function(r)
					return not used[r.Index] and culture:IsPolicyUnlocked(r.Index)
						and not culture:IsPolicyObsolete(r.Index)
						and (r.GovernmentSlotType == slot or slot == "SLOT_WILDCARD")
				end,
				function(r) return r.Index end)
			if row and (current == -1 or Rank(row.Index) < Rank(current)) then used[row.Index] = true; picks[i] = row; any = true end
		end
	end
	return any and picks or nil, again
end

-- The request format is not documented, so each attempt uses a different one.
function PolicyRequest(culture, picks, attempt)
	local clear, add = {}, {}
	for slot, row in pairs(picks) do
		clear[#clear + 1] = slot
		add[slot] = attempt <= 2 and row.Hash or row.Index
	end
	if attempt == 2 then   -- rewrite every slot, keeping the current cards
		clear = {}
		for i = 0, culture:GetNumPolicySlots() - 1 do
			clear[#clear + 1] = i
			local current = culture:GetSlotPolicy(i)
			if not add[i] and current ~= -1 then add[i] = GameInfo.Policies[current].Hash end
		end
	elseif attempt == 4 then
		clear = {}
	end
	return clear, add
end

function DoPolicies(player)
	local culture = player:GetCulture()
	local last = m_asked.policy
	if last and last.want and not last.done then
		local ok = true
		for slot, row in pairs(last.want) do ok = ok and culture:GetSlotPolicy(slot) == row.Index end
		if ok then
			Confirm("policy")
			Log("policy_ok", { try = last.n })
			last.done = true
		end
	end
	local picks, again = PlanPolicies(player)
	if not picks then
		if last then last.done = true end
		return false
	end
	local may, ask = MayAsk("policy")
	if not may then return false end
	ask.want, ask.done = picks, nil
	if again then m_refreshed = Turn() end
	local clear, add = PolicyRequest(culture, picks, ask.n)
	local names = {}
	for _, row in pairs(picks) do
		names[#names + 1] = row.PolicyType
	end
	if ask.n == MAX_ATTEMPTS then m_problem = "정책 명령이 적용되지 않음" end
	culture:RequestPolicyChanges(clear, add)
	Log("policy", { items = table.concat(names, " "), try = ask.n })
	return true
end

function PlanGovernment(player)
	local culture = player:GetCulture()
	local current = GameInfo.Governments[culture:GetCurrentGovernment()]
	local tier = 0
	for i, names in ipairs(GOVERNMENT_TIERS) do
		for _, name in ipairs(names) do if current and current.GovernmentType == name then tier = i end end
	end
	if tier == 0 and current and current.GovernmentType ~= "GOVERNMENT_CHIEFDOM" then return nil end
	if tier > 0 then
		-- Only while it costs nothing: when a civic has just been completed.
		if not Try("policy_cost", function() return culture:GetCostToUnlockPolicies() == 0 and not culture:PolicyChangeMade() end) then return nil end
		if current.GovernmentType == "GOVERNMENT_OLIGARCHY" and CountFoot(player) >= FOOT_ARMY and not HasThrone(player) then return nil end
	end
	for i = #GOVERNMENT_TIERS, tier + 1, -1 do
		for _, name in ipairs(GOVERNMENT_TIERS[i]) do
			local row = GameInfo.Governments[name]
			if row and culture:IsGovernmentUnlocked(row.Hash) then return row end
		end
	end
end

-- Melee and anti-cavalry: Oligarchy and the card it leaves behind do nothing for riders, archers and engines.
function IsFoot(info)
	return info.PromotionClass == "PROMOTION_CLASS_MELEE" or info.PromotionClass == "PROMOTION_CLASS_ANTI_CAVALRY"
end

function CountFoot(player)
	local n = 0
	for _, unit in player:GetUnits():Members() do if IsArmy(unit) and IsFoot(UnitInfo(unit)) then n = n + 1 end end
	return n
end

-- A building of the first tier in the government plaza: with it the first government leaves its bonus behind as a card.
function HasThrone(player)
	return Try("has_throne", function()
		for _, city in player:GetCities():Members() do
			for _, name in ipairs({ "BUILDING_GOV_CONQUEST", "BUILDING_GOV_WIDE", "BUILDING_GOV_TALL" }) do
				local row = GameInfo.Buildings[name]
				if row and city:GetBuildings():HasBuilding(row.Index) then return true end
			end
		end
		return false
	end)
end

function LegacyCard()
	for row in GameInfo.Policies() do
		if row.PolicyType:find("OLIGARCH") then return row.PolicyType end
	end
end

function DoGovernment(player)
	local row = PlanGovernment(player)
	if not row then
		if m_asked.government then m_asked.government.done = true end
		return false
	end
	local may, ask = MayAsk("government")
	if not may then return false end
	player:GetCulture():RequestChangeGovernment(row.Hash)
	Log("government", { item = row.GovernmentType, try = ask.n })
	return true
end

function PlanPantheon(player)
	if not player:GetReligion():CanCreatePantheon() then return nil end
	return PickByPriority(GameInfo.Beliefs, PANTHEON_PRIORITY,
		function(r)
			return r.BeliefClassType == "BELIEF_CLASS_PANTHEON" and not Game.GetReligion():IsInSomePantheon(r.Index)
		end,
		function(r) return r.Index end)
end

function DoPantheon(player)
	local row = PlanPantheon(player)
	if not row then
		if m_asked.pantheon then m_asked.pantheon.done = true end
		return false
	end
	local may, ask = MayAsk("pantheon")
	if not may then return false end
	local p = {}
	p[PlayerOperations.PARAM_BELIEF_TYPE] = row.Hash
	p[PlayerOperations.PARAM_INSERT_MODE] = PlayerOperations.VALUE_EXCLUSIVE
	UI.RequestPlayerOperation(Me(), PlayerOperations.FOUND_PANTHEON, p)
	Log("pantheon", { item = row.BeliefType, try = ask.n })
	return true
end

-- Appoints a new governor. Promoting them is still up to the player.
-- The next promotion for a governor in office: v34 spent seven titles on seven governors, the last without a city.
function PlanGovernorPromotion(governors)
	local first, best
	for _, name in ipairs(GOVERNOR_PRIORITY) do
		local row = GameInfo.Governors[name]
		if row and governors:HasGovernor(row.Hash) then
			for set in GameInfo.GovernorPromotionSets() do
				local promotion = set.GovernorType == name and GameInfo.GovernorPromotions[set.GovernorPromotion]
				if promotion and governors:CanEarnPromotion(row.Hash, promotion.Hash) then
					for i, want in ipairs(GOVERNOR_PROMOTIONS) do
						if promotion.GovernorPromotionType:find(want .. "$") and (not first or i < first.rank) then
							first = { governor = row, promotion = promotion, rank = i }
						end
					end
					if not best then best = { governor = row, promotion = promotion } end
				end
			end
		end
	end
	return first, best
end

function DoGovernorPromotion(player)
	if Turn() < m_noPromotion then return false end
	local governors = player:GetGovernors()
	if not governors:CanAppoint() or not GameInfo.GovernorPromotionSets then return false end
	LogApi("Governors", governors)
	LogApi("GovernorOperations", PlayerOperations, "GOVERNOR")
	local first, best = PlanGovernorPromotion(governors)
	local free = false          -- a city without a governor, for a new one
	for _, city in player:GetCities():Members() do free = free or not city:GetAssignedGovernor() end
	local plan = first or not free and best
	if not plan then return false end
	local may, ask = MayAsk("governor_promotion")
	if not may then
		if ask == nil and m_asked.governor_promotion.n >= MAX_ATTEMPTS and m_clock - m_asked.governor_promotion.at >= RETRY_SECONDS then
			m_noPromotion = Turn() + 10         -- not accepted: spend the title on somebody new
			m_asked.governor_promotion.done = true
			return false
		end
		return true
	end
	if ask.what ~= plan.promotion.Hash then ask.what, ask.n = plan.promotion.Hash, 1 end
	local key = ask.n % 2 == 1 and "Index" or "Hash"
	UI.RequestPlayerOperation(Me(), PlayerOperations.PROMOTE_GOVERNOR, { [PlayerOperations.PARAM_GOVERNOR_TYPE] = plan.governor[key],
		[PlayerOperations.PARAM_GOVERNOR_PROMOTION_TYPE] = plan.promotion[key] })
	Log("governor_promotion", { item = plan.promotion.GovernorPromotionType, try = ask.n })
	return true
end

function PlanGovernor(player)
	local governors = player:GetGovernors()
	if not governors:CanAppoint() then return nil end
	for _, name in ipairs(GOVERNOR_PRIORITY) do
		local row = GameInfo.Governors[name]
		if row and not governors:HasGovernor(row.Hash) then return row end
	end
end

function DoGovernor(player)
	local row = PlanGovernor(player)
	if not row then
		if m_asked.governor then m_asked.governor.done = true end
		return false
	end
	local may, ask = MayAsk("governor")
	if not may then return false end
	local p = {}
	p[PlayerOperations.PARAM_GOVERNOR_TYPE] = ask.n % 2 == 1 and row.Index or row.Hash
	UI.RequestPlayerOperation(Me(), PlayerOperations.APPOINT_GOVERNOR, p)
	Log("governor", { item = row.GovernorType, try = ask.n })
	return true
end

-- Loyalty of a city and its change per turn.
function Loyalty(city)
	local identity = Try("loyalty", function() return city:GetCulturalIdentity() end)
	if not identity then return 100, 0 end
	return Try("loyalty_now", function() return identity:GetLoyalty() end) or 100,
		Try("loyalty_change", function() return identity:GetLoyaltyPerTurn() end) or 0
end

-- Puts an idle governor into the least loyal city without one. A city about to break away
-- gets one from a safe city if nobody is idle.
function PlaceGovernor(player)
	local governors, idle, busy = player:GetGovernors(), {}, {}
	for row in GameInfo.Governors() do
		if governors:HasGovernor(row.Hash) then
			local city = Try("governor_city", function() return governors:GetGovernor(row.Hash):GetAssignedCity() end)
			if not city then idle[#idle + 1] = row else busy[#busy + 1] = { row = row, city = city } end
		end
	end
	local target, worst
	for _, city in player:GetCities():Members() do
		if not Try("city_governor", function() return city:GetAssignedGovernor() end) then
			local now, change = Loyalty(city)
			local outlook = now + 10 * change
			if not target or outlook < worst then target, worst = city, outlook end
		end
	end
	if not target then return false end
	if #idle == 0 then
		local now, change = Loyalty(target)
		if now >= SHAKY_LOYALTY or change >= 0 or Turn() - m_governorMoved < GOVERNOR_STAY then return false end
		for _, b in ipairs(busy) do
			local there, trend = Loyalty(b.city)
			if there >= 100 and trend >= 0 then idle[#idle + 1] = b.row end
		end
	end
	if #idle == 0 then return false end
	local may, ask = MayAsk("place_governor")
	if not may then return false end
	m_governorMoved = Turn()
	local row = idle[(ask.n - 1) % #idle + 1]
	local p = {}
	p[PlayerOperations.PARAM_GOVERNOR_TYPE] = row.Index
	p[PlayerOperations.PARAM_PLAYER_ONE] = Me()
	p[PlayerOperations.PARAM_CITY_DEST] = target:GetID()
	UI.RequestPlayerOperation(Me(), PlayerOperations.ASSIGN_GOVERNOR, p)
	Log("place_governor", { item = row.GovernorType, city = target:GetID(), try = ask.n, loyalty = (Loyalty(target)) })
	return true
end

------------------------------------------------------------------ the enemy capital
function AtWarWith(playerID)
	return Players[Me()]:GetDiplomacy():IsAtWarWith(playerID)
end

function HomePlot()
	local home
	for _, city in Players[Me()]:GetCities():Members() do home = home or city end
	for _, unit in Players[Me()]:GetUnits():Members() do home = home or unit end
	return home and Map.GetPlot(home:GetX(), home:GetY())
end

-- The target at (x, y), or nil if not seen or there cannot be a land route. sure = a route is known.
function AsTarget(p, x, y, city)
	local home = HomePlot()
	if not home or not PlayersVisibility[Me()]:IsRevealed(x, y) then return nil end
	local sure = Field(x, y, true)[home:GetIndex()] ~= nil
	if not sure and not Field(x, y)[home:GetIndex()] then return nil end
	local distance = Map.GetPlotDistance(home:GetX(), home:GetY(), x, y)
	for _, own in Players[Me()]:GetCities():Members() do    -- cities taken on the way bring us closer
		distance = math.min(distance, Map.GetPlotDistance(own:GetX(), own:GetY(), x, y))
	end
	return { player = p:GetID(), x = x, y = y, city = city, minor = not p:IsMajor(), sure = sure, distance = distance }
end

-- Nearest city that passes accept(player, city); those with a known route first.
function NearestCity(accept)
	local best
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() then
			for _, city in p:GetCities():Members() do
				local t = accept(p, city) and AsTarget(p, city:GetX(), city:GetY(), city)
				if t and (not best or (t.sure and not best.sure)
					or (t.sure == best.sure and t.distance < best.distance)) then best = t end
			end
		end
	end
	return best
end

-- Their borders are in sight but no city: head for the nearest piece of their land. War opens the border.
function FindBorder()
	if Turn() < BLIND_TURN then return nil end
	local function target(plot)
		local p = plot and plot:GetOwner() ~= -1 and plot:GetOwner() ~= Me() and Players[plot:GetOwner()]
		return p and p:IsMajor() and not plot:IsWater() and not plot:IsImpassable() and AsTarget(p, plot:GetX(), plot:GetY()) or nil
	end
	local kept = m_blind and target(Map.GetPlotByIndex(m_blind))
	if kept then return kept end       -- stay with one plot, or the army would gather anew each turn
	local best
	for i = 0, Map.GetPlotCount() - 1 do
		local plot = Map.GetPlotByIndex(i)
		if plot:GetOwner() ~= -1 and PlayersVisibility[Me()]:IsRevealed(plot:GetX(), plot:GetY()) then
			local t = target(plot)
			if t and t.sure and (not best or t.distance < best.distance) then best, m_blind = t, i end
		end
	end
	return best
end

-- The enemy's original capital: taking it wins the game. Not seen yet: whatever of theirs is.
function FindCapital()
	local capital = NearestCity(function(p, city) return p:IsMajor() and city:IsOriginalCapital() end)
	if capital then
		capital.capital = true
		return capital
	end
	return NearestCity(function(p) return p:IsMajor() end) or FindBorder()
end

function IsFar(goal)
	return Turn() >= FAR_TURN and (not goal or goal.distance > FAR_DISTANCE or not goal.capital or not goal.sure)
end

function IsFreeCities(p)
	return Try("free_cities", function()
		return PlayerConfigurations[p:GetID()]:GetCivilizationTypeName() == "CIVILIZATION_FREE_CITIES"
	end) or false
end

-- A city worth taking before the enemy capital, while that is unknown, far away or behind walls we
-- cannot break yet: a city-state, a city that broke away, or another city of the same enemy.
-- The army heals there, and the next march starts from there.
-- The city we are attacking on the way, if it has taken real damage: it would only heal behind our backs.
function Begun(goal)
	if not m_target or not m_targetOwner or (goal and m_target == goal.x .. "," .. goal.y) or not AtWarWith(m_targetOwner) then return nil end
	for _, city in Players[m_targetOwner]:GetCities():Members() do
		local x, y = city:GetX(), city:GetY()
		if m_target == x .. "," .. y then
			local t = AsTarget(Players[m_targetOwner], x, y, city)
			local o = t and CityOutlook(t)
			if o and o.walls <= 0 and o.district:GetDamage(DefenseTypes.DISTRICT_GARRISON)
				>= BEGUN * o.district:GetMaxDamage(DefenseTypes.DISTRICT_GARRISON) then return t end
		end
	end
end

-- After growing: the first city on the way there. v34 aimed at the capital behind it, stood in a neck of land in front of
-- Chicago from turn 96 to 123, under its fire, and attacked neither.
function FirstCity(goal, outlook)
	if not goal or not goal.city or goal.minor then return nil end
	-- Not in the middle of an attack: our own crowd makes the way there longer. Poland v37 had the walls of one city down
	-- to 35, looked at two others for three turns, and had to begin again.
	-- And v39 changed its mind four times between two attacks on the same city, from turn 90 to 97.
	-- Only a city we did attack: in v42 a missionary brought the war on turn 71, the capital came into sight a turn later,
	-- and for the rest of the game the army walked past it to a lesser city, one by one.
	if (m_assault or m_grew and m_fought == m_target) and AtWarWith(goal.player) then
		for _, city in Players[goal.player]:GetCities():Members() do
			if m_target == city:GetX() .. "," .. city:GetY() then
				local t = AsTarget(Players[goal.player], city:GetX(), city:GetY(), city)
				if t then return t end
			end
		end
	end
	local home = HomePlot():GetIndex()
	local limit = Field(goal.x, goal.y, false, true)[home]
	if not limit then return nil end
	local best, bestWalk
	for _, city in Players[goal.player]:GetCities():Members() do
		local x, y = city:GetX(), city:GetY()
		local t = (x ~= goal.x or y ~= goal.y) and AsTarget(Players[goal.player], x, y, city)
		local o = t and CityOutlook(t)
		local walk = o and Field(x, y, false, true)[home]
		if walk and walk + FIRST_CITY_GAIN <= limit and t.sure then
			if m_target == x .. "," .. y then return t end      -- finish what we started
			if (not outlook or o.needed <= outlook.needed + FIRST_CITY_GAIN) and (not best or walk < bestWalk) then best, bestWalk = t, walk end
		end
	end
	return best
end

function FindStep(goal)
	local outlook = goal and CityOutlook(goal)
	local walled = outlook and outlook.walls > 0 and not CanBreach(Players[Me()])
	-- Once the attack on the enemy capital is under way, more defenders are no reason to leave.
	if m_assault and goal and m_target == goal.x .. "," .. goal.y and not walled then return nil end
	local begun = Try("begun", function() return Begun(goal) end)
	if begun then return begun end
	if m_grew then
		local first = Try("first_city", function() return FirstCity(goal, outlook) end)
		if first then return first end
	end
	local atWar = goal and AtWarWith(goal.player)
	local ram = outlook and outlook.walls > 0 and not walled   -- even with a ram, an open city nearby is quicker
	local hard = outlook and (outlook.walls > 0 or outlook.needed >= HARD)
	if not m_assault and not hard and not IsFar(goal) then return nil end
	local best
	for _, p in ipairs(PlayerManager.GetAlive()) do
		local id = p:GetID()
		local minor = not p:IsMajor()
		if id ~= Me() and not m_refused[id] and not (p.IsBarbarian and p:IsBarbarian())
			and ((minor and not ram) or (goal and id == goal.player) or m_targetOwner == id)
			-- Leave the ones the player's envoys have won over alone.
			and not (minor and Try("suzerain", function() return p.GetInfluence and p:GetInfluence():GetSuzerain() end) == Me()) then
			for _, city in p:GetCities():Members() do
				local x, y = city:GetX(), city:GetY()
				local isGoal = goal and goal.x == x and goal.y == y
				local t = not isGoal and AsTarget(p, x, y, city)
				-- Greece v23 spent turns 31 to 41 on a city-state that would have broken away at once, and razed it.
				if t and minor and m_target ~= x .. "," .. y and not StaysLoyal(x, y) then t = nil end
				local o = t and t.sure and CityOutlook(t)
				if o then
					local easy = o.walls <= 0 and o.needed < LONG_SIEGE
					-- Poland v25 found the capital on turn 40, nearer than the city it had picked before, and marched past it
					-- into the fire of both.
					local beyond = not minor and goal and goal.capital and goal.sure and goal.distance < t.distance + STEP_GAIN
						-- Poland v27 marched past the capital, walled by then, to a lesser city just as walled and died in the
						-- fire of both. Hard or not: elsewhere only if that is clearly the easier one.
						and (not hard or o.walls > 0 or outlook.walls <= 0 and o.needed >= outlook.needed)
						-- v30 and v31 called off an attack that had just begun, for a capital too strong for those present.
						and not (m_assault and m_target == x .. "," .. y and AtWarWith(id) and not CarryOn(Players[Me()], goal))
					if beyond then
						-- not a step towards the capital
					elseif m_target == x .. "," .. y then
						-- Finish what we started, unless it proves too strong before the war has begun. Too strong is HARD:
						-- with ASSAULT_UNITS at 8 any three guards made Poland drop a city-state after 17 turns of gathering.
						-- But once a rival is known, a guarded city-state only costs time: Poland stood before an American
						-- capital without walls on turn 45 in v25; from v26 on it took Hattusa first, came on turn 62 to 68,
						-- and found walls and better soldiers.
						local rival = minor and goal and not goal.minor and goal.city and goal.sure
						if easy or (o.walls <= 0 and o.needed < HARD and not rival) or (AtWarWith(id) and (o.walls <= 0 or CanBreach(Players[Me()]))) then return t end
					elseif easy and (hard or IsFar(goal)) and (not atWar or AtWarWith(id)) then
						local rest = goal and Map.GetPlotDistance(x, y, goal.x, goal.y)
						local onWay = goal and rest < goal.distance and t.distance + rest <= goal.distance + STEP_DETOUR
						local near = t.distance <= MINOR_DISTANCE
							and (not minor or IsFreeCities(p) or CountCities(Players[Me()]) < LATE_CITIES)
						if (onWay or near) and (not best or t.distance < best.distance) then best = t end
					end
				end
			end
		end
	end
	return best
end

-- What the army is after: the enemy capital, or an easier city first (see FindStep).
function IsGrowing() return m_growth == true end

function UpdateGrowth(goal)
	local near = goal and goal.capital and goal.sure and goal.distance <= RUSH_DISTANCE
	local was, why = m_growth, nil
	if m_growth == nil then
		if Turn() >= GROW_TURN and not near and not m_assault then m_growth, m_grew, why = true, true, "far" end
	elseif m_growth then
		local player = Players[Me()]
		local crossbows = GameInfo.Technologies["TECH_MACHINERY"]
		if near and Turn() < RUSH_KNOWN_BY then m_growth, m_grew, why = false, false, "near"
		elseif Turn() >= GROW_UNTIL then m_growth, why = false, "time"
		elseif crossbows and player:GetTechs():HasTech(crossbows.Index) and CountArmy(player) >= GROW_FORCE then m_growth, why = false, "strong" end
	end
	if m_growth ~= was then Log("growth", { on = m_growth, why = why, distance = goal and goal.distance, capital = goal and goal.capital }) end
end

function FindTarget()
	if m_foundAt ~= m_clock then       -- asked for every unit: work it out once per tick
		local goal = FindCapital()
		UpdateGrowth(goal)
		m_foundAt, m_found = m_clock, { goal = goal, target = not IsGrowing() and (FindStep(goal) or goal) or nil }
	end
	return m_found.target
end

function FindGoal()
	FindTarget()
	return m_found.goal
end

-- Poland v35 sent trebuchets, bombards and men-at-arms scouting in the middle of the siege.
function MayScout(unit)
	local info = UnitInfo(unit)
	return Shot(info) == 0 and ((info.Combat or 0) <= MIN_FIGHTER or not FindTarget())
end

-- Units that look for the enemy: many while there is nothing to attack, a few until the way to
-- their capital is known. The others stay together, and near home.
function Explores(unit)
	local goal = FindGoal()
	if goal and goal.capital and goal.sure then return false end
	if m_grew and not MayScout(unit) then return false end
	local n, limit = 0, (FindTarget() or IsGrowing()) and KEEP_EXPLORING or EXPLORERS
	for _, u in Players[Me()]:GetUnits():Members() do
		if (GameInfo.Units[u:GetUnitType()].Combat or 0) >= MIN_FIGHTER and u:GetDamage() < TIRED and (not m_grew or MayScout(u)) then
			if u:GetID() == unit:GetID() then return true end
			n = n + 1
			if n >= limit then return false end
		end
	end
	return false
end

-- The city's strength and walls as its banner shows them, and how many units taking it needs.
function CityOutlook(target)
	if not target.city then return nil end
	return Try("city_outlook", function()
		local district = Players[target.player]:GetDistricts():FindID(target.city:GetDistrictID())
		local defence = district:GetDefenseStrength()
		local walls = district:GetMaxDamage(DefenseTypes.DISTRICT_OUTER) - district:GetDamage(DefenseTypes.DISTRICT_OUTER)
		local health = district:GetMaxDamage(DefenseTypes.DISTRICT_GARRISON)
		local total, n = 0, 0
		local government = GameInfo.Governments[Players[Me()]:GetCulture():GetCurrentGovernment()]
		local bonus = government and government.GovernmentType == "GOVERNMENT_OLIGARCHY" and 4 or 0
		for _, unit in Players[Me()]:GetUnits():Members() do
			local info = GameInfo.Units[unit:GetUnitType()]
			if (info.Combat or 0) >= MIN_FIGHTER then total, n = total + info.Combat + (IsFoot(info) and bonus or 0), n + 1 end
		end
		local strength = n > 0 and total / n or MIN_FIGHTER
		-- The game's damage formula: 30 at equal strength, e-fold per 25 points.
		local edge = math.exp((strength - defence - FIGHT_MARGIN) / 25)
		local perUnit = 30 * edge * 100 / (30 / edge)   -- damage one unit deals before it is spent
		local needed = math.ceil((HEALING_ALLOWANCE * health + walls) / perUnit)
		-- Their units around the city, as many as were ever in sight.
		local key, around = target.x .. "," .. target.y, 0
		for _, unit in Players[target.player]:GetUnits():Members() do
			local x, y = unit:GetX(), unit:GetY()
			if (GameInfo.Units[unit:GetUnitType()].Combat or 0) > 0 and PlayersVisibility[Me()]:IsVisible(x, y)
				and Map.GetPlotDistance(target.x, target.y, x, y) <= RALLY_DISTANCE then around = around + 1 end
		end
		-- At war with the city in sight, those killed drop out again, one per turn.
		if AtWarWith(target.player) and PlayersVisibility[Me()]:IsVisible(target.x, target.y) and m_defendersTurn[key] ~= Turn() then
			m_defendersTurn[key] = Turn()
			m_defenders[key] = (m_defenders[key] or 0) - 1
		end
		m_defenders[key] = math.max(m_defenders[key] or 0, around)
		needed = math.max(ASSAULT_UNITS, needed) + math.max(0, m_defenders[key] - DEFENDERS_FREE)
		return { defence = defence, walls = walls, district = district, seen = PlayersVisibility[Me()]:IsVisible(target.x, target.y), defenders = m_defenders[key],
			needed = math.max(ASSAULT_UNITS, math.min(MAX_NEEDED, needed)) }
	end)
end

------------------------------------------------------------------ production
function WantsSettler(player, limit)
	-- A city-state in our sights is the better extra city: army first.
	local target = FindTarget()
	if target and target.minor then
		local outlook, army = CityOutlook(target), 0
		for _, unit in player:GetUnits():Members() do
			if (UnitInfo(unit).Combat or 0) >= MIN_FIGHTER then army = army + 1 end
		end
		if army < (outlook and outlook.needed or ASSAULT_UNITS) + KEEP_EXPLORING then return false end
	end
	local n = CountCities(player)
	local cities = n
	for _, unit in player:GetUnits():Members() do
		local info = UnitInfo(unit)
		if info and info.FoundCity then n = n + 1 end
	end
	local settler = GameInfo.Units["UNIT_SETTLER"]
	for _, city in player:GetCities():Members() do
		if settler and city:GetBuildQueue():GetCurrentProductionTypeHash() == settler.Hash then n = n + 1 end
	end
	local home = HomePlot()
	local site, worth
	if home then           -- asked for every city and purchase: work it out once per turn and city
		local key = Turn() .. ":" .. cities
		if m_sites.key ~= key then
			m_sites.key = key
			m_sites.home = { FindCitySite(home) }
		end
		site, worth = m_sites.home[1], m_sites.home[2]
	end
	if home and not (site and worth >= SITE_LEAST) then return false end      -- nowhere worth going
	if IsGrowing() then return n < (limit or GROW_CITIES) and n - cities < 2 end
	if limit then return n < limit end
	return n < ((IsFar(FindGoal()) or Turn() >= RUSH_UNTIL_TURN) and LATE_CITIES or RUSH_CITIES)
end

-- Strength from a distance; siege engines have theirs in a column of its own.
function Shot(info) return math.max(info.RangedCombat or 0, info.Bombard or 0) end
function IsSiege(unit) return (UnitInfo(unit).Bombard or 0) > 0 end

function IsArmy(unit)
	local info = UnitInfo(unit)
	return info and ((info.Combat or 0) >= MIN_FIGHTER or Shot(info) >= MIN_RANGED)
		and info.FormationClass == "FORMATION_CLASS_LAND_COMBAT"
end

function IsRanged(unit) return Shot(UnitInfo(unit)) >= MIN_RANGED end

-- Archers once there are enough soldiers in front of them.
function WantsRanged(player)
	local army, ranged = 0, 0
	for _, unit in player:GetUnits():Members() do
		if IsArmy(unit) then
			army = army + 1
			if IsRanged(unit) then ranged = ranged + 1 end
		end
	end
	return FindTarget() ~= nil and army - ranged >= RAM_PARTY and ranged < RANGED_SHARE * army
end

-- v34 lost 10 gold a turn with an empty treasury from turn 95 on and went on training soldiers, who disbanded.
function IsBroke(player)
	local income = Income(player)
	if not income then return false end
	-- Poland v36 ordered six knights and trebuchets while it still made money, and lost 17 a turn once they were there.
	if m_grew then
		Try("upkeep", function()
			for _, city in player:GetCities():Members() do
				local hash = city:GetBuildQueue():GetCurrentProductionTypeHash()
				for row in GameInfo.Units() do
					if row.Hash == hash and (row.Combat or 0) >= MIN_FIGHTER then income = income - UPKEEP end
				end
			end
		end)
	end
	return income < 0 and player:GetTreasury():GetGoldBalance() < -BROKE_TURNS * income
end

function WantsSiege(player, outlook)
	-- From afar a city looks as it did when we last saw it: Poland v37 read "no walls" from turn 71 to 86, met 50 on arrival,
	-- and had its first engines there on turn 105.
	if not outlook or outlook.walls <= 0 and (not m_grew or outlook.seen ~= false) then return false end
	local n = 0
	for _, unit in player:GetUnits():Members() do if IsSiege(unit) then n = n + 1 end end
	for _, city in player:GetCities():Members() do
		for row in GameInfo.Units() do
			if (row.Bombard or 0) > 0 and city:GetBuildQueue():GetCurrentProductionTypeHash() == row.Hash then n = n + 1 end
		end
	end
	if m_grew then return n < (outlook.walls > 0 and GROW_ENGINES or OPEN_ENGINES) end
	return n < SIEGE_ENGINES + (outlook.defence >= STRONG_CITY and 2 or 0)
end
function BestSiege(can)
	local best
	for row in GameInfo.Units() do
		if row.FormationClass == "FORMATION_CLASS_LAND_COMBAT" and not row.MustPurchase and (row.Bombard or 0) > 0
			and (not best or row.Bombard > best.Bombard) and can(row) then best = row end
	end
	return best
end
function BestRanged(can)
	local best, bestWorth
	for row in GameInfo.Units() do
		if row.FormationClass == "FORMATION_CLASS_LAND_COMBAT" and not row.MustPurchase and (row.RangedCombat or 0) >= MIN_RANGED then
			local worth = math.exp(2 * row.RangedCombat / 25) / math.max(row.Cost or 1, 1)
			if (not best or worth > bestWorth) and can(row) then best, bestWorth = row, worth end
		end
	end
	return best
end

function CountArmy(player)
	local n = 0
	for _, unit in player:GetUnits():Members() do if IsArmy(unit) then n = n + 1 end end
	return n
end

function IsRam(unit) return UnitInfo(unit).UnitType == "UNIT_BATTERING_RAM" end

-- Poland v28: the only ram was lost on turn 69, no other could be had, and 36 units stood before 50 points of wall
-- until turn 87. Arrows do half damage to walls, catapults all of it.
function Firepower(player, near)
	local n = 0
	for _, unit in player:GetUnits():Members() do
		if IsArmy(unit) and IsRanged(unit) and not m_healing[unit:GetID()] and (not near or near(unit)) then
			n = n + (IsSiege(unit) and SIEGE_WORTH or 1)
		end
	end
	return n
end
function CanBreach(player) return CountRams(player) > 0 or Firepower(player) >= WALL_BREAKERS end

function CountRams(player)
	local n = 0
	for _, unit in player:GetUnits():Members() do if IsRam(unit) then n = n + 1 end end
	return n
end

-- One battering ram next to the city lets all our melee units hit its walls at full strength.
-- Will the city have walls by the time we are done with it? City-states without walls rarely build them.
function ExpectsWalls(target)
	local outlook = target and CityOutlook(target)
	if not outlook then return false end
	if outlook.walls > 0 or outlook.needed >= LONG_SIEGE then return true end
	if target.minor then return false end
	return Turn() + target.distance / 2 + SIEGE_TURNS >= WALLS_BY_TURN
end

function WantsRam(player)
	local target = FindTarget()
	if CountRams(player) > 0 or not ExpectsWalls(target) then return false end
	-- Only against walls that stand: in five games of Greece the ram waited for walls that never came, for a soldier and a half each.
	if CityOutlook(target).walls <= 0 then return false end
	local ram = GameInfo.Units["UNIT_BATTERING_RAM"]
	for _, city in player:GetCities():Members() do
		if ram and city:GetBuildQueue():GetCurrentProductionTypeHash() == ram.Hash then return false end
	end
	return ram ~= nil
end

-- Cavalry gets no help from a ram.
function UsesRam(row)
	return row.PromotionClass == nil or row.PromotionClass == "PROMOTION_CLASS_MELEE"
		or row.PromotionClass == "PROMOTION_CLASS_ANTI_CAVALRY"
end

-- Fighting power per production: strength counts both for damage dealt and damage taken.
function Worth(row)
	return math.exp(2 * row.Combat / 25) / math.max(row.Cost or 1, 1)
end

-- Best value land unit that passes can(row); picks up unique units of any civ by itself.
function BestMilitary(can)
	local best
	local target, party = FindTarget(), 0
	for _, unit in Players[Me()]:GetUnits():Members() do
		if IsArmy(unit) and not IsRanged(unit) and UsesRam(UnitInfo(unit)) then party = party + 1 end
	end
	local outlook = target and CityOutlook(target)
	-- Riders go on with chariots until walls really stand: warriors for a ram that is not built yet are no help.
	local foot = outlook and (outlook.walls > 0 or (party < RAM_PARTY and not IsRider() and ExpectsWalls(target)))
	for row in GameInfo.Units() do
		if row.FormationClass == "FORMATION_CLASS_LAND_COMBAT" and not row.MustPurchase and (not foot or UsesRam(row))
			and (row.RangedCombat or 0) == 0 and (row.Bombard or 0) == 0
			and (row.Combat or 0) >= MIN_FIGHTER and (not best or Worth(row) > Worth(best)) and can(row) then
			best = row
		end
	end
	return best
end

-- Gold buys a settler while we want cities, otherwise the best unit: { city, row, params }, or nil.
-- Libraries and universities make the difference in technology: v42 stood at 38 science from turn 78 to 108 with up to
-- 400 gold unspent, and bought chariots before.
function PlanBuildingPurchase(player)
	if not CityCommandTypes.PARAM_BUILDING_TYPE then return nil end
	for _, name in ipairs({ "BUILDING_LIBRARY", "BUILDING_MONUMENT", "BUILDING_UNIVERSITY" }) do
		for _, city in player:GetCities():Members() do
			local making = city:GetBuildQueue():GetCurrentProductionTypeHash()
			for _, row in ipairs(Variants(GameInfo.Buildings, GameInfo.BuildingReplaces, "CivUniqueBuildingType", "ReplacesBuildingType", name)) do
				local p = { [CityCommandTypes.PARAM_BUILDING_TYPE] = row.Hash, [CityCommandTypes.PARAM_YIELD_TYPE] = GameInfo.Yields["YIELD_GOLD"].Index }
				if making ~= row.Hash and CityManager.CanStartCommand(city, CityCommandTypes.PURCHASE, p) then
					return { city = city, row = row, params = p }
				end
			end
		end
	end
end

function PlanPurchase(player)
	if m_grew and IsBroke(player) then return nil end
	local target = FindTarget()
	local settle = not target and WantsSettler(player)
	local outlook = target and CityOutlook(target)
	local ram = WantsRam(player) and GameInfo.Units["UNIT_BATTERING_RAM"]
	local archer = WantsRanged(player)
	local full = CountArmy(player) >= math.max(MAX_ARMY, outlook and outlook.needed + WAVE_UNITS or 0)
	local builder = not settle and not ram and not m_clearing
		and (not m_assault or CountArmy(player) >= (outlook and outlook.needed or 0) + WAVE_UNITS)
		and not AttackIsOn(player)
		and (Turn() >= BUILDER_TURN or CountArmy(player) >= (outlook and outlook.needed + WAVE_UNITS or MAX_ARMY))
		and WantsBuilder(player) and GameInfo.Units["UNIT_BUILDER"]
	local calm = m_grew and not settle and (IsGrowing() and CountArmy(player) >= GROW_ARMY or full or Turn() < m_holdUntil)
	if calm then
		local plan = Try("building_purchase", function() return PlanBuildingPurchase(player) end)
		if plan then return plan end
		if not builder and Turn() < (IsGrowing() and GROW_ARM or m_holdUntil) then return nil end
	end
	if not settle and not ram and not archer and not builder and full then return nil end
	for _, city in player:GetCities():Members() do
		local p = {}
		local function can(row)
			p[CityCommandTypes.PARAM_UNIT_TYPE] = row.Hash
			return CityManager.CanStartCommand(city, CityCommandTypes.PURCHASE, p)
		end
		p[CityCommandTypes.PARAM_MILITARY_FORMATION_TYPE] = MilitaryFormationTypes.STANDARD_MILITARY_FORMATION
		p[CityCommandTypes.PARAM_YIELD_TYPE] = GameInfo.Yields["YIELD_GOLD"].Index
		local row = GameInfo.Units["UNIT_SETTLER"]
		if not settle then
			local queue = city:GetBuildQueue()
			local function known(r) return queue:CanProduce(r.Hash, false, true) end
			row = ram and known(ram) and ram or builder and known(builder) and builder or (archer and BestRanged(known)) or (not full and BestMilitary(known)) or nil
		end
		-- Poland v31 sat on 200 to 260 gold from turn 74 to 91, saving for a crossbowman while the front melted.
		if row and not can(row) and not settle and not full and player:GetTreasury():GetGoldBalance() >= IDLE_GOLD then
			local queue = city:GetBuildQueue()
			local function now(r) return queue:CanProduce(r.Hash, false, true) and can(r) end
			row = archer and BestRanged(now) or BestMilitary(now) or row
		end
		if row and can(row) then   -- save up rather than buy something weaker
			p[CityCommandTypes.PARAM_UNIT_TYPE] = row.Hash
			return { city = city, row = row, params = p }
		end
	end
end

function DoPurchase(player)
	if m_asked.purchase then return false end   -- once per turn
	local plan = PlanPurchase(player)
	if not plan then return false end
	m_asked.purchase = { n = 1, at = m_clock, done = true }
	Log("purchase", { item = plan.row.UnitType or plan.row.BuildingType, gold = player:GetTreasury():GetGoldBalance() })
	CityManager.RequestCommand(plan.city, CityCommandTypes.PURCHASE, plan.params)
	return true
end

-- Room for another trade route? Greece v23 had two and used none, and its gold stood at zero from turn 57 on.
function WantsTrader(player)
	return Try("wants_trader", function()
		local trade, n = player:GetTrade(), 0
		for _, unit in player:GetUnits():Members() do if UnitInfo(unit).MakeTradeRoute then n = n + 1 end end
		local hash = GameInfo.Units["UNIT_TRADER"].Hash
		for _, city in player:GetCities():Members() do
			if city:GetBuildQueue():GetCurrentProductionTypeHash() == hash then n = n + 1 end
		end
		-- Traders on the road are units as well, so do not count their routes twice.
		return math.max(n, trade:GetNumOutgoingRoutes()) < trade:GetOutgoingRouteCapacity()
	end) or false
end

-- To a foreign city at peace with us for the gold, else between our own. Every try takes the next best.
function PlanTrade(unit, try)
	local list = {}
	for _, p in ipairs(PlayerManager.GetAlive()) do
		local id = p:GetID()
		if id == Me() or not AtWarWith(id) and not (m_target and m_targetOwner == id) then
			for _, city in p:GetCities():Members() do
				local x, y = city:GetX(), city:GetY()
				local params = { [UnitOperationTypes.PARAM_X0] = x, [UnitOperationTypes.PARAM_Y0] = y,
					[UnitOperationTypes.PARAM_X1] = unit:GetX(), [UnitOperationTypes.PARAM_Y1] = unit:GetY() }
				if CanOrder(unit, UnitOperationTypes.MAKE_TRADE_ROUTE, params) then
					list[#list + 1] = { x = x, y = y, params = params, d = Distance(unit, { x = x, y = y }) + (id == Me() and 100 or 0) }
				end
			end
		end
	end
	table.sort(list, function(a, b) return a.d < b.d end)
	local to = list[try + 1]
	return to and { name = "trade", op = UnitOperationTypes.MAKE_TRADE_ROUTE, params = to.params, goal = to.x .. "," .. to.y } or nil
end

-- A second city and one builder before the army grows. Not with a war on, and not next door to the enemy.
function PlanOpening(player, can)
	local target = FindTarget()
	if Turn() >= BUILDER_TURN or CountArmy(player) < OPENING_ARMY or m_assault
		or (target and (target.minor or target.distance <= OPENING_DISTANCE or AtWarWith(target.player))) then return nil end
	local settler, builder, home = GameInfo.Units["UNIT_SETTLER"], GameInfo.Units["UNIT_BUILDER"], HomePlot()
	if can(settler) and WantsSettler(player, OPENING_CITIES) then return settler end
	if m_openers == 0 and can(builder) and WantsBuilder(player) then return builder end
end

function AttackIsOn(player)
	local target = m_assault and FindTarget()
	return target and AtWarWith(target.player) 
		and (player:GetTreasury():GetGoldBalance() >= WAR_GOLD or (Income(player) or 0) > 0) or false
end

-- The civ's own version of a district or building, or the common one.
function Variants(rows, replaces, unique, common, name)
	local list = { rows and rows[name] }
	for row in (replaces or function() return function() end end)() do
		if row[common] == name and rows[row[unique]] then table.insert(list, 1, rows[row[unique]]) end
	end
	return list
end

-- Where to put a district: the best neighbours for its yield, not on what the citizens live on.
function DistrictPlot(city, row)
	return Try("district_plot", function()
		local results = CityManager.GetOperationTargets(city, CityOperationTypes.BUILD, { [CityOperationTypes.PARAM_DISTRICT_TYPE] = row.Hash })
		local best, bestScore
		for _, index in pairs(results and results[CityOperationResults.PLOTS] or {}) do
			local plot = Map.GetPlotByIndex(index)
			local score = 0
			for _, name in ipairs({ "YIELD_SCIENCE", "YIELD_GOLD" }) do
				score = score + 3 * (Try("adjacency", function() return plot:GetAdjacencyYield(Me(), city:GetID(), row.Index, GameInfo.Yields[name].Index) end) or 0)
			end
			score = score - plot:GetYield(GameInfo.Yields["YIELD_FOOD"].Index) - plot:GetYield(GameInfo.Yields["YIELD_PRODUCTION"].Index)
				- (plot:GetResourceType() ~= -1 and 3 or 0) - (plot:GetImprovementType() ~= -1 and 2 or 0)
			if not best or score > bestScore then best, bestScore = plot, score end
		end
		return best
	end)
end

function HasDistrict(city, name)
	for _, row in ipairs(Variants(GameInfo.Districts, GameInfo.DistrictReplaces, "CivUniqueDistrictType", "ReplacesDistrictType", name)) do
		if city:GetDistricts():HasDistrict(row.Index) or city:GetBuildQueue():GetCurrentProductionTypeHash() == row.Hash then return true end
	end
	return false
end

-- Districts and buildings that were pillaged or wrecked by a disaster.
function PlanCityRepair(city, can)
	for row in GameInfo.Districts() do
		if city:GetDistricts():HasDistrict(row.Index) and city:GetDistricts():IsPillaged(row.Index) and can(row) then return row, "district" end
	end
	for row in GameInfo.Buildings() do
		-- Only a wrecked building can be produced again.
		if city:GetBuildings():HasBuilding(row.Index) and can(row) then return row, "building" end
	end
end

-- What the city can start now. The game says yes to a building whose technology is still missing: v33 asked for
-- universities before Education, four times a turn, until the player chose something else (turns 65, 69 and 70).
function CanStart(player, queue, city, row)
	if not row then return false end
	local tech = row.PrereqTech and GameInfo.Technologies[row.PrereqTech]
	if tech and not player:GetTechs():HasTech(tech.Index) then return false end
	local civic = row.PrereqCivic and GameInfo.Civics[row.PrereqCivic]
	if civic and not player:GetCulture():HasCivic(civic.Index) then return false end
	if city and (m_refused[city:GetID() .. ":" .. row.Hash] or 0) > Turn() then return false end
	return queue:CanProduce(row.Hash, false, true)
end

-- Growing: cities, a campus with its library in each, one encampment with barracks for a Great General, then soldiers.
function PlanGrowth(player, queue, city, civil)
	local function can(row) return CanStart(player, queue, city, row) end
	local army, cities, broke = CountArmy(player), CountCities(player), IsBroke(player)
	local function soldier(must)
		if (civil or broke) and not must then return nil end
		local ranged = 0
		for _, unit in player:GetUnits():Members() do if IsArmy(unit) and IsRanged(unit) then ranged = ranged + 1 end end
		return 2 * ranged < army and BestRanged(can) or BestMilitary(can)
	end
	local function building(name)
		for _, row in ipairs(Variants(GameInfo.Buildings, GameInfo.BuildingReplaces, "CivUniqueBuildingType", "ReplacesBuildingType", name)) do
			if can(row) then return row end
		end
	end
	local function district(name)
		if not CityManager.GetOperationTargets or Try("has_district", function() return HasDistrict(city, name) end) ~= false then return nil end
		for _, row in ipairs(Variants(GameInfo.Districts, GameInfo.DistrictReplaces, "CivUniqueDistrictType", "ReplacesDistrictType", name)) do
			local plot = can(row) and DistrictPlot(city, row)
			if plot then return row, "district", plot end
		end
	end
	local best = InDanger(city:GetX(), city:GetY()) and soldier(true)
	if best then return best, "unit" end
	local mend, kind = Try("city_repair", function()
		local row, what = PlanCityRepair(city, can)
		return row and { row, what }
	end), nil
	if mend then return mend[1], mend[2] end
	best = army < GROW_ARMY and soldier()
	if best then return best, "unit" end
	local settler, builder, trader = GameInfo.Units["UNIT_SETTLER"], GameInfo.Units["UNIT_BUILDER"], GameInfo.Units["UNIT_TRADER"]
	if can(settler) and WantsSettler(player) then return settler, "unit" end
	-- Poland v36 lived on 5 gold a turn until turn 75; its first commercial hub was ordered on turn 92, with nothing left.
	local income, hubs = Income(player), 0
	if income and income < INCOME_WANTED and army >= GROW_ARMY and Try("has_library", function() return HasDistrict(city, "DISTRICT_CAMPUS") end) then
		for _, other in player:GetCities():Members() do
			if Try("has_district", function() return HasDistrict(other, "DISTRICT_COMMERCIAL_HUB") end) then hubs = hubs + 1 end
		end
		if hubs < HUBS then
			local row, what, plot = district("DISTRICT_COMMERCIAL_HUB")
			if row then return row, what, plot end
		end
		local market = building("BUILDING_MARKET")
		if market then return market, "building" end
	end
	-- v33 stood at 8 soldiers from turn 59 on, two short of the march, and built barracks and universities.
	local crossbows = GameInfo.Technologies["TECH_MACHINERY"]
	if army < GROW_FORCE and (Turn() >= GROW_ARM or crossbows and player:GetTechs():HasTech(crossbows.Index)) then
		best = soldier()
		if best then return best, "unit" end
	end
	-- A city just founded needs ten turns for a builder: others can do that.
	local small = cities > 1 and Try("population", function() return city:GetPopulation() < 2 end)
	if not small and can(builder) and WantsBuilder(player) then return builder, "unit" end
	best = building("BUILDING_MONUMENT")
	if best then return best, "building" end
	local plot
	if broke then
		if can(trader) and WantsTrader(player) then return trader, "unit" end
		best, kind, plot = district("DISTRICT_COMMERCIAL_HUB")
		if best then return best, kind, plot end
		best = building("BUILDING_MARKET")
		if best then return best, "building" end
	end
	best, kind, plot = district("DISTRICT_CAMPUS")
	if best then return best, kind, plot end
	best = building("BUILDING_LIBRARY")
	if best then return best, "building" end
	if can(trader) and WantsTrader(player) then return trader, "unit" end
	best = not broke and building("BUILDING_UNIVERSITY")
	if best then return best, "building" end
	best = army < GROW_ARMY + cities and soldier()
	if best then return best, "unit" end
	-- One government plaza, with the Warlord's Throne: two governor titles, and the bonus of Oligarchy stays as a card.
	best = building("BUILDING_GOV_CONQUEST")
	if best then return best, "building" end
	local plaza = GameInfo.Districts and GameInfo.Districts["DISTRICT_GOVERNMENT"]
	for _, other in player:GetCities():Members() do
		if plaza and Try("has_district", function() return HasDistrict(other, "DISTRICT_GOVERNMENT") end) ~= false then plaza = nil end
	end
	if plaza and Try("has_campus", function() return HasDistrict(city, "DISTRICT_CAMPUS") end) then
		best, kind, plot = district("DISTRICT_GOVERNMENT")
		if best then return best, kind, plot end
	end
	local camps = 0
	for _, other in player:GetCities():Members() do
		if Try("has_district", function() return HasDistrict(other, "DISTRICT_ENCAMPMENT") end) then camps = camps + 1 end
	end
	if camps < (cities >= 5 and 2 or 1) then
		best, kind, plot = district("DISTRICT_ENCAMPMENT")
		if best then return best, kind, plot end
	end
	for _, name in ipairs({ "BUILDING_BARRACKS", "BUILDING_STABLE", "BUILDING_UNIVERSITY", "BUILDING_MARKET", "BUILDING_GRANARY" }) do
		best = building(name)
		if best then return best, "building" end
	end
	best, kind, plot = district("DISTRICT_COMMERCIAL_HUB")
	if best then return best, kind, plot end
	best = soldier()
	if best then return best, "unit" end
end

function PlanProduction(player, queue, city)
	local function can(row) return CanStart(player, queue, city, row) end
	-- The cities go on growing during the war: soldiers up to what the next city takes, and none that cannot be paid.
	local civil = false
	if city and m_grew and not IsGrowing() then
		local target = FindTarget()
		local outlook = target and CityOutlook(target)
		-- Walls and nothing to break them with: that comes first, or the soldiers there wait for ever.
		local engine = CountRams(player) == 0 and WantsSiege(player, outlook) and BestSiege(can)
		if engine then return engine, "unit" end
		civil = IsBroke(player) or Turn() < m_holdUntil or CountArmy(player) >= math.min(GROW_MAX_ARMY, math.max(MAX_ARMY, (outlook and outlook.needed or 0) + 2 * WAVE_UNITS))
	end
	if city and (IsGrowing() or civil) then
		local plan = Try("plan_growth", function()
			local row, kind, plot = PlanGrowth(player, queue, city, civil)
			return row and { row, kind, plot }
		end)
		if plan then return plan[1], plan[2], plan[3] end
	end

	-- While the attack is on, soldiers only. Greece v24 built monuments, a settler, builders and a ram from turn 43
	-- to 53, and the enemy capital held out with 53 of its 200 health left.
	local war = AttackIsOn(player)
	local settler = GameInfo.Units["UNIT_SETTLER"]
	if not war and WantsSettler(player) and can(settler) then return settler, "unit" end

	local scout = GameInfo.Units["UNIT_SCOUT"]
	if not FindGoal() and not m_scouted and Turn() >= SCOUT_TURN and Turn() < SCOUT_UNTIL and can(scout) then
		return scout, "unit"
	end

	local ram = GameInfo.Units["UNIT_BATTERING_RAM"]
	if WantsRam(player) then
		if can(ram) then return ram, "unit" end
		if m_still.noRam ~= Turn() then     -- why was there never a second one in v28?
			m_still.noRam = Turn()
			Log("no_ram", { gold = player:GetTreasury():GetGoldBalance() })
		end
	end

	-- A ram is quicker and cheaper; engines only where none is to be had.
	local engine = CountRams(player) == 0 and not can(ram)
		and CountArmy(player) >= RAM_PARTY and WantsSiege(player, FindTarget() and CityOutlook(FindTarget())) and BestSiege(can)
	if engine then return engine, "unit" end

	local opening = Try("opening", function() return PlanOpening(player, can) end)
	if opening then return opening, "unit" end

	local best = BestMilitary(can)
	local monument = GameInfo.Buildings["BUILDING_MONUMENT"]
	local target = FindTarget()
	local outlook = target and CityOutlook(target)
	-- Only so many fit around a city; more would block the way for the wounded.
	local idle = CountArmy(player) >= (target and math.max(MAX_ARMY, (outlook and outlook.needed or 0) + (war and WAR_RESERVE or 2 * WAVE_UNITS)) or EXPLORERS)
	if best and (idle or not war and Turn() >= RUSH_UNTIL_TURN) and can(monument) then return monument, "building" end
	local builder = GameInfo.Units["UNIT_BUILDER"]
	if (idle or not war and Turn() >= BUILDER_TURN) and not m_clearing and WantsBuilder(player) and can(builder) then return builder, "unit" end
	if idle and target and WantsSettler(player, MAX_CITIES) and can(settler) then return settler, "unit" end
	local trader = GameInfo.Units["UNIT_TRADER"]
	if not m_clearing and CountArmy(player) >= OPENING_ARMY and can(trader) and WantsTrader(player) then return trader, "unit" end
	local archer = WantsRanged(player) and BestRanged(can)
	if archer then return archer, "unit" end
	if best then return best, "unit" end
	if can(monument) then return monument, "building" end
end

function DoProduction(player)
	for _, city in player:GetCities():Members() do
		local key = "city" .. city:GetID()
		local queue = city:GetBuildQueue()
		local current = queue:GetCurrentProductionTypeHash()
		if current ~= 0 then
			Landed(key, current, "production")
		else
			local before = m_asked[key]
			if before and before.what and before.n >= REFUSED_TRIES and m_clock - before.at >= RETRY_SECONDS
				and (before.refused or 0) < REFUSED_ITEMS then
				m_refused[city:GetID() .. ":" .. before.what] = Turn() + REFUSED_TURNS
				Log("refused", { city = city:GetID(), item = before.item })
				before.n, before.what, before.refused = 0, nil, (before.refused or 0) + 1
			end
			local row, kind, plot = PlanProduction(player, queue, city)
			local may, ask = MayAsk(key)
			if may and not row then
				m_problem = "생산: 가능한 항목을 찾지 못함"
				if ask.refused then      -- everything was refused: it is not the items, so ask for them again next turn
					m_problem = "생산 명령이 적용되지 않음: " .. ask.item
					m_refused, ask.n = {}, MAX_ATTEMPTS
				end
				Log("production_none", { city = city:GetID() })
			elseif may then
				ask.what = row.Hash
				if row.UnitType == "UNIT_SCOUT" then m_scouted = true end
				if row.UnitType == "UNIT_BUILDER" then m_openers = m_openers + 1 end
				local p = {}
				if kind == "unit" then p[CityOperationTypes.PARAM_UNIT_TYPE] = row.Hash
				elseif kind == "district" then
					p[CityOperationTypes.PARAM_DISTRICT_TYPE] = row.Hash
					if plot then p[CityOperationTypes.PARAM_X], p[CityOperationTypes.PARAM_Y] = plot:GetX(), plot:GetY() end
				else p[CityOperationTypes.PARAM_BUILDING_TYPE] = row.Hash end
				-- Alternate between the two request forms until one is accepted.
				if ask.n % 2 == 1 then
					p[CityOperationTypes.PARAM_INSERT_MODE] = CityOperationTypes.VALUE_EXCLUSIVE
				end
				local item = row.UnitType or row.BuildingType or row.DistrictType
				ask.item = item
				if ask.n == MAX_ATTEMPTS then m_problem = "생산 명령이 적용되지 않음: " .. item end
				CityManager.RequestOperation(city, CityOperationTypes.BUILD, p)
				Log("production", { city = city:GetID(), item = item, try = ask.n, at = plot and plot:GetX() .. "," .. plot:GetY() })
				return true
			end
		end
	end
	return false
end

------------------------------------------------------------------ units
function KnownCityPlots()
	local vis = PlayersVisibility[Me()]
	local out = {}
	for _, p in ipairs(PlayerManager.GetAlive()) do
		for _, city in p:GetCities():Members() do
			if p:GetID() == Me() or vis:IsRevealed(city:GetX(), city:GetY()) then
				out[#out + 1] = { city:GetX(), city:GetY() }
			end
		end
	end
	return out
end

-- A city closer to a foreign one than to ours breaks away within 25 turns.
-- Leaves out a city of ours at x, y itself: it is the one in question.
function StaysLoyal(x, y)
	local own, foreign = nil, 1e9
	for _, city in Players[Me()]:GetCities():Members() do
		local itself = city:GetX() == x and city:GetY() == y
		own = itself and own or math.min(own or 1e9, Map.GetPlotDistance(city:GetX(), city:GetY(), x, y))
	end
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and p:IsMajor() then
			for _, city in p:GetCities():Members() do
				if PlayersVisibility[Me()]:IsRevealed(city:GetX(), city:GetY()) then
					foreign = math.min(foreign, Map.GetPlotDistance(city:GetX(), city:GetY(), x, y))
				end
			end
		end
	end
	return own == nil or foreign > LOYALTY_RANGE or own < foreign
end

-- What a city there could live on: the best few plots within two steps, water, and the ground it stands on. The old rule
-- knew only distance and fresh water, and put cities into the tundra at the edge of the map (Poland v32: rows 0 and 4).
function SiteWorth(plot)
	local index = plot:GetIndex()
	local known = m_sites.value[index]
	if known then return known end
	if not plot.GetYield then return 100 end
	local vis, list = PlayersVisibility[Me()], {}
	local x, y = plot:GetX(), plot:GetY()
	local function yield(p, name) local row = GameInfo.Yields[name]; return row and p:GetYield(row.Index) or 0 end
	for dx = -2, 2 do
		for dy = -2, 2 do
			local near = Map.GetPlot(x + dx, y + dy)
			local d = near and Map.GetPlotDistance(x, y, near:GetX(), near:GetY())
			if d and d > 0 and d <= 2 then
				local v = 1.5                     -- not seen yet
				if vis:IsRevealed(near:GetX(), near:GetY()) then
					v = near:IsImpassable() and 0.5 or yield(near, "YIELD_FOOD") + yield(near, "YIELD_PRODUCTION") + 0.4 * yield(near, "YIELD_GOLD")
						+ 0.5 * (yield(near, "YIELD_SCIENCE") + yield(near, "YIELD_CULTURE") + yield(near, "YIELD_FAITH"))
					local r = near:GetResourceType() ~= -1 and GameInfo.Resources[near:GetResourceType()]
					if r and Try("resource_visible", function() return Players[Me()]:GetResources():IsResourceVisible(r.Hash) end) then
						v = v + (r.ResourceClassType == "RESOURCECLASS_LUXURY" and 3 or r.ResourceClassType == "RESOURCECLASS_STRATEGIC" and 2 or 1)
					end
				end
				list[#list + 1] = d == 1 and v or 0.7 * v
			end
		end
	end
	table.sort(list, function(a, b) return a > b end)
	local worth = 0
	for i, v in ipairs(list) do worth = worth + (i <= SITE_PLOTS and v or 0.2 * v) end
	worth = worth + (plot:IsFreshWater() and 6 or Try("coastal", function() return plot:IsCoastalLand() end) and 2 or 0)
	if yield(plot, "YIELD_FOOD") + yield(plot, "YIELD_PRODUCTION") < 2 then worth = worth - 4 end   -- tundra, snow, desert
	m_sites.value[index] = worth
	return worth
end

-- The best place for a city (its own plot counts too) and what it is worth.
function FindCitySite(unit)
	local ux, uy = unit:GetX(), unit:GetY()
	local vis, cities = PlayersVisibility[Me()], KnownCityPlots()
	local id = unit.GetUnitType and unit:GetID()
	for _, other in Players[Me()]:GetUnits():Members() do      -- where another settler is going
		local spot = other:GetID() ~= id and UnitInfo(other).FoundCity and m_sites.claim[other:GetID()]
		if spot then cities[#cities + 1] = spot end
	end
	local field = Field(ux, uy)
	local best, bestScore, bestWorth
	for i = 0, Map.GetPlotCount() - 1 do
		local plot = Map.GetPlotByIndex(i)
		local x, y = plot:GetX(), plot:GetY()
		local d = Map.GetPlotDistance(ux, uy, x, y)
		if d <= SETTLE_SEARCH_RADIUS and (d > 0 or id) and not m_badPlots[x .. "," .. y] and vis:IsRevealed(x, y)
			and not plot:IsWater() and not plot:IsImpassable() and (d == 0 or field[i])
			and (plot:GetOwner() == -1 or plot:GetOwner() == Me()) then
			local free = true
			for _, c in ipairs(cities) do
				if Map.GetPlotDistance(c[1], c[2], x, y) < MIN_CITY_DISTANCE then free = false; break end
			end
			if free and StaysLoyal(x, y) and not InDanger(x, y) then
				local worth = SiteWorth(plot)
				local score = worth - math.max(d, math.min(field[i] or d, 3 * d) / 2)
				if not best or score > bestScore then best, bestScore, bestWorth = plot, score, worth end
			end
		end
	end
	if id and best then
		local was = m_sites.claim[id]
		if not was or was[1] ~= best:GetX() or was[2] ~= best:GetY() then
			Log("site", { id = id, at = best:GetX() .. "," .. best:GetY(), worth = bestWorth, distance = Map.GetPlotDistance(ux, uy, best:GetX(), best:GetY()) })
		end
		m_sites.claim[id] = { best:GetX(), best:GetY() }
	end
	return best, bestWorth
end

function CanOrder(unit, op, params)
	if params then return UnitManager.CanStartOperation(unit, op, nil, params) end
	return UnitManager.CanStartOperation(unit, op, nil)
end

local m_pendingMove = nil
local BLOCK_TEXT = {
	ENDTURN_BLOCKING_GIVE_INFLUENCE_TOKEN = "사절을 보내주세요",
	ENDTURN_BLOCKING_UNITS = "유닛에 명령을 내려주세요 (스페이스바: 턴 넘기기)",
	ENDTURN_BLOCKING_COMMEMORATION_AVAILABLE = "집중 전략을 골라주세요",
	ENDTURN_BLOCKING_CONSIDER_RAZE_CITY = "점령한 도시를 유지할지 골라주세요",
}

function PlanMove(unit, name, x, y)
	if not x then return nil end
	local p = {}
	p[UnitOperationTypes.PARAM_X] = x
	p[UnitOperationTypes.PARAM_Y] = y
	if CanOrder(unit, UnitOperationTypes.MOVE_TO, p) then
		return { name = name, op = UnitOperationTypes.MOVE_TO, params = p, x = x, y = y }
	end
	m_badPlots[x .. "," .. y] = true
end

------------------------------------------------------------------ war
function IsForeign(plot)
	local owner = plot:GetOwner()
	return owner ~= -1 and owner ~= Me()
end

function FeatureName(plot)
	local index = plot and plot:GetFeatureType() or -1
	local row = index ~= -1 and GameInfo.Features[index]
	return row and row.FeatureType or ""
end

-- Rivers flood their flood plains, fires spread through woods, volcanoes erupt over their neighbours.
function Hazard(plot)
	local name = FeatureName(plot)
	if name:find("BURNING") then return BURNING end
	local worst = name:find("FLOODPLAINS") and FLOODING or 0
	local woods = name:find("FOREST") or name:find("JUNGLE")
	for dir = 0, 5 do
		local near = FeatureName(Map.GetAdjacentPlot(plot:GetX(), plot:GetY(), dir))
		if woods and near:find("BURNING") then worst = math.max(worst, NEAR_FIRE) end
		if near:find("VOLCANO") then worst = math.max(worst, FLOODING) end
	end
	return worst
end

------------------------------------------------------------------ survival
-- Everything visible that can strike us on the enemy's next turn.
function Enemies()
	if m_enemiesAt == m_clock then return m_enemies end
	m_enemies, m_enemiesAt = {}, m_clock
	local vis = PlayersVisibility[Me()]
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and AtWarWith(p:GetID()) then
			for _, u in p:GetUnits():Members() do
				local info, x, y = UnitInfo(u), u:GetX(), u:GetY()
				local ranged = Shot(info) > 0
				local strength = ranged and Shot(info) or info.Combat or 0
				if strength > 0 and vis:IsVisible(x, y) then
					m_enemies[#m_enemies + 1] = { x = x, y = y, strength = strength - u:GetDamage() / 10,
						reach = ranged and (info.Range or 1) or 1, moves = ranged and 1 or math.max(1, (info.BaseMoves or 2) - 1) }
				end
			end
		end
	end
	return m_enemies
end

-- Damage to expect on the enemy's turn when standing at (x, y). `gone` is an enemy we are about to kill.
function Danger(unit, x, y, gone)
	local info = UnitInfo(unit)
	local own = (info.Combat or 0) - unit:GetDamage() / 10
	local blows = {}
	for _, e in ipairs(Enemies()) do
		if not (gone and gone.x == e.x and gone.y == e.y) then
			local d = Map.GetPlotDistance(x, y, e.x, e.y)
			if d <= e.reach + e.moves then
				blows[#blows + 1] = 30 * math.exp((e.strength - own) / 25) * (d <= e.reach and 1 or MAY_COME)
			end
		end
	end
	table.sort(blows, function(a, b) return a > b end)
	local total, friends = 0, 0
	for i = 1, math.min(HITS, #blows) do total = total + blows[i] end
	for _, u in Players[Me()]:GetUnits():Members() do
		if u:GetID() ~= unit:GetID() and IsArmy(u) and not m_healing[u:GetID()]
			and Map.GetPlotDistance(x, y, u:GetX(), u:GetY()) <= 1 then friends = friends + 1 end
	end
	return total / (1 + COVER * friends)
end

-- Health a unit wants to have left: the more promotions, the more there is to lose.
function Reserve(unit)
	local level = Try("level", function() return unit:GetExperience():GetLevel() end) or 1
	return VETERAN * math.min(4, math.max(0, level - 1))
end

function Survives(unit, x, y, health, gone)
	return health - Danger(unit, x, y, gone) > Reserve(unit) or #Enemies() == 0
end

-- Would it be dead by the next turn if it stayed?
function Endangered(unit)
	return not Survives(unit, unit:GetX(), unit:GetY(), 100 - unit:GetDamage())
end

-- Away from the enemy, homewards where there is a choice.
function PlanFlee(unit)
	local home = NearestOwnCity(unit)
	local here = Danger(unit, unit:GetX(), unit:GetY())
	local best, bestScore
	for _, plot in ipairs(ReachablePlots(unit)) do
		local x, y = plot:GetX(), plot:GetY()
		local danger = Danger(unit, x, y)
		if danger < here - 5 then
			local score = danger + 4 * (home and Map.GetPlotDistance(x, y, home.x, home.y) or 0) + 5 * Hazard(plot)
			if not best or score < bestScore then best, bestScore = plot, score end
		end
	end
	return best and PlanMove(unit, "flee", best:GetX(), best:GetY())
end

-- Off a plot that burns; off a flood plain too for those who only wait.
function PlanEvade(unit)
	local here = Hazard(Map.GetPlot(unit:GetX(), unit:GetY()))
	if here == 0 or (here < NEAR_FIRE and (m_assault and m_committed[unit:GetID()] or m_healing[unit:GetID()] or Explores(unit))) then return nil end   -- on the move: stepping aside costs the turn
	local best, bestScore
	for _, plot in ipairs(ReachablePlots(unit)) do
		local danger = Hazard(plot)
		local score = danger + Distance(unit, { x = plot:GetX(), y = plot:GetY() })
		if danger < here and danger < NEAR_FIRE and Survives(unit, plot:GetX(), plot:GetY(), 100 - unit:GetDamage()) and (not best or score < bestScore) then best, bestScore = plot, score end
	end
	return best and PlanMove(unit, "evade", best:GetX(), best:GetY())
end

-- One fixed meeting place outside their borders, on our side of the enemy capital.
-- Can at least half of the army still walk to the rally point?
function CanGather(player, rally)
	local field, can, n = Field(rally.x, rally.y), 0, 0
	for _, unit in player:GetUnits():Members() do
		if IsArmy(unit) then
			n = n + 1
			if field[Map.GetPlot(unit:GetX(), unit:GetY()):GetIndex()] then can = can + 1 end
		end
	end
	return 2 * can >= n
end

-- For how many turns has the army, all but a fifth of it, stood where it stands?
function StoodStill(units)
	if m_still.turn ~= Turn() then
		local at, moved = {}, 0
		for _, unit in ipairs(units) do
			local id = unit:GetID()
			at[id] = unit:GetX() .. "," .. unit:GetY()
			if at[id] ~= m_still.at[id] then moved = moved + 1 end
		end
		m_still = { turn = Turn(), since = m_still.since, noRam = m_still.noRam, at = at, n = #units > 0 and 5 * moved <= #units and m_still.n + 1 or 0 }
	end
	return m_still.n
end

function FindRally(player, target)
	local r = m_rally
	if r and r.tx == target.x and r.ty == target.y and not IsForeign(Map.GetPlot(r.x, r.y))
		and (r.checked == Turn() and r.closed == m_closings or CanGather(player, r)) then
		r.checked, r.closed = Turn(), m_closings
		return r
	end
	local home
	for _, city in player:GetCities():Members() do home = home or city end
	for _, unit in player:GetUnits():Members() do home = home or unit end
	if not home then return nil end
	-- By the way there, not as the crow flies: Poland v26 was sent around all of America to the far side of the city, and
	-- 20 units stood still from turn 67 on, when a city-state's border closed the last gap. War opens the target's own
	-- land, so gather in front of that border.
	local walk, march = Field(home:GetX(), home:GetY()), Field(target.x, target.y, false, true)
	local vis, best, bestScore, usual, usualScore = PlayersVisibility[Me()], nil, nil, nil, nil
	for i = 0, Map.GetPlotCount() - 1 do
		local plot = Map.GetPlotByIndex(i)
		local x, y = plot:GetX(), plot:GetY()
		local d = Map.GetPlotDistance(target.x, target.y, x, y)
		if d >= RALLY_DISTANCE and d <= RALLY_LIMIT and vis:IsRevealed(x, y) and walk[i] and march[i]
			and not plot:IsWater() and not plot:IsImpassable() and not IsForeign(plot) then
			local score = walk[i] + 2 * march[i] + 2 * Hazard(plot)
			if not best or score < bestScore then best, bestScore = i, score end
			score = Map.GetPlotDistance(home:GetX(), home:GetY(), x, y) + 2 * d + 2 * Hazard(plot)
			if d <= RALLY_DISTANCE + 2 and (not usual or score < usualScore) then usual, usualScore = i, score end
		end
	end
	if usual and walk[usual] <= walk[best] + RALLY_DETOUR then best = usual end
	best = best and Map.GetPlotByIndex(best)
	if not best then return nil end
	local same = r and r.x == best:GetX() and r.y == best:GetY() and r.tx == target.x and r.ty == target.y
	m_rally = { x = best:GetX(), y = best:GetY(), tx = target.x, ty = target.y }
	if not same then Log("rally", m_rally) end
	m_rally.checked, m_rally.closed = Turn(), m_closings
	return m_rally
end

function Distance(unit, spot)
	return Map.GetPlotDistance(unit:GetX(), unit:GetY(), spot.x, spot.y)
end

-- Decide for the whole army whether it gathers or attacks, and who goes to the front.
function LogSeen()
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() then
			for _, city in p:GetCities():Members() do
				local x, y = city:GetX(), city:GetY()
				local key = p:GetID() .. ":" .. x .. "," .. y
				if not m_seen[key] and PlayersVisibility[Me()]:IsRevealed(x, y) then
					m_seen[key] = true
					local t = AsTarget(p, x, y, city)
					Log("seen", { player = p:GetID(), at = x .. "," .. y, major = p:IsMajor(),
						capital = p:IsMajor() and city:IsOriginalCapital(), distance = t and t.distance,
						route = t and (t.sure and "known" or "maybe") or "none" })
				end
			end
		end
	end
end

-- Where to wait for the others: next to the ring around the city, but out of reach of its walls' shots.
function StageDistance(outlook) return outlook and outlook.walls > 0 and 3 or 2 end

-- Enemy soldiers in the open near the city or near our attackers (scouts do not count).
function FieldEnemies(target, front)
	local out = {}
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and AtWarWith(p:GetID()) then
			local inside = {}
			for _, city in p:GetCities():Members() do inside[city:GetX() .. "," .. city:GetY()] = true end
			for _, u in p:GetUnits():Members() do
				local x, y, info = u:GetX(), u:GetY(), UnitInfo(u)
				if ((info.Combat or 0) >= MIN_FIGHTER or Shot(info) > 0) and not inside[x .. "," .. y]
					and PlayersVisibility[Me()]:IsVisible(x, y) then
					local near = p:GetID() == target.player and Map.GetPlotDistance(x, y, target.x, target.y) <= FIELD_RADIUS
					local away = 0
					for _, unit in ipairs(front) do
						local d = Distance(unit, { x = x, y = y })
						away = away + d
						if d <= THREAT_DISTANCE then near = true end
					end
					if near then
						local health = 100 - u:GetDamage()
						out[#out + 1] = { x = x, y = y, health = health, id = u:GetID(),
							strength = math.max(info.Combat or 0, Shot(info)) * health / 100,
							cost = away / math.max(#front, 1) + health / 25 }
					end
				end
			end
		end
	end
	return out
end

-- Would those already at the city bring it down in a turn or two? Counts the plots they can strike from.
function FallsFast(target, outlook, front)
	if not outlook or outlook.walls > 0 then return false end
	local near, shots, spots, strength = 0, 0, 0, 0
	for _, unit in ipairs(front) do
		local info, d = UnitInfo(unit), Distance(unit, target)
		if IsRanged(unit) then
			if d <= info.Range + 1 then shots = shots + 1 end
		elseif d <= THREAT_DISTANCE then
			near, strength = near + 1, strength + info.Combat * (1 - unit:GetDamage() / 1000)   -- the wounded fight up to 10% worse
		end
	end
	if near == 0 then return false end
	local _, foreign = OccupiedPlots()
	for dir = 0, 5 do
		local plot = Map.GetAdjacentPlot(target.x, target.y, dir)
		if plot and not plot:IsWater() and not plot:IsImpassable() and not foreign[plot:GetX() .. "," .. plot:GetY()] then spots = spots + 1 end
	end
	strength = strength / near
	if strength < outlook.defence then return false end    -- a losing trade: their army first
	local hit = 30 * math.exp((strength - outlook.defence) / 25)
	local health = outlook.district:GetMaxDamage(DefenseTypes.DISTRICT_GARRISON) - outlook.district:GetDamage(DefenseTypes.DISTRICT_GARRISON)
	local perTurn = hit * (math.min(near, spots) + shots / 2) - 20   -- the city repairs 20 a turn
	return perTurn > 0 and health / perTurn <= QUICK_TURNS
end

-- Fight their army first? Sets m_clearing and m_focus; true if we had better fall back.
function UpdateField(target, outlook, front)
	local was, quick = m_clearing, m_quick
	local fresh = m_decided ~= Turn()
	m_clearing, m_focus, m_quick = false, nil, false
	if not m_assault or #front == 0 or not AtWarWith(target.player) then return false end
	local enemies = FieldEnemies(target, front)
	local ours, theirs = 0, 0
	for _, unit in ipairs(front) do
		local info = UnitInfo(unit)
		ours = ours + math.max(info.Combat or 0, Shot(info)) * (100 - unit:GetDamage()) / 100
	end
	for _, e in ipairs(enemies) do
		theirs = theirs + e.strength
		if not m_focus or e.cost < m_focus.cost or (e.cost == m_focus.cost and e.id < m_focus.id) then m_focus = e end
	end
	local falling = FallsFast(target, outlook, front)
	-- Settled once a turn: units that change their mind halfway walk to and fro and never strike.
	m_quick = falling or m_finish or (quick and not fresh)
	falling = m_quick
	if outlook then
		local health = outlook.district:GetMaxDamage(DefenseTypes.DISTRICT_GARRISON)
		falling = falling or outlook.walls <= 0 and outlook.district:GetDamage(DefenseTypes.DISTRICT_GARRISON) >= FINISH * health
	end
	if Turn() - m_lastFight >= STALEMATE_TURNS then m_lastFight, m_stalemate = Turn(), Turn() + STALEMATE_TURNS end
	m_clearing = #enemies > 0 and #front < FIELD_ODDS * #enemies and not falling and Turn() >= m_stalemate and (fresh or was)
	m_decided = Turn()
	if m_clearing ~= was then
		Log("field", { clearing = m_clearing, enemies = #enemies, front = #front, quick = m_quick, ours = ours, theirs = theirs })
	end
	return m_clearing and theirs > OUTNUMBERED * ours
end

-- Their unit to go for: together, and not beyond it.
-- Can those around the city, wounded or not, take it within FINISH_TURNS?
function Finishing(target, outlook)
	if not outlook or outlook.walls > 0 or not AtWarWith(target.player) then return false end
	local health = outlook.district:GetMaxDamage(DefenseTypes.DISTRICT_GARRISON)
	local damage = outlook.district:GetDamage(DefenseTypes.DISTRICT_GARRISON)
	if damage < health / 2 then return false end
	local foot, shots = 0, 0
	for _, unit in Players[Me()]:GetUnits():Members() do
		if IsArmy(unit) then
			local info, d = UnitInfo(unit), Distance(unit, target)
			local function hit(strength) return 30 * math.exp((strength - unit:GetDamage() / 10 - outlook.defence) / 25) end
			if IsRanged(unit) then
				if d <= info.Range + 1 then shots = shots + hit(Shot(info)) / 2 end
			-- One more blow would be its last: it can hold its place, not strike.
			elseif d <= 2 and unit:GetDamage() < 100 - KEEP_HP then foot = foot + hit(info.Combat) end
		end
	end
	return foot > 0 and FINISH_TURNS * (foot + shots) - 20 * (FINISH_TURNS - 1) >= health - damage
end

function PlanHunt(unit)
	local party = 0
	for _, u in Players[Me()]:GetUnits():Members() do
		if m_committed[u:GetID()] and Distance(u, m_focus) <= THREAT_DISTANCE then party = party + 1 end
	end
	local keep = IsRanged(unit) and UnitInfo(unit).Range or party >= HUNT_PARTY and 1 or 2
	if Distance(unit, m_focus) <= keep then return nil end
	return PlanStep(unit, "hunt", m_focus.x, m_focus.y, m_focus, keep)
end

-- Poland v30: from turn 70 to 83 the archers stood three plots from the walls and shot at whoever came out; the city
-- was not hit once. Sending them up to the walls looks obvious but loses battles (simulator, 240 each: 38 to 28 percent).
function Stalled() return m_assault and m_stall.since ~= nil and Turn() - m_stall.since >= STALLED_TURNS end
function WatchStall(target, outlook)
	if not m_assault or not outlook or outlook.walls <= 0 then m_stall = {} return end
	local key = target.x .. "," .. target.y
	if m_stall.key ~= key or outlook.walls < m_stall.walls then
		m_stall = { key = key, walls = outlook.walls, since = Turn() }
	elseif Stalled() and not m_stall.told then
		m_stall.told = true
		Log("stalled", { walls = outlook.walls, archers = Firepower(Players[Me()]) })
	end
	m_stall.walls = outlook.walls
end

function CarryOn(player, target)
	local outlook, near = CityOutlook(target), 0
	if not outlook or not AtWarWith(target.player) then return false end
	for _, unit in player:GetUnits():Members() do
		if m_committed[unit:GetID()] and not m_healing[unit:GetID()] and Distance(unit, target) <= CARRY_ON then near = near + 1 end
	end
	return near >= outlook.needed
end

-- Held up behind the others on the way to the rally point: a neck of land has no room for eighteen.
function Queued(unit, rally)
	local id, at = unit:GetID(), unit:GetX() .. "," .. unit:GetY()
	local s = m_standing[id]
	if not s or s.at ~= at then
		s = { at = at, since = Turn() }
		m_standing[id] = s
	end
	return Turn() - s.since >= QUEUE_TURNS and Distance(unit, rally) <= QUEUE_RADIUS
end

-- An attack that neither hurts the city nor has the soldiers for it. v42 went on with one from turn 94 to 125: the city
-- was never touched, a dozen units died a few at a time, and science stood still.
function Hopeless(key, outlook, needed, ours)
	if not m_grew or not outlook.district then return false end
	local left = outlook.walls - outlook.district:GetDamage(DefenseTypes.DISTRICT_GARRISON)
	if not m_grind or m_grind.key ~= key or outlook.walls > m_grind.walls or left < m_grind.low then
		m_grind = { key = key, low = left - 5, walls = outlook.walls, since = Turn() }
	end
	return Turn() - m_grind.since >= GIVE_UP and needed >= GIVE_UP_ODDS * ours
end

function UpdatePhase(player)
	Try("seen", LogSeen)
	local target = FindTarget()
	local rally = target and FindRally(player, target)
	m_outlook = nil
	local key = target and target.x .. "," .. target.y
	if key ~= m_target then            -- the city was taken, or a better one turned up: gather anew
		local was = m_step
		-- Poland v30 declared war on turn 62, saw the capital a moment later and changed to it: the ten who were there
		-- with a ram were called off, and by turn 70 its strength had gone from 28 to 43.
		local on = m_assault and target and target.player == m_targetOwner and Try("carry_on", function() return CarryOn(player, target) end)
		m_target = key
		if not on then m_assault, m_committed = false, {} end
		m_targetOwner = target and target.player
		Log("target", { at = key or "", carry_on = on or nil, minor = target and target.minor, distance = target and target.distance,
			was_needed = was and was.needed, was_defenders = was and was.defenders, was_walls = was and was.walls })
	end
	if not rally then m_assault, m_clearing = false, false return end
	local outlook = CityOutlook(target)
	m_step = outlook and { needed = outlook.needed, defenders = outlook.defenders, walls = outlook.walls }
	local needed = outlook and outlook.needed or (target.city and ASSAULT_UNITS or LONG_SIEGE)
	local rams = 0
	for _, unit in player:GetUnits():Members() do
		if IsRam(unit) and (Distance(unit, target) <= RAM_NEAR or Distance(unit, rally) <= RALLY_RADIUS + 2) then rams = rams + 1 end
	end
	-- Walls shrug off melee units unless a ram is there.
	-- Those further back in the queue count as well, as they do for the number gathered: Poland v36 stood in front of
	-- walls with nine from turn 88 to 95, one crossbow short because it was two plots behind.
	local shooters = Firepower(player, function(unit)
		return Distance(unit, target) <= RAM_NEAR or Distance(unit, rally) <= RALLY_RADIUS + 2 or m_grew and Queued(unit, rally)
	end)
	local open = not outlook or outlook.walls <= 0 or rams > 0
	local possible = open or shooters >= WALL_BREAKERS
	local waiting, front, committed, soldiers, archers = {}, 0, {}, {}, 0
	local far, gathering = {}, {}
	local finish = Try("finishing", function() return Finishing(target, outlook) end) or false
	if finish ~= m_finish then Log("finish", { on = finish }) end
	m_finish = finish
	local stage, staged = StageDistance(outlook), 0
	for _, unit in player:GetUnits():Members() do
		local id = unit:GetID()
		if unit:GetDamage() >= HURT then m_healing[id] = true elseif unit:GetDamage() <= HEALED then m_healing[id] = nil end
		if IsArmy(unit) and IsRanged(unit) and not m_healing[id] and Distance(unit, rally) <= RALLY_RADIUS + 2 then archers = archers + 1 end
		if finish and IsArmy(unit) and Distance(unit, target) <= THREAT_DISTANCE and unit:GetDamage() < 100 - KEEP_HP then m_healing[id], m_committed[id] = nil, true end
		if IsArmy(unit) and not m_healing[id] and not Explores(unit) then
			if m_committed[id] then
				front, committed[id] = front + 1, true
				soldiers[#soldiers + 1] = unit
				-- One step further back counts too: the plots in front may all be taken.
				if Distance(unit, target) <= stage + 1 then staged = staged + 1 end
			elseif unit:GetDamage() < REFIT and (Distance(unit, rally) <= RALLY_RADIUS + 2 or m_grew and Queued(unit, rally)) then
				waiting[#waiting + 1] = id
				gathering[#gathering + 1] = unit
			elseif unit:GetDamage() < REFIT then
				far[#far + 1] = id
				gathering[#gathering + 1] = unit
			end
		end
	end
	m_committed = committed            -- drops the dead and the wounded
	-- A strong city asks for up to MAX_NEEDED, and Poland v28 waited 16 turns for the last of 18 while the enemy grew.
	if m_assault or #waiting < ASSAULT_UNITS then
		m_still.since = nil
	else
		m_still.since = m_still.since or Turn()
		needed = math.max(ASSAULT_UNITS, needed - (m_grew and 2 or 1) * math.max(0, Turn() - m_still.since - (m_grew and GROW_PATIENCE or PATIENCE)))
	end
	-- Safety net: whatever blocks the way, a whole army must not stand around until the end of the game.
	local stuck = not m_assault and #far > 0 and #gathering >= needed and StoodStill(gathering) >= STUCK_TURNS
	if stuck then
		Log("stuck", { waiting = #waiting, far = #far, needed = needed })
		for _, id in ipairs(far) do waiting[#waiting + 1] = id end
	end
	if not possible and m_grew and shooters >= MIN_BREAKERS and m_still.since and Turn() - m_still.since >= WAIT_FOR_ENGINES then possible = true end
	if m_grew and not m_assault and m_waitLogged ~= Turn() then
		m_waitLogged = Turn()
		Log("waiting", { gathered = #waiting, far = #far, needed = needed, shooters = shooters, possible = possible, still = m_still.n,
			since = m_still.since, walls = outlook and outlook.walls, defence = outlook and outlook.defence, defenders = outlook and outlook.defenders })
	end
	local assault = m_assault
	local outnumbered = Try("field", function() return UpdateField(target, outlook, soldiers) end)
	if assault then
		assault = possible and (finish or front >= REGROUP_BELOW and not outnumbered or #waiting >= needed)
		if assault and not finish and outlook and Hopeless(key, outlook, needed, front + #waiting) then
			assault, m_holdUntil = false, Turn() + HOLD
			Log("give_up", { at = key, needed = needed, front = front, waiting = #waiting, defence = outlook.defence, walls = outlook.walls })
		end
	else
		-- Archers do as much damage as warriors and take none back: against a real army wait for them,
		-- but not until the walls are up.
		local lack = outlook and outlook.defenders >= ARCHERS_FIRST and archers < ARCHERS_FIRST and Turn() < WALLS_BY_TURN and not stuck
			and not target.minor
		-- Poland v39 went with two crossbows near and three on the road. Warriors and chariots did 15 to 20 to the city and
		-- died; a crossbow does as much for nothing. The walls went up ten turns later.
		if m_grew and open and #waiting >= needed and archers < GROW_ARCHERS and not stuck and not target.minor
			and Turn() - (m_still.since or Turn()) < GROW_ARCHERS_WAIT then lack = true end
		assault = possible and (finish or #waiting >= needed and not lack and Turn() >= m_holdUntil)
	end
	if outlook then
		m_outlook = (target.minor and "도시국가" or target.capital and "수도" or "상대 도시") .. " 방어력 " .. math.floor(outlook.defence + 0.5) .. (outlook.walls > 0 and " + 성벽" or "")
			.. " · 집결 " .. (#waiting + front) .. "/" .. needed .. (possible and "" or " · 공성 무기 필요") .. (m_clearing and " · 적 유닛부터 정리" or "")
	end
	if assault and #waiting >= (m_assault and WAVE_UNITS or needed) and front < needed + WAVE_UNITS then
		for _, id in ipairs(waiting) do m_committed[id] = true end
		Log("wave", { units = #waiting, front = front })
	end
	if not assault then m_committed, m_clearing = {}, false end
	-- Without a ram the soldiers wait out of reach until the walls are down.
	if not assault or staged == 0 or m_clearing or not open then
		m_storm, m_stagedAt, m_staged = false, nil, 0
	elseif not m_storm then
		if staged > m_staged then m_stagedAt, m_staged = Turn(), staged end
		-- After a while those present go, if they are at least half of the force; three times as long, whoever is there.
		local waited = Turn() - m_stagedAt
		if m_quick or staged >= STAGE_UNITS or (waited >= STAGE_TURNS and 2 * staged >= front) or waited >= 3 * STAGE_TURNS then
			m_storm = true
			Log("storm", { units = staged, front = front })
		end
	end
	if not assault then m_grind = nil else m_fought = key end
	if assault ~= m_assault then
		m_assault, m_lastFight = assault, Turn()
		Log("phase", { assault = assault, gathered = #waiting, front = front, needed = needed, defenders = outlook and outlook.defenders,
			defence = outlook and outlook.defence, walls = outlook and outlook.walls })
	end
	WatchStall(target, outlook)
end

-- Missionaries and apostles in sight of a major rival.
function Preachers(war)
	local list = {}
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and p:IsMajor() and (not war or AtWarWith(p:GetID())) then
			for _, u in p:GetUnits():Members() do
				local at = { x = u:GetX(), y = u:GetY(), player = p:GetID(), id = u:GetID(), distance = 1e9 }
				if (UnitInfo(u).ReligiousStrength or 0) > 0 and PlayersVisibility[Me()]:IsVisible(at.x, at.y) then
					for _, city in Players[Me()]:GetCities():Members() do
						at.distance = math.min(at.distance, Map.GetPlotDistance(city:GetX(), city:GetY(), at.x, at.y))
					end
					list[#list + 1] = at
				end
			end
		end
	end
	return list
end

-- How many of our cities follow the religion of a rival, and whose it is.
function RivalFaith()
	local owners, count, cities, rivals = {}, {}, 0, {}
	for _, p in ipairs(PlayerManager.GetAlive()) do
		local own = p:IsMajor() and Try("religion_created", function() return p:GetReligion():GetReligionTypeCreated() end)
		if own and own > 0 then owners[own] = p:GetID() end
		if p:IsMajor() and p:GetID() ~= Me() then rivals[#rivals + 1] = p:GetID() end
	end
	local best
	for _, city in Players[Me()]:GetCities():Members() do
		cities = cities + 1
		local faith = Try("city_religion", function() return city:GetReligion():GetMajorityReligion() end)
		local owner = faith and faith > 0 and (owners[faith] or #rivals == 1 and rivals[1])      -- 0 is a pantheon
		if owner and owner ~= Me() then
			count[owner] = (count[owner] or 0) + 1
			if not best or count[owner] > count[best] then best = owner end
		end
	end
	return best, best and count[best] or 0, cities
end

-- Poland v41 lost to a religious victory on turn 78: more than half of our five cities had been converted, and nobody looked.
-- Without a religion of our own the answer is war, since only then may soldiers condemn missionaries.
function FaithWar(player)
	local owner, converted, cities = RivalFaith()
	local near
	local preachers = Preachers()
	for _, p in ipairs(preachers) do if p.distance <= FAITH_NEAR and (not near or p.distance < near.distance) then near = p end end
	local report = converted .. "/" .. cities .. ":" .. #preachers .. ":" .. (near and near.distance or "")
	if report ~= m_faithLogged then
		m_faithLogged = report
		Log("faith", { converted = converted, cities = cities, player = owner, preachers = #preachers, near = near and near.distance,
			at = near and near.x .. "," .. near.y })
	end
	local foe = converted > 0 and owner or near and near.player
	if not foe or AtWarWith(foe) then return nil end
	-- A religion wins with more than half of the cities.
	if CountArmy(player) >= FAITH_ARMY or 2 * (converted + 1) > cities and converted > 0 then return { player = foe, faith = true } end
end

function PlanWar(player)
	local target = FindTarget()
	local faith = Try("faith_war", function() return FaithWar(player) end)
	if m_assault and target and not AtWarWith(target.player) then return target end
	return faith
end

-- Soldiers share a plot with missionaries and remove them there, as long as they have movement left.
function PlanHeretic(unit)
	local row = GameInfo.UnitCommands and GameInfo.UnitCommands["UNITCOMMAND_CONDEMN_HERETIC"]
	if not row then return nil end
	if UnitManager.CanStartCommand(unit, row.Hash, false, true) then
		Log("condemn", { id = unit:GetID(), x = unit:GetX(), y = unit:GetY() })
		return { name = "condemn", command = row.Hash }
	end
	if unit:GetDamage() >= HURT or m_healing[unit:GetID()] then return nil end
	local reach = {}
	for _, id in pairs(UnitManager.GetReachableMovement(unit) or {}) do reach[id] = true end
	local mine = OccupiedPlots()
	local best, bestDistance
	for _, p in ipairs(Preachers(true)) do
		local d = Distance(unit, p)
		local limit = m_assault and m_committed[unit:GetID()] and 1 or HERETIC_DISTANCE
		if d > 0 and d <= limit and (d <= 2 or p.distance <= FAITH_NEAR + 2) and (not best or d < bestDistance) then
			local closer = 0
			for _, u in Players[Me()]:GetUnits():Members() do
				if u:GetID() ~= unit:GetID() and IsArmy(u) and u:GetDamage() < HURT and Distance(u, p) < d then closer = closer + 1 end
			end
			if closer < HUNTERS then best, bestDistance = p, d end
		end
	end
	if not best then return nil end
	local key = best.x .. "," .. best.y
	local near = reach[Map.GetPlot(best.x, best.y):GetIndex()] or false
	Log("heretic", { id = unit:GetID(), at = key, distance = bestDistance, reach = near, taken = mine[key], bad = m_badPlots[key] })
	-- Next to it: whether the game lists a plot with a foreigner as one to walk to is not known.
	if (near or bestDistance == 1) and not mine[key] and not m_badPlots[key]
		and Survives(unit, best.x, best.y, 100 - unit:GetDamage()) then
		local plan = PlanMove(unit, "heretic", best.x, best.y)
		if plan then return plan end
	end
	return bestDistance > 1 and PlanStep(unit, "heretic", best.x, best.y) or nil
end

function DoWar(player)
	if m_warAsked and AtWarWith(m_warAsked) then
		Confirm("war")
		m_warAsked = nil
		if m_asked.war then m_asked.war.done = true end
		return false
	end
	local target = PlanWar(player)
	if not target then return false end
	-- Wait for the answer, so units are not sent to rest before the war starts.
	local asked = m_asked.war
	if asked and m_clock - asked.at < RETRY_SECONDS then return true end
	local may, ask = MayAsk("war")
	if not may then return false end
	ask.what = target.player
	if ask.n == MAX_ATTEMPTS and target.minor then
		m_refused[target.player] = true
		Log("war_refused", { on = target.player })
		return true
	end
	m_warAsked = target.player
	if ask.n <= 2 then
		local p = {}
		p[PlayerOperations.PARAM_PLAYER_ONE] = Me()
		p[PlayerOperations.PARAM_PLAYER_TWO] = target.player
		UI.RequestPlayerOperation(Me(), PlayerOperations.DIPLOMACY_DECLARE_WAR, p)
	else
		DiplomacyManager.RequestSession(Me(), target.player, "DECLARE_SURPRISE_WAR")
	end
	if ask.n == MAX_ATTEMPTS then m_problem = "전쟁 선포가 적용되지 않음" end
	Log("war", { on = target.player, try = ask.n, faith = target.faith })
	return true
end

-- The game's own combat preview: damage we take and deal, and whether each side dies.
function Preview(unit, x, y, ranged)
	local r = CombatManager.SimulateAttackInto(unit:GetComponentID(), ranged and ((UnitInfo(unit).Bombard or 0) > 0 and CombatTypes.BOMBARD or CombatTypes.RANGED) or nil, x, y)
	local a, d = r and r[CombatResultParameters.ATTACKER], r and r[CombatResultParameters.DEFENDER]
	if not a or not d or not a[CombatResultParameters.DAMAGE_TO] or not d[CombatResultParameters.DAMAGE_TO] then return nil end
	return {
		taken = a[CombatResultParameters.DAMAGE_TO],
		-- Damage to walls is listed apart from damage to the city behind them.
		dealt = d[CombatResultParameters.DAMAGE_TO] + (d[CombatResultParameters.DEFENSE_DAMAGE_TO] or 0),
		left = a[CombatResultParameters.MAX_HIT_POINTS] - a[CombatResultParameters.FINAL_DAMAGE_TO],
		-- Real damage varies around the preview, so leave a margin.
		dies = a[CombatResultParameters.FINAL_DAMAGE_TO] + 0.2 * a[CombatResultParameters.DAMAGE_TO] >= a[CombatResultParameters.MAX_HIT_POINTS],
		hurt = d[CombatResultParameters.FINAL_DAMAGE_TO], health = d[CombatResultParameters.MAX_HIT_POINTS],
		kills = d[CombatResultParameters.FINAL_DAMAGE_TO] >= d[CombatResultParameters.MAX_HIT_POINTS],
	}
end

-- Everything we may attack that is visible and in reach. Cities come with city = true.
function TargetsInReach(unit, reach)
	local vis, out = PlayersVisibility[Me()], {}
	local function add(x, y, isCity)
		if vis:IsVisible(x, y) and Map.GetPlotDistance(unit:GetX(), unit:GetY(), x, y) <= reach then
			out[#out + 1] = { x = x, y = y, city = isCity }
		end
	end
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and AtWarWith(p:GetID()) then
			for _, city in p:GetCities():Members() do add(city:GetX(), city:GetY(), true) end
			for _, enemy in p:GetUnits():Members() do add(enemy:GetX(), enemy:GetY(), false) end
		end
	end
	return out
end

-- `last`: there is no way out, so rather go down fighting.
function PlanAttack(unit, last)
	if m_attacked[unit:GetID()] then return nil end
	local info = UnitInfo(unit)
	local ranged = Shot(info) > 0
	local hurt = (unit:GetDamage() >= HURT or m_healing[unit:GetID()]) and not last and not (m_finish and m_committed[unit:GetID()])
	local best, bestScore
	local goal = FindTarget()
	for _, t in ipairs(TargetsInReach(unit, ranged and info.Range or 1)) do
		-- The city itself is only worth hitting when everybody is there.
		local see = (m_assault or not t.city) and not m_failedAttacks[unit:GetID() .. ">" .. t.x .. "," .. t.y]
			and Try("combat_preview", function() return Preview(unit, t.x, t.y, ranged) end)
		-- Never throw a unit away, except for the blow that takes the city.
		local capital = t.city and goal and t.x == goal.x and t.y == goal.y
		if see and t.city and ranged and see.hurt - see.dealt >= see.health - 1 then see = nil end   -- down already, only a soldier can take it
		if see and t.city and ranged then see.kills = false end     -- arrows do not take cities
		if see and t.city and see.dealt < (ranged and 1 or MIN_CITY_DAMAGE) and not see.kills then see = nil end
		if see and see.taken > 0 and see.left < KEEP_HP and not see.kills
			and not (t.city and see.hurt >= FINISH * see.health) then see = nil end
		-- What comes on their turn counts as well. Only a city that is about to fall is worth a unit.
		if see and not last and not (t.city and (see.kills or m_quick or see.hurt >= FINISH * see.health)) then
			local moves = see.kills and not ranged and not t.city
			if not Survives(unit, moves and t.x or unit:GetX(), moves and t.y or unit:GetY(),
				ranged and 100 - unit:GetDamage() or see.left, see.kills and t or nil) then see = nil end
		end
		-- Units in the open first, or they cut down whoever stands at the city.
		if see and t.city and m_clearing and not see.kills and see.hurt < FINISH * see.health then see = nil end
		if see and ranged and not CanOrder(unit, UnitOperationTypes.RANGE_ATTACK,
			{ [UnitOperationTypes.PARAM_X] = t.x, [UnitOperationTypes.PARAM_Y] = t.y }) then see = nil end   -- no line of sight
		if see and (see.kills or not hurt) and (not see.dies or (t.city and see.kills)) then
			local score = WEIGHT.dealt * see.dealt - WEIGHT.taken * see.taken
				+ (see.kills and WEIGHT.kill or 0) + (capital and WEIGHT.city or 0)
			local worth = score > 0
			if not t.city then score = score + WEIGHT.focus * math.max(0, see.hurt - see.dealt) end
			if worth and (not best or score > bestScore) then best, bestScore, t.see = t, score, see end
		end
	end
	if ranged and m_assault and goal and goal.city and not (best and best.city) and Distance(unit, goal) <= (info.Range or 1)
		and m_stall.noShot ~= Turn() then
		m_stall.noShot = Turn()
		local see = Try("combat_preview", function() return Preview(unit, goal.x, goal.y, true) end)
		Log("no_shot", { id = unit:GetID(), x = unit:GetX(), y = unit:GetY(), dealt = see and see.dealt, hurt = see and see.hurt, health = see and see.health,
			danger = Danger(unit, unit:GetX(), unit:GetY()), moves = Try("moves", function() return unit:GetMovesRemaining() end),
			order = CanOrder(unit, UnitOperationTypes.RANGE_ATTACK, { [UnitOperationTypes.PARAM_X] = goal.x, [UnitOperationTypes.PARAM_Y] = goal.y }) })
	end
	if not best then return nil end
	local p = {}
	p[UnitOperationTypes.PARAM_X] = best.x
	p[UnitOperationTypes.PARAM_Y] = best.y
	if not ranged then
		p[UnitOperationTypes.PARAM_MODIFIERS] = UnitOperationMoveModifiers.ATTACK
			+ UnitOperationMoveModifiers.MOVE_IGNORE_UNEXPLORED_DESTINATION
	end
	return { name = "attack", op = ranged and UnitOperationTypes.RANGE_ATTACK or UnitOperationTypes.MOVE_TO,
		params = p, x = best.x, y = best.y, see = best.see, city = best.city, score = bestScore }
end

------------------------------------------------------------------ pillaging
function Operation(name)
	local row = GameInfo.UnitOperations[name]
	return row and row.Hash
end

-- What an unspoiled enemy improvement gives to the unit pillaging it: healing, other loot; or nil.
function LootAt(plot, unit)
	local owner = plot:GetOwner()
	if owner == -1 or owner == Me() or not AtWarWith(owner) then return nil end
	local row = GameInfo.Improvements[plot:GetImprovementType()]
	if not row or plot:IsImprovementPillaged() or not row.PlunderType or row.PlunderType == "NO_PLUNDER" then return nil end
	if row.PlunderType == "PLUNDER_HEAL" then return math.min(row.PlunderAmount or 50, unit:GetDamage()), 0 end
	return 0, 1
end

function PlanPillage(unit)
	local heal, loot = LootAt(Map.GetPlot(unit:GetX(), unit:GetY()), unit)
	local op = heal and Operation("UNITOPERATION_PILLAGE")
	-- The wounded pillage only what heals them, and only if that saves them. Otherwise they run.
	if heal and heal <= 0 and (unit:GetDamage() >= HURT or m_healing[unit:GetID()] or Endangered(unit)) then return nil end
	if heal and heal > 0 and not Survives(unit, unit:GetX(), unit:GetY(), 100 - unit:GetDamage() + heal) then return nil end
	local score = heal and WEIGHT.heal * heal + WEIGHT.loot * loot or 0
	-- Healing a scratch is not worth the turn or the farm.
	if op and score >= WEIGHT.loot and CanOrder(unit, op) then
		return { name = "pillage", op = op, score = score }
	end
end

-- The best thing this unit can do from where it stands.
function PlanAction(unit)
	local attack = PlanAttack(unit)
	local pillage = Try("plan_pillage", function() return PlanPillage(unit) end)
	if pillage and (not attack or pillage.score > attack.score) then return pillage end
	if not attack or (not attack.city and not attack.see.kills) then
		local rob = Try("plan_rob", function() return PlanRob(unit) end)
		if rob then return rob end
		local capture = Try("plan_capture", function() return PlanCapture(unit) end)
		if capture then return capture end
	end
	return attack
end

------------------------------------------------------------------ army movement
-- Plots nobody may end a move on: our units and every foreign unit we can see.
function OccupiedPlots()
	local mine, foreign = {}, {}
	local vis = PlayersVisibility[Me()]
	for _, p in ipairs(PlayerManager.GetAlive()) do
		for _, u in p:GetUnits():Members() do
			local x, y = u:GetX(), u:GetY()
			if p:GetID() == Me() then mine[x .. "," .. y] = true
			elseif vis:IsVisible(x, y) then foreign[x .. "," .. y] = true end
		end
	end
	return mine, foreign
end

-- Walking distance from every land plot to (x, y); known = true: only over explored ground. Our own units on the road are ignored on
-- purpose: the game's
-- pathfinder walks around them, which sent units back and forth between two routes every turn.
-- known: over explored land only. war: as if we were at war with the owner of that plot already.
function Field(x, y, known, war)
	local key = x .. "," .. y .. (known and " known" or "") .. (war and " war" or "")
	if m_fields[key] then return m_fields[key] end
	local vis = PlayersVisibility[Me()]
	local mine, foreign = OccupiedPlots()
	local goalOwner = Map.GetPlot(x, y):GetOwner()
	local function cost(plot)
		local px, py = plot:GetX(), plot:GetY()
		if not vis:IsRevealed(px, py) then return not known and 3 or nil end
		if plot:IsWater() or plot:IsImpassable() then return nil end
		local c = math.max(1, plot:GetMovementCost() or 1)
		if IsForeign(plot) and not AtWarWith(plot:GetOwner()) and not (war and plot:GetOwner() == goalOwner) then
			if m_closed[plot:GetOwner()] and plot:GetOwner() ~= goalOwner then return nil end
			c = c + 20                 -- borders may be closed
		end
		local at = px .. "," .. py
		-- Only those who have already arrived count as obstacles, so the next ones spread out around them.
		if foreign[at] or (mine[at] and Map.GetPlotDistance(x, y, px, py) <= RALLY_RADIUS) then c = c + 3 end
		return math.floor(c)
	end
	local start = Map.GetPlot(x, y)
	local dist, buckets, last, d = { [start:GetIndex()] = 0 }, { [0] = { start } }, 0, 0
	while d <= last do
		for _, plot in ipairs(buckets[d] or {}) do
			local step = dist[plot:GetIndex()] == d and (d == 0 and 1 or cost(plot))
			if step then
				for dir = 0, 5 do
					local n = Map.GetAdjacentPlot(plot:GetX(), plot:GetY(), dir)
					local total = d + step
					if n and total < (dist[n:GetIndex()] or 1e9) and cost(n) then
						dist[n:GetIndex()] = total
						buckets[total] = buckets[total] or {}
						table.insert(buckets[total], n)
						last = math.max(last, total)
					end
				end
			end
		end
		d = d + 1
	end
	m_fields[key] = dist
	return dist
end

-- How many unseen plots come into view from there.
function GainAt(x, y)
	local vis, dark, gain = PlayersVisibility[Me()], {}, 0
	local function look(p)
		if p and not dark[p:GetIndex()] and not vis:IsRevealed(p:GetX(), p:GetY()) then
			dark[p:GetIndex()], gain = true, gain + 1
		end
	end
	for dir = 0, 5 do look(Map.GetAdjacentPlot(x, y, dir)) end
	if gain == 0 then return 0 end     -- not on the edge of the known world
	for dir = 0, 5 do
		local n = Map.GetAdjacentPlot(x, y, dir)
		for dir2 = 0, 5 do if n then look(Map.GetAdjacentPlot(n:GetX(), n:GetY(), dir2)) end end
	end
	return gain
end

-- The edge of the known world worth walking to: much to uncover, short walk, away from home
-- (the enemy never starts next to us) and not where another explorer is going.
-- The cities we know of a rival whose capital we have not seen yet.
function CapitalClues()
	local goal = FindGoal()
	if not goal or goal.capital or goal.minor or not Players[goal.player] then return nil end
	local out = {}
	for _, city in Players[goal.player]:GetCities():Members() do
		if PlayersVisibility[Me()]:IsRevealed(city:GetX(), city:GetY()) then out[#out + 1] = city end
	end
	return #out > 0 and out or nil
end
function NearestOf(cities, x, y)
	local best = 1e9
	for _, city in ipairs(cities) do best = math.min(best, Map.GetPlotDistance(city:GetX(), city:GetY(), x, y)) end
	return best
end
function FindExplorePlot(unit)
	local around = Try("clues", CapitalClues) or nil
	if around and #around ~= m_clues then m_clues, m_exploring = #around, {} end   -- a new city: everybody looks there
	local vis, home, others = PlayersVisibility[Me()], HomePlot(), {}
	for _, u in Players[Me()]:GetUnits():Members() do
		local goal = u:GetID() ~= unit:GetID() and m_exploring[u:GetID()]
		if goal then others[#others + 1] = goal end
	end
	local field = Field(unit:GetX(), unit:GetY())
	local function open(x, y) return (m_dead[x .. "," .. y] or 0) <= Turn() end
	local old = m_exploring[unit:GetID()]
	if old and open(old.x, old.y) and GainAt(old.x, old.y) > 0
		and (field[Map.GetPlot(old.x, old.y):GetIndex()] or 0) > 0 then return old.x, old.y end
	local best, bestScore
	local goal = FindGoal()
	for index, d in pairs(field) do
		local plot = Map.GetPlotByIndex(index)
		local x, y = plot:GetX(), plot:GetY()
		if d > 0 and vis:IsRevealed(x, y) and open(x, y) and not plot:IsWater() then
			local gain = GainAt(x, y)
			if gain > 0 then
				local score = gain - 2 * d - (gain < EXPLORE_GAIN and 50 or 0)
					+ math.min(2 * FAR_DISTANCE, Map.GetPlotDistance(home:GetX(), home:GetY(), x, y))
				-- Their capital is known, the way there is not: look for it.
				-- The capital is rarely far from their other cities: Poland v27 saw one on turn 35 and the capital, three
				-- tiles from it, on turn 68, while its two explorers went on to the far end of the map.
				if around then score = score - TOWARDS * NearestOf(around, x, y) end
				if goal and goal.capital and not goal.sure then score = score - TOWARDS * Map.GetPlotDistance(goal.x, goal.y, x, y) end
				for _, o in ipairs(others) do
					score = score - 2 * math.max(0, EXPLORE_APART - Map.GetPlotDistance(o.x, o.y, x, y))
				end
				-- Ties go to the lower index, so ADVISE and AUTO agree.
				if not best or score > bestScore or (score == bestScore and index < best:GetIndex()) then
					best, bestScore = plot, score
				end
			end
		end
	end
	m_exploring[unit:GetID()] = best and { x = best:GetX(), y = best:GetY() } or nil
	if best then return best:GetX(), best:GetY() end
end

-- Free plots this unit can reach this turn.
function ReachablePlots(unit)
	local mine, foreign = OccupiedPlots()
	local out = {}
	for _, id in pairs(UnitManager.GetReachableMovement(unit) or {}) do
		local plot = Map.GetPlotByIndex(id)
		local key = plot and plot:GetX() .. "," .. plot:GetY()
		if plot and not mine[key] and not foreign[key] and not m_badPlots[key] and not plot:IsWater() then
			out[#out + 1] = plot
		end
	end
	return out
end

function IsFresh(unit)
	return unit:GetMovesRemaining() >= unit:GetMaxMoves()
end

-- A unit trained on top of another of its kind may neither fortify nor skip: it has to step aside.
function PlanMakeRoom(unit)
	local x, y, class, shared = unit:GetX(), unit:GetY(), UnitInfo(unit).FormationClass, false
	for _, u in Players[Me()]:GetUnits():Members() do
		if u:GetID() ~= unit:GetID() and u:GetX() == x and u:GetY() == y
			and UnitInfo(u).FormationClass == class then shared = true end
	end
	if not shared then return nil end
	local best, bestDistance
	for _, plot in ipairs(ReachablePlots(unit)) do
		local d = Map.GetPlotDistance(x, y, plot:GetX(), plot:GetY())
		if not best or d < bestDistance then best, bestDistance = plot, d end
	end
	return best and PlanMove(unit, "make_room", best:GetX(), best:GetY())
end

-- One turn's walk towards (x, y). Only ever gets closer; waits if everything closer is taken.
-- Second result: "queue" when our own units are in the way, "stuck" when something else is.
function PlanStep(unit, name, x, y, city, keep)
	local field = Field(x, y)
	local here = field[Map.GetPlot(unit:GetX(), unit:GetY()):GetIndex()] or 1e9
	-- Among the plots that bring us closer, rather one where no flood or fire is due. Those who have
	-- all but arrived at a waiting place stay on safe ground instead of closing up.
	local best, bestDistance = nil, 1e9
	local arrived = name == "muster" and Distance(unit, { x = x, y = y }) <= RALLY_RADIUS + 2
	if arrived then bestDistance = here + Hazard(Map.GetPlot(unit:GetX(), unit:GetY())) end
	local health, risk = 100 - unit:GetDamage(), nil
	local careful = IsArmy(unit) and #Enemies() > 0 and not (m_quick and m_committed[unit:GetID()])
	if careful then risk = Danger(unit, unit:GetX(), unit:GetY()) end
	for _, plot in ipairs(ReachablePlots(unit)) do
		local steps = field[plot:GetIndex()]
		if careful and steps and steps < here and Danger(unit, plot:GetX(), plot:GetY()) > risk
			and not Survives(unit, plot:GetX(), plot:GetY(), health) then steps = nil end
		local d = steps and steps + Hazard(plot)
		if d and steps < here and d < bestDistance and not (keep and Map.GetPlotDistance(plot:GetX(), plot:GetY(), x, y) < keep)
			and not (city and plot:GetX() == city.x and plot:GetY() == city.y) then best, bestDistance = plot, d end
	end
	if best then return PlanMove(unit, name, best:GetX(), best:GetY()) end
	-- Fresh, and the next plot is free but not on offer: that border is closed. Plan around it from now on.
	local mine, foreign = OccupiedPlots()
	local reach, why = {}, "stuck"
	for _, id in pairs(UnitManager.GetReachableMovement(unit) or {}) do reach[id] = true end
	for dir = 0, 5 do
		local n = Map.GetAdjacentPlot(unit:GetX(), unit:GetY(), dir)
		local d = n and field[n:GetIndex()]
		if d and d < here then
			local key, owner = n:GetX() .. "," .. n:GetY(), n:GetOwner()
			if mine[key] then why = "queue"
			elseif not foreign[key] and not reach[n:GetIndex()] and IsForeign(n) and not AtWarWith(owner)
				and not m_closed[owner] and next(reach) and IsFresh(unit) then
				m_closed[owner], m_fields, m_closings = true, {}, m_closings + 1
				Log("closed_border", { player = owner, at = key })
			end
		end
	end
	return nil, why
end

function PlanExplore(unit)
	for _ = 1, 3 do
		local x, y = FindExplorePlot(unit)
		if not x then return nil end
		local plan, why = PlanStep(unit, "explore", x, y)
		if plan then
			plan.goal = x .. "," .. y
			return plan
		end
		if why == "queue" then return nil end
		if not IsFresh(unit) then return nil end   -- merely out of breath
		m_dead[x .. "," .. y] = Turn() + DEAD_GOAL_TURNS
	end
end

-- A city heals 20 a turn unless all six tiles around it are occupied by us, in our units' zone of
-- control, or impassable. Tiles next to a plot that a unit standing there controls:
function ZoneOf(plot, visit)
	visit(plot)
	for dir = 0, 5 do
		local n = Map.GetAdjacentPlot(plot:GetX(), plot:GetY(), dir)
		-- Zone of control does not reach across a river.
		if n and not (plot.IsRiverCrossingToPlot and plot:IsRiverCrossingToPlot(n)) then visit(n) end
	end
end

-- The plot next to the city from which this unit closes off the most, for the shortest walk.
function SiegeSpot(unit, target)
	local id, ring, open = unit:GetID(), {}, {}
	for dir = 0, 5 do
		local plot = Map.GetAdjacentPlot(target.x, target.y, dir)
		if plot and not plot:IsImpassable() then
			ring[#ring + 1] = plot
			open[plot:GetIndex()] = true
		end
	end
	local mine, foreign = OccupiedPlots()
	local claimed = {}
	for _, other in Players[Me()]:GetUnits():Members() do
		if other:GetID() ~= id and IsArmy(other) then
			local at = Map.GetPlot(other:GetX(), other:GetY())
			local claim = m_committed[other:GetID()] and m_siegeSpots[other:GetID()]
			if claim then
				claimed[claim] = true
				at = Map.GetPlotByIndex(claim)
			end
			ZoneOf(at, function(p) open[p:GetIndex()] = nil end)
		end
	end
	local here = Map.GetPlot(unit:GetX(), unit:GetY()):GetIndex()
	local best, bestScore
	for _, plot in ipairs(ring) do
		local index = plot:GetIndex()
		local key = plot:GetX() .. "," .. plot:GetY()
		local steps = Field(plot:GetX(), plot:GetY())[here]
		if steps and not plot:IsWater() and not claimed[index] and not foreign[key]
			and (index == here or not mine[key]) then
			local gain = 0
			ZoneOf(plot, function(p) if open[p:GetIndex()] then gain = gain + 1 end end)
			local score = SIEGE_STEPS * gain - steps + (m_siegeSpots[id] == index and 1 or 0)
			if not best or score > bestScore then best, bestScore = plot, score end
		end
	end
	return best
end

function LogSiege(player)
	local target = m_assault and FindTarget()
	if not target or not AtWarWith(target.player) then return end
	local outlook = CityOutlook(target)
	if not outlook then return end
	local state = Turn() .. tostring(outlook.district:IsUnderSiege())
	if state == m_siegeLogged then return end
	m_siegeLogged = state
	Log("siege", { closed = outlook.district:IsUnderSiege(), defence = outlook.defence, walls = outlook.walls,
		needed = outlook.needed, damage = outlook.district:GetDamage(DefenseTypes.DISTRICT_GARRISON) })
end

-- A wounded unit prefers an enemy farm it can reach over a long walk home.
function PlanForage(unit)
	local best, bestHeal
	for _, plot in ipairs(ReachablePlots(unit)) do
		local heal = LootAt(plot, unit) or 0
		if heal > (bestHeal or 0) and Survives(unit, plot:GetX(), plot:GetY(), 100 - unit:GetDamage()) then best, bestHeal = plot, heal end
	end
	if best then return PlanMove(unit, "forage", best:GetX(), best:GetY()) end
end

-- How many of our healthy units are nearer to (x, y) than this one.
function CloserGuards(unit, x, y, d)
	local n = 0
	for _, u in Players[Me()]:GetUnits():Members() do
		if IsArmy(u) and u:GetDamage() < REFIT and not m_healing[u:GetID()] and not (m_assault and m_committed[u:GetID()]) then
			local other = Map.GetPlotDistance(u:GetX(), u:GetY(), x, y)
			if other < d or (other == d and u:GetID() < unit:GetID()) then n = n + 1 end
		end
	end
	return n
end

-- The enemy unit nearest to this one that stands close to one of our cities.
function FindThreat(unit)
	local vis, best, bestDistance = PlayersVisibility[Me()], nil, DEFEND_DISTANCE + 1
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and AtWarWith(p:GetID()) then
			for _, enemy in p:GetUnits():Members() do
				local x, y = enemy:GetX(), enemy:GetY()
				local d = Map.GetPlotDistance(unit:GetX(), unit:GetY(), x, y)
				if d < bestDistance and vis:IsVisible(x, y) and (UnitInfo(enemy).Combat or 0) > 0 and CloserGuards(unit, x, y, d) < GUARDS then
					for _, city in Players[Me()]:GetCities():Members() do
						if Map.GetPlotDistance(city:GetX(), city:GetY(), x, y) <= THREAT_DISTANCE then
							best, bestDistance = { x = x, y = y }, d
							break
						end
					end
				end
			end
		end
	end
	return best
end

function NearestOwnCity(unit)
	local best
	for _, city in Players[Me()]:GetCities():Members() do
		local spot = { x = city:GetX(), y = city:GetY() }
		if not best or Distance(unit, spot) < Distance(unit, best) then best = spot end
	end
	return best
end

function Destination(unit)
	if unit:GetDamage() < REFIT and not m_healing[unit:GetID()] and not (m_assault and m_committed[unit:GetID()]) then
		local threat = Try("threat", function() return FindThreat(unit) end)
		if threat then return threat, "defend" end
	end
	if Explores(unit) then return nil end
	local target = FindTarget()
	local rally = target and FindRally(Players[Me()], target)
	if IsGrowing() and Turn() >= GROW_ARM then      -- gather in the city nearest to them before the march: it took v34 19 turns
		local goal, near = FindGoal(), nil
		for _, city in Players[Me()]:GetCities():Members() do
			local spot = { x = city:GetX(), y = city:GetY() }
			spot.d = goal and Map.GetPlotDistance(spot.x, spot.y, goal.x, goal.y)
			if spot.d and (not near or spot.d < near.d) then near = spot end
		end
		if near and unit:GetDamage() < REFIT and Distance(unit, near) > RALLY_RADIUS then return near, "muster" end
		return nil
	end
	if not rally then return nil end
	if m_assault and m_committed[unit:GetID()] and not m_healing[unit:GetID()] and AtWarWith(target.player) then return target, "advance" end
	if unit:GetDamage() < HURT and not m_healing[unit:GetID()] then return rally, "muster" end
	local home = NearestOwnCity(unit)
	return home and Distance(unit, home) <= HEAL_DISTANCE and home or rally, "retreat"
end

-- No free way to the rally point: at least make room next to the city for somebody healthy.
function PlanStepBack(unit)
	local target = FindTarget()
	if not target or Distance(unit, target) > 2 then return nil end
	local best, bestDistance = nil, Distance(unit, target)
	for _, plot in ipairs(ReachablePlots(unit)) do
		local d = Map.GetPlotDistance(plot:GetX(), plot:GetY(), target.x, target.y)
		if d > bestDistance then best, bestDistance = plot, d end
	end
	return best and PlanMove(unit, "retreat", best:GetX(), best:GetY())
end

-- In range, but hills or woods hide the target: try another plot that is in range.
function PlanView(unit, spot)
	local range, id = UnitInfo(unit).Range or 1, unit:GetID()
	if m_attacked[id] or not PlayersVisibility[Me()]:IsVisible(spot.x, spot.y) or CanOrder(unit, UnitOperationTypes.RANGE_ATTACK,
		{ [UnitOperationTypes.PARAM_X] = spot.x, [UnitOperationTypes.PARAM_Y] = spot.y }) then return nil end
	local to = ">" .. spot.x .. "," .. spot.y
	-- Out of movement is no reason to think that nothing can be seen from here.
	if not Try("moves", function() return unit:GetMovesRemaining() <= 0 end) then
		m_noView[unit:GetX() .. "," .. unit:GetY() .. to] = true
	end
	local best, bestScore
	for _, plot in ipairs(ReachablePlots(unit)) do
		local x, y = plot:GetX(), plot:GetY()
		local d = Map.GetPlotDistance(x, y, spot.x, spot.y)
		if d > 0 and d <= range and not m_noView[x .. "," .. y .. to] and Survives(unit, x, y, 100 - unit:GetDamage()) then
			local score = Danger(unit, x, y) / 10 + Distance(unit, { x = x, y = y }) + Hazard(plot) + (d < range and 2 or 0)
			if not best or score < bestScore then best, bestScore = plot, score end
		end
	end
	return best and PlanMove(unit, "advance", best:GetX(), best:GetY())
end

-- Two of ours trade places, where the road is too narrow to pass: somebody fresh for a wounded unit in front, a soldier
-- for an archer that has nothing to shoot at. Both need the movement for it; the game says whether they have.
function PlanSwap(unit, spot)
	local op = UnitOperationTypes.SWAP_UNITS
	-- Poland v38 besieged a capital for 46 turns; three bombards stood five to seven plots away the whole time, behind pikes
	-- and knights who can do nothing about walls.
	local passes = ENGINES_PASS and IsSiege(unit) and m_assault
	if not op or not SWAPS or m_swapped[unit:GetID()] and not passes or m_healing[unit:GetID()] or not IsArmy(unit) then return nil end
	local field = Field(spot.x, spot.y)
	local here = field[Map.GetPlot(unit:GetX(), unit:GetY()):GetIndex()]
	if not here then return nil end
	if passes then
		local target = FindTarget()
		local outlook = target and CityOutlook(target)
		passes = outlook and outlook.walls > 0
		if not passes and m_swapped[unit:GetID()] then return nil end
	end
	local best, bestScore
	for _, u in Players[Me()]:GetUnits():Members() do
		local x, y = u:GetX(), u:GetY()
		if u:GetID() ~= unit:GetID() and IsArmy(u) and not m_swapped[u:GetID()] and u:GetMovesRemaining() > 0 and Distance(unit, { x = x, y = y }) == 1 then
			local there = field[Map.GetPlot(x, y):GetIndex()]
			local score = m_healing[u:GetID()] and 100 + u:GetDamage() or passes and not IsSiege(u) and 60 + (IsRanged(u) and 0 or 10)
				or m_assault and not IsRanged(unit) and IsRanged(u) and not (ENGINES_PASS and IsSiege(u)) and 50 or nil
			if score and there and there < here and (not best or score > bestScore)
				and (#Enemies() == 0 or Survives(unit, x, y, 100 - unit:GetDamage())) then
				local p = { [UnitOperationTypes.PARAM_X] = x, [UnitOperationTypes.PARAM_Y] = y }
				if CanOrder(unit, op, p) then best, bestScore = { name = "swap", op = op, params = p, x = x, y = y, with = u:GetID() }, score end
			end
		end
	end
	if best then m_swapped[unit:GetID()], m_swapped[best.with] = true, true end
	return best
end

function Swap(unit, spot) return Try("swap", function() return PlanSwap(unit, spot) end) or nil end

function PlanCampaign(unit)
	-- Everything worth hitting has been hit by now: those who would not live through the enemy's turn leave.
	if not (m_quick and m_committed[unit:GetID()]) and Try("endangered", function() return Endangered(unit) end) then
		local flee = Try("flee", function() return PlanFlee(unit) end)
		if flee then return flee end
		local last = Try("last_stand", function() return PlanAttack(unit, true) end)
		if last then return last end
	end
	local spot, name = Destination(unit)
	if not spot then return nil end
	if name == "retreat" then
		local heal = LootAt(Map.GetPlot(unit:GetX(), unit:GetY()), unit)
		if heal and heal > 0 and not Endangered(unit) then return nil end   -- on a farm already: pillage it next turn
		local forage = Try("plan_forage", function() return PlanForage(unit) end)
		if forage then return forage end
	end
	if name == "defend" then return PlanStep(unit, name, spot.x, spot.y, spot) end
	if name == "advance" then
		if m_clearing and m_focus then return PlanHunt(unit) end
		if Distance(unit, spot) <= (IsRanged(unit) and UnitInfo(unit).Range or 1) then
			return IsRanged(unit) and AtWarWith(FindTarget().player) and Try("view", function() return PlanView(unit, spot) end) or nil
		end
		if IsRanged(unit) then return PlanStep(unit, name, spot.x, spot.y, spot, UnitInfo(unit).Range) or Swap(unit, spot) end
		if not m_storm then
			local stage = StageDistance(CityOutlook(FindTarget()))
			if Distance(unit, spot) <= stage then return nil end
			return PlanStep(unit, name, spot.x, spot.y, spot, stage) or Swap(unit, spot)
		end
		if Distance(unit, spot) <= RALLY_DISTANCE then
			local plot = Try("siege_spot", function() return SiegeSpot(unit, spot) end)
			if plot then
				m_siegeSpots[unit:GetID()] = plot:GetIndex()
				local step = PlanStep(unit, name, plot:GetX(), plot:GetY(), spot)
				if step then return step end
			end
		end
		return PlanStep(unit, name, spot.x, spot.y, spot) or Swap(unit, spot)
	end
	if name == "retreat" then
		local x, y = unit:GetX(), unit:GetY()
		if Map.GetPlot(x, y):GetOwner() == Me() and not InDanger(x, y) then return nil end   -- resting heals, walking does not
		return PlanStep(unit, name, spot.x, spot.y) or PlanStepBack(unit)
	end
	-- At the rally point everybody closes up to the middle, or the first ones would block the last.
	return PlanStep(unit, name, spot.x, spot.y) or Swap(unit, spot)
end

-- The ram cannot defend itself: during a war it only stops on plots where one of our units stands.
-- The ram shares a plot with a soldier near enemies, and walks by itself where there are none.
function PlanRam(unit)
	local target = FindTarget()
	local rally = target and FindRally(Players[Me()], target)
	if not rally then return nil end
	local spot = m_assault and target or rally
	if m_assault and Distance(unit, target) <= 1 then return nil end
	local escorts, rams, enemies = {}, {}, {}
	for _, u in Players[Me()]:GetUnits():Members() do
		local index = Map.GetPlot(u:GetX(), u:GetY()):GetIndex()
		if IsArmy(u) then escorts[index] = true elseif u:GetID() ~= unit:GetID() then rams[index] = true end
	end
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and AtWarWith(p:GetID()) then
			for _, u in p:GetUnits():Members() do
				if (UnitInfo(u).Combat or 0) > 0 and PlayersVisibility[Me()]:IsVisible(u:GetX(), u:GetY()) then enemies[#enemies + 1] = u end
			end
		end
	end
	local function safe(plot)
		if escorts[plot:GetIndex()] then return true end
		local x, y = plot:GetX(), plot:GetY()
		if Stalled() then      -- v30: it waited for a soldier on its very plot, and stood still for ten turns
			local around = 0
			for dir = 0, 5 do
				local near = Map.GetAdjacentPlot(x, y, dir)
				if near and escorts[near:GetIndex()] then around = around + 1 end
			end
			for _, e in ipairs(enemies) do
				if Map.GetPlotDistance(x, y, e:GetX(), e:GetY()) <= RAM_SAFE then around = 0 end
			end
			if around >= RAM_ESCORT then return not plot:IsWater() end
		end
		if AtWarWith(target.player) and Map.GetPlotDistance(x, y, target.x, target.y) <= RALLY_DISTANCE then return false end
		for _, e in ipairs(enemies) do
			if Map.GetPlotDistance(x, y, e:GetX(), e:GetY()) <= THREAT_DISTANCE then return false end
		end
		return not plot:IsWater()
	end
	local field = Field(spot.x, spot.y)
	local at = Map.GetPlot(unit:GetX(), unit:GetY())
	-- Never backwards, except to get out of danger.
	local best, bestDistance = nil, safe(at) and field[at:GetIndex()] or 1e9
	for _, index in pairs(UnitManager.GetReachableMovement(unit) or {}) do
		local plot = Map.GetPlotByIndex(index)
		local d = plot and index ~= at:GetIndex() and not rams[index] and field[index]
		if d and d < bestDistance and not (plot:GetX() == target.x and plot:GetY() == target.y) and safe(plot) then
			best, bestDistance = plot, d
		end
	end
	if best then return PlanMove(unit, "escort", best:GetX(), best:GetY()) end
end

-- Units in front move first, so the ones behind find the road free.
function MarchOrder(player)
	local list = {}
	for _, unit in player:GetUnits():Members() do
		if IsArmy(unit) then
			local spot = Destination(unit)
			local at = Map.GetPlot(unit:GetX(), unit:GetY()):GetIndex()
			-- The wounded leave first: their plot is what the others are waiting for.
			list[#list + 1] = { unit = unit, d = (unit:GetDamage() >= HURT or m_healing[unit:GetID()]) and -1 or spot and Field(spot.x, spot.y)[at] or 1e9 }
		end
	end
	table.sort(list, function(a, b)
		if a.d ~= b.d then return a.d < b.d end
		return a.unit:GetID() < b.unit:GetID()
	end)
	return list
end

-- Better weapons for the units we have, as soon as the game allows it (gold, resource, own territory).
function DoUpgrades(player)
	local units = {}
	for _, unit in player:GetUnits():Members() do units[#units + 1] = unit end
	table.sort(units, function(a, b)        -- the most experienced gets the gold
		local x, y = Reserve(a), Reserve(b)
		if x ~= y then return x > y end
		return a:GetID() < b:GetID()
	end)
	for _, unit in ipairs(units) do
		if IsArmy(unit) and UnitManager.CanStartCommand(unit, UnitCommandTypes.UPGRADE, false, true) then
			local key = "upgrade" .. unit:GetID()
			if not m_asked[key] then       -- once per turn
				m_asked[key] = { n = 1, at = m_clock, done = true }
				UnitManager.RequestCommand(unit, UnitCommandTypes.UPGRADE)
				Log("upgrade", { id = unit:GetID(), from = UnitInfo(unit).UnitType, gold = player:GetTreasury():GetGoldBalance() })
				return true
			end
		end
	end
	return false
end

-- Next to an enemy city that its next blow would take?
function CanTake(unit)
	if IsRanged(unit) then return false end
	for _, t in ipairs(TargetsInReach(unit, 1)) do
		local see = t.city and Preview(unit, t.x, t.y, false)
		if see and see.kills then return true end
	end
	return false
end

function PromotionName(index)
	local row = Try("promotion", function() return GameInfo.UnitPromotions and GameInfo.UnitPromotions[index] end)
	return row and row.UnitPromotionType or ""
end

function BestPromotion(list)
	for _, name in ipairs(PROMOTION_PRIORITY) do
		for _, index in ipairs(list) do if PromotionName(index) == name then return index end end
	end
	return list[1]
end

function DoPromotions(player)
	for _, unit in player:GetUnits():Members() do
		if IsArmy(unit) then
			local ok, results = UnitManager.CanStartCommand(unit, UnitCommandTypes.PROMOTE, true, true)
			local list = ok and results and results[UnitCommandResults.PROMOTIONS]
			-- Promoting heals 50 but costs the turn: with the enemy close, keep it until it is needed.
			if list and #list > 0 and unit:GetDamage() < PROMOTE_AT and InDanger(unit:GetX(), unit:GetY()) then list = nil end
			-- Nor while it can walk into a fallen city.
			if list and #list > 0 and Try("can_take", function() return CanTake(unit) end) then list = nil end
			if list and #list > 0 then
				local may = MayAsk("promote" .. unit:GetID())
				if may then
					local p = {}
					local pick = BestPromotion(list)
					p[UnitCommandTypes.PARAM_PROMOTION_TYPE] = pick
					UnitManager.RequestCommand(unit, UnitCommandTypes.PROMOTE, p)
					Log("promote", { id = unit:GetID(), promotion = pick, item = PromotionName(pick) })
					return true
				end
			elseif m_asked["promote" .. unit:GetID()] then
				m_asked["promote" .. unit:GetID()].done = true
			end
		end
	end
	return false
end

------------------------------------------------------------------ unit orders
-- Decide one order without giving it: { name, op, params }, or nil.
function IsBuilder(unit)
	local info = UnitInfo(unit)
	return (info.BuildCharges or 0) > 0 and (info.Combat or 0) == 0
end

-- A visible enemy unit that could catch a builder there?
function InDanger(x, y)
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and AtWarWith(p:GetID()) then
			for _, u in p:GetUnits():Members() do
				if (UnitInfo(u).Combat or 0) > 0 and PlayersVisibility[Me()]:IsVisible(u:GetX(), u:GetY())
					and Map.GetPlotDistance(x, y, u:GetX(), u:GetY()) <= THREAT_DISTANCE then return true end
			end
		end
	end
	return false
end

-- Worth of improving a plot of ours, nil if there is nothing to build.
function PlotValue(plot)
	local x, y = plot:GetX(), plot:GetY()
	if plot:GetOwner() ~= Me() or plot:IsWater() or plot:IsImpassable() or (plot:GetImprovementType() ~= -1 and not plot:IsImprovementPillaged())
		or plot:GetDistrictType() ~= -1 or (m_noBuild[x .. "," .. y] or 0) > Turn() then return nil end
	local near = false
	for _, city in Players[Me()]:GetCities():Members() do
		if city:GetX() == x and city:GetY() == y then return nil end
		if Map.GetPlotDistance(city:GetX(), city:GetY(), x, y) <= 3 then near = true end
	end
	if not near then return nil end
	if plot:GetImprovementType() ~= -1 then return PLOT_VALUE.repair end      -- pillaged or wrecked: mending costs no charge
	local resource = plot:GetResourceType() ~= -1 and GameInfo.Resources[plot:GetResourceType()]
	-- Only what the player can see: iron is hidden until it is researched.
	if resource and Try("resource_visible", function() return Players[Me()]:GetResources():IsResourceVisible(resource.Hash) end) then
		return resource.ResourceClassType == "RESOURCECLASS_STRATEGIC" and PLOT_VALUE.strategic or PLOT_VALUE.resource
	end
	return plot:IsHills() and PLOT_VALUE.hills or PLOT_VALUE.flat
end

function PlanBuild(unit)
	local x, y = unit:GetX(), unit:GetY()
	local here = Map.GetPlot(x, y)
	local p = { [UnitOperationTypes.PARAM_X] = x, [UnitOperationTypes.PARAM_Y] = y }
	if PlotValue(here) and here:GetImprovementType() ~= -1 then
		local op, try = Operation("UNITOPERATION_REPAIR"), "repair" .. unit:GetID() .. ":" .. x .. "," .. y .. ":" .. Turn()
		if op and m_lastBuild ~= try and CanOrder(unit, op) then
			m_lastBuild = try
			return { name = "repair", op = op }
		end
		if IsFresh(unit) then m_noBuild[x .. "," .. y] = Turn() + NO_BUILD_TURNS end
		return nil
	end
	if PlotValue(here) then
		local can, results = UnitManager.CanStartOperation(unit, UnitOperationTypes.BUILD_IMPROVEMENT, nil, p, true)
		local list = can and results and results[UnitOperationResults.IMPROVEMENTS]
		if list and #list > 0 then
			-- The list also holds what is greyed out in the game, such as a plantation before irrigation.
			local best = results[UnitOperationResults.BEST_IMPROVEMENT]
			local function allowed(index)
				p[UnitOperationTypes.PARAM_IMPROVEMENT_TYPE] = index
				return (UnitManager.CanStartOperation(unit, UnitOperationTypes.BUILD_IMPROVEMENT, nil, p, true))
			end
			local pick = best and best ~= -1 and allowed(best) and best or nil
			for _, index in ipairs(list) do if not pick and allowed(index) then pick = index end end
			local try = unit:GetID() .. ":" .. x .. "," .. y .. ":" .. Turn()
			if not pick or m_lastBuild == try then
				m_noBuild[x .. "," .. y] = Turn() + NO_BUILD_TURNS
				return nil
			end
			m_lastBuild = try
			local row = GameInfo.Improvements[pick]
			p[UnitOperationTypes.PARAM_IMPROVEMENT_TYPE] = row.Hash
			return { name = "improve", op = UnitOperationTypes.BUILD_IMPROVEMENT, params = p, goal = row.ImprovementType }
		end
	end
end

function PlanBuilder(unit)
	local x, y = unit:GetX(), unit:GetY()
	local build = PlanBuild(unit)
	local bestScore = build and PlotValue(Map.GetPlot(x, y))
	-- Standing on the goal with nothing on offer (woods, missing technology): try elsewhere.
	if not build and IsFresh(unit) then m_noBuild[x .. "," .. y] = Turn() + NO_BUILD_TURNS end
	local field, mine = Field(x, y), OccupiedPlots()
	local best
	for index, steps in pairs(field) do
		local plot = Map.GetPlotByIndex(index)
		local value = steps > 0 and PlotValue(plot)
		if value and not mine[plot:GetX() .. "," .. plot:GetY()] and not InDanger(plot:GetX(), plot:GetY()) then
			local score = value - 2 * steps
			if not bestScore or score > bestScore or (best and score == bestScore and index < best:GetIndex()) then best, bestScore = plot, score end
		end
	end
	local step = best and PlanStep(unit, "build_move", best:GetX(), best:GetY())
	if step or build then return step or build end
	if best then return nil end    -- somebody is in the way: wait
	local home = HomePlot()    -- nothing to do, or captured abroad: go where it is safe
	if home and Distance(unit, { x = home:GetX(), y = home:GetY() }) > 1 then
		return PlanStep(unit, "build_move", home:GetX(), home:GetY())
	end
end

-- Buy or build one only if there is something for it to do.
function WantsBuilder(player)
	local cities, builders = 0, 0
	local row = GameInfo.Units["UNIT_BUILDER"]
	if not row then return false end
	for _, city in player:GetCities():Members() do
		cities = cities + 1
		if city:GetBuildQueue():GetCurrentProductionTypeHash() == row.Hash then builders = builders + 1 end
	end
	for _, unit in player:GetUnits():Members() do if IsBuilder(unit) then builders = builders + 1 end end
	if builders >= math.ceil(cities / CITIES_PER_BUILDER) then return false end
	-- Fields nobody works are wasted: v33 made nine builders for five small cities.
	local people = Try("people", function()
		local n = 0
		for _, city in player:GetCities():Members() do n = n + city:GetPopulation() end
		return n
	end)
	local fields, work, urgent = 0, false, false
	for i = 0, Map.GetPlotCount() - 1 do
		local plot = Map.GetPlotByIndex(i)
		if plot:GetOwner() == Me() then
			local value = PlotValue(plot)
			if value then
				work = true
				if value >= PLOT_VALUE.resource then urgent = true end
			elseif plot:GetImprovementType() ~= -1 then fields = fields + 1 end
		end
	end
	return urgent or work and (not people or fields <= people)
end

function TradeOperation()
	if m_tradeOp == nil then
		m_tradeOp = false
		for row in GameInfo.UnitOperations() do
			local name = row.OperationType or row.T or ""
			if name:find("PLUNDER") and name:find("TRADE") then m_tradeOp = row.Hash end
		end
		Log("trade_operation", { found = m_tradeOp and true or false })
	end
	return m_tradeOp
end

-- Enemy traders carry gold: stand on one and plunder the route.
function PlanRob(unit)
	local op = not IsRanged(unit) and unit:GetDamage() < HURT and not m_healing[unit:GetID()] and TradeOperation()
	if not op then return nil end
	if CanOrder(unit, op) then return { name = "plunder", op = op, score = TRADER } end
	if unit:GetMovesRemaining() < 2 then return nil end        -- arriving without movement left is no use: it travels on
	local reach, guarded, traders = {}, {}, {}
	for _, id in pairs(UnitManager.GetReachableMovement(unit) or {}) do reach[id] = true end
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() then
			for _, u in p:GetUnits():Members() do
				local at = { x = u:GetX(), y = u:GetY() }
				if (UnitInfo(u).Combat or 0) > 0 then guarded[at.x .. "," .. at.y] = true
				elseif UnitInfo(u).MakeTradeRoute and AtWarWith(p:GetID()) and PlayersVisibility[Me()]:IsVisible(at.x, at.y)
					and Distance(unit, at) == 1 then traders[#traders + 1] = at end
			end
		end
	end
	local mine = OccupiedPlots()
	for _, at in ipairs(traders) do
		local key = at.x .. "," .. at.y
		if not guarded[key] and not mine[key] and not m_badPlots[key] and reach[Map.GetPlot(at.x, at.y):GetIndex()]
			and Survives(unit, at.x, at.y, 100 - unit:GetDamage()) then
			local plan = PlanMove(unit, "rob", at.x, at.y)
			if plan then plan.score = TRADER return plan end
		end
	end
end

-- Builders and settlers of an enemy change sides when a soldier walks onto them.
function PlanCapture(unit)
	if IsRanged(unit) or unit:GetDamage() >= HURT or m_healing[unit:GetID()] then return nil end
	local reach, guarded = {}, {}
	for _, id in pairs(UnitManager.GetReachableMovement(unit) or {}) do reach[id] = true end
	local list = {}
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and AtWarWith(p:GetID()) then
			for _, city in p:GetCities():Members() do guarded[city:GetX() .. "," .. city:GetY()] = true end
			for _, u in p:GetUnits():Members() do
				local x, y, info = u:GetX(), u:GetY(), UnitInfo(u)
				if (info.Combat or 0) > 0 then guarded[x .. "," .. y] = true
				elseif ((info.BuildCharges or 0) > 0 or info.FoundCity) and PlayersVisibility[Me()]:IsVisible(x, y)
					and (reach[Map.GetPlot(x, y):GetIndex()] or Distance(unit, { x = x, y = y }) <= 1) then
					list[#list + 1] = { x = x, y = y }
				end
			end
		end
	end
	for _, at in ipairs(list) do
		if not guarded[at.x .. "," .. at.y] and not m_badPlots[at.x .. "," .. at.y] then
			local p = { [UnitOperationTypes.PARAM_X] = at.x, [UnitOperationTypes.PARAM_Y] = at.y,
				[UnitOperationTypes.PARAM_MODIFIERS] = UnitOperationMoveModifiers.ATTACK }
			if Survives(unit, at.x, at.y, 100 - unit:GetDamage()) and CanOrder(unit, UnitOperationTypes.MOVE_TO, p) then
				return { name = "capture", op = UnitOperationTypes.MOVE_TO, params = p, x = at.x, y = at.y }
			end
		end
	end
end

function PlanUnit(unit, tries)
	local info = UnitInfo(unit)
	if tries < MAX_ORDERS_PER_UNIT - 1 then
		if info.FoundCity then
			-- Only the first city stands where the settler does; the others used to be founded on the first plot allowed.
			local site = CountCities(Players[Me()]) > 0 and FindCitySite(unit) or nil
			local here = not site or site:GetX() == unit:GetX() and site:GetY() == unit:GetY()
			if here and CanOrder(unit, UnitOperationTypes.FOUND_CITY) and StaysLoyal(unit:GetX(), unit:GetY()) then
				return { name = "found_city", op = UnitOperationTypes.FOUND_CITY }
			end
			if here then site = nil end
			local home = HomePlot()
			local plan
			if site then plan = PlanMove(unit, "move", site:GetX(), site:GetY())
			elseif home then plan = PlanStep(unit, "move", home:GetX(), home:GetY()) end   -- captured far away: bring it home
			if plan then return plan end
		elseif IsBuilder(unit) then
			local plan = Try("plan_builder", function() return PlanBuilder(unit) end)
			if plan then return plan end
		elseif info.MakeTradeRoute then
			local plan = Try("plan_trade", function() return PlanTrade(unit, tries) end)
			if plan then return plan end
		elseif IsGreat(unit) then
			local plan = Try("plan_great", function() return PlanGreat(unit) end)
			if plan then return plan end
		elseif IsRam(unit) then
			local plan = Try("plan_ram", function() return PlanRam(unit) end)
			if plan then return plan end
		elseif (info.Combat or 0) > 0 then
			local plan = Try("plan_heretic", function() return PlanHeretic(unit) end)
				or IsArmy(unit) and (PlanAction(unit) or PlanCampaign(unit)) or nil
			if not plan and (not IsArmy(unit) or Explores(unit)) then plan = PlanExplore(unit) end
			plan = plan or Try("make_room", function() return PlanMakeRoom(unit) end)
			if plan then return plan end
			if CanOrder(unit, UnitOperationTypes.FORTIFY) then
				return { name = "fortify", op = UnitOperationTypes.FORTIFY }
			end
		end
	end
	local aside = Try("make_room", function() return PlanMakeRoom(unit) end)
	if aside then return aside end
	if tries >= MAX_ORDERS_PER_UNIT - 1 and CanOrder(unit, UnitOperationTypes.FORTIFY) then
		return { name = "fortify", op = UnitOperationTypes.FORTIFY }
	end
	local skip = Operation("UNITOPERATION_SKIP_TURN") or UnitOperationTypes.SKIP_TURN
	return skip and { name = "skip", op = skip } or nil
end

function GiveOrder(unit, plan)
	m_resting = {}
	if plan.x then
		m_pendingMove = { id = unit:GetID(), x = unit:GetX(), y = unit:GetY(), at = m_clock,
			target = plan.x .. "," .. plan.y,
			attack = plan.name == "attack", moves = unit:GetMovesRemaining() }
	end
	if plan.command then UnitManager.RequestCommand(unit, plan.command)
	elseif plan.params then UnitManager.RequestOperation(unit, plan.op, plan.params)
	else UnitManager.RequestOperation(unit, plan.op) end
end

function DoUnits(player)
	if m_pendingMove then
		local move = m_pendingMove
		local moved = player:GetUnits():FindID(move.id)
		if move.attack then
			-- An attack leaves the unit in place but uses up movement (or loses the unit).
			local struck = m_attacked[move.id] or not moved or moved:GetMovesRemaining() ~= move.moves
				or moved:GetX() ~= move.x or moved:GetY() ~= move.y
			if not struck and m_clock - move.at < ATTACK_SECONDS then return true end
			if not struck then m_failedAttacks[move.id .. ">" .. move.target] = true end
			if struck then Confirm("attack") else Log("attack_failed", { id = move.id, target = move.target }) end
		elseif moved and moved:GetX() == move.x and moved:GetY() == move.y then
			if m_clock - move.at < RETRY_SECONDS then return true end
			m_badPlots[move.target] = true
			Log("move_failed", { id = move.id, target = move.target })
		elseif moved then
			Confirm("move")
		end
		m_pendingMove = nil
	end
	-- Fortified and travelling units are not "ready" to the game, but still belong to the army:
	-- first everything worth hitting, then everybody who should be elsewhere.
	local unit, plan
	local army = MarchOrder(player)
	-- A city about to fall: arrows before swords. Only a soldier can walk into the city, so the last blow has to be theirs.
	local strikers = {}
	for _, ranged in ipairs({ true, false }) do
		for _, entry in ipairs(army) do if IsRanged(entry.unit) == ranged then strikers[#strikers + 1] = entry end end
	end
	for _, decide in ipairs({ PlanAction, PlanCampaign, PlanEvade }) do
		for _, entry in ipairs(decide == PlanAction and m_finish and strikers or army) do
			local u = entry.unit
			if not plan and u:GetMovesRemaining() > 0
				and (m_unitOrders[u:GetID()] or 0) < MAX_ORDERS_PER_UNIT - 1 then
				plan = decide(u)
				if plan then unit = u end
			end
		end
	end
	-- Explorers too: one that fortified for want of movement is never "ready" again by itself.
	if not plan then
		for _, u in player:GetUnits():Members() do
			local id = u:GetID()
			if not plan and not m_resting[id] and u:GetMovesRemaining() > 0 and (UnitInfo(u).Combat or 0) > 0
				and not IsRam(u) and (not IsArmy(u) or Explores(u)) and (m_unitOrders[id] or 0) < MAX_ORDERS_PER_UNIT - 1 then
				plan = Try("plan_explore", function() return PlanExplore(u) end)
				if plan then unit = u else m_resting[id] = true end
			end
		end
	end
	unit = unit or player:GetUnits():GetFirstReadyUnit()
	if unit and (m_unitOrders[unit:GetID()] or 0) >= MAX_ORDERS_PER_UNIT then
		-- That one takes no orders: do not let it keep the others waiting.
		for _, u in player:GetUnits():Members() do
			if u:IsReadyToMove() and (m_unitOrders[u:GetID()] or 0) < MAX_ORDERS_PER_UNIT then unit = u break end
		end
	end
	if not unit then return false end
	local id = unit:GetID()
	local tries = m_unitOrders[id] or 0
	if tries >= MAX_ORDERS_PER_UNIT then return false end
	m_unitOrders[id] = tries + 1
	plan = plan or PlanUnit(unit, tries)
	Log("unit", { id = id, type = UnitInfo(unit).UnitType, order = plan and plan.name or "none", goal = plan and plan.goal,
		to = plan and plan.x and (plan.x .. "," .. plan.y) or "",
		x = unit:GetX(), y = unit:GetY(), hp = 100 - unit:GetDamage(), city = plan and plan.city, score = plan and plan.score,
		target_damage = plan and plan.see and plan.see.hurt, target_health = plan and plan.see and plan.see.health })
	if plan then GiveOrder(unit, plan) end
	return true
end

------------------------------------------------------------------ end of turn
function BlockingName()
	local block = NotificationManager.GetFirstEndTurnBlocking(Me())
	if not block or block == EndTurnBlockingTypes.NO_ENDTURN_BLOCKING then return nil end
	for name, value in pairs(EndTurnBlockingTypes) do
		if value == block then return name end
	end
	return tostring(block)
end

-- The names an object of the game offers, for the log: what is missing can be put right without guessing.
function IsGreat(unit) return (UnitInfo(unit).UnitType or ""):find("^UNIT_GREAT_") ~= nil end

-- Everybody who can be had for points, at once. Generals and admirals too: +5 strength for those around them.
function DoRecruit(player)
	local asked = m_asked.recruit or { n = 0, at = -1000, done = true, who = {} }
	m_asked.recruit = asked
	if m_clock - asked.at < RETRY_SECONDS then return false end      -- the last one may still be on the way
	asked.at = m_clock
	local people = Game.GetGreatPeople()
	LogApi("GreatPeople", people)
	for _, entry in ipairs(people:GetTimeline()) do
		if entry.Individual and (asked.who[entry.Individual] or 0) < 2 and people:CanRecruitPerson(Me(), entry.Individual) then
			asked.who[entry.Individual] = (asked.who[entry.Individual] or 0) + 1
			local row = GameInfo.GreatPersonIndividuals[entry.Individual]
			local p = { [PlayerOperations.PARAM_GREAT_PERSON_INDIVIDUAL_TYPE] = entry.Individual }
			UI.RequestPlayerOperation(Me(), PlayerOperations.RECRUIT_GREAT_PERSON, p)
			Log("recruit", { who = row and row.GreatPersonIndividualType or entry.Individual, class = row and row.GreatPersonClassType })
			return true
		end
	end
	return false
end

function PlanGreat(unit)
	if UnitInfo(unit).UnitType == "UNIT_GREAT_GENERAL" then return PlanRam(unit) end      -- goes along with the army
	local row = GameInfo.UnitCommands["UNITCOMMAND_ACTIVATE_GREAT_PERSON"]
	if row and UnitManager.CanStartCommand(unit, row.Hash, false, true) then return { name = "great", command = row.Hash } end
	local person = unit:GetGreatPerson()
	LogApi("GreatPerson", person)
	local best, bestDistance
	for _, index in pairs(person and person:GetActivationHighlightPlots() or {}) do
		local plot = Map.GetPlotByIndex(index)
		local d = plot and Distance(unit, { x = plot:GetX(), y = plot:GetY() })
		if d and d > 0 and (not best or d < bestDistance) then best, bestDistance = plot, d end
	end
	return best and PlanStep(unit, "great_move", best:GetX(), best:GetY()) or nil
end

function LogApi(name, object, pattern)
	if m_apiLogged[name] then return end
	m_apiLogged[name] = true
	local names, seen = {}, {}
	local function add(t)
		if type(t) ~= "table" then return end
		for k in pairs(t) do
			if type(k) == "string" and not seen[k] and (not pattern or k:find(pattern)) then seen[k] = true; names[#names + 1] = k end
		end
	end
	pcall(add, object)
	pcall(function() add(getmetatable(object).__index) end)
	table.sort(names)
	for i = 1, #names, 40 do Log("api", { of = name, names = table.concat(names, " ", i, math.min(i + 39, #names)) }) end
	if #names == 0 then Log("api", { of = name, names = "" }) end
end

function LogApis()
	local player = Players[Me()]
	for name, get in pairs({
		PlayerOperations = function() return PlayerOperations, "COMMEM" end, Congress = function() return PlayerOperations, "CONGRESS" end,
		Operations = function() return UnitOperationTypes, "TRADE" end, Swap = function() return UnitOperationTypes, "SWAP" end, Trade = function() return player:GetTrade() end,
		Influence = function() return player:GetInfluence() end, Eras = function() return Game.GetEras() end,
		Culture = function() return player:GetCulture(), "Gover" end, Destroy = function() return CityDestroyDirectives end,
		Diplomacy = function() return DiplomacyManager end, Recruit = function() return PlayerOperations, "GREAT" end,
		CityOperations = function() return CityOperationTypes end, Commands = function() return UnitCommandTypes, "GREAT" end, Heretic = function() return UnitCommandTypes, "HERETIC" end,
		CityReligion = function() for _, city in player:GetCities():Members() do return city:GetReligion() end end, Religion = function() return player:GetReligion() end,
		Plot = function() return Map.GetPlotByIndex(0) end, WorldCongress = function() return Game.GetWorldCongress() end }) do
		local ok, object, pattern = pcall(get)
		if ok then LogApi(name, object, pattern) end
	end
end

-- Envoys go where they are closest to making us suzerain, then to the nearest; never to a city we are after.
function PlanEnvoy(player)
	local influence, best, bestScore = player:GetInfluence(), nil, nil
	for _, p in ipairs(PlayerManager.GetAlive()) do
		local id = p:GetID()
		if id ~= Me() and not p:IsMajor() and influence:CanGiveTokensToPlayer(id) and not (m_target and m_targetOwner == id) then
			local sent = Try("envoys_sent", function() return p:GetInfluence():GetTokensReceived(Me()) end) or 0
			local distance = 99
			for _, city in p:GetCities():Members() do
				local home = NearestOwnCity({ GetX = function() return city:GetX() end, GetY = function() return city:GetY() end })
				if home then distance = math.min(distance, Map.GetPlotDistance(home.x, home.y, city:GetX(), city:GetY())) end
			end
			local score = 3 * math.min(sent, 3) - distance - (Suzerain(p) == Me() and 20 or 0)
				-- One the enemy has won over fights us: Venice v23 besieged two of our cities until envoys turned it.
				+ (Suzerain(p) >= 0 and Suzerain(p) ~= Me() and AtWarWith(Suzerain(p)) and 15 or 0)
			if not best or score > bestScore then best, bestScore = id, score end
		end
	end
	return best
end

-- Decisions that hold up the end of the turn. Each gets a few tries; after that the player is asked.
DECISIONS = {
	ENDTURN_BLOCKING_GIVE_INFLUENCE_TOKEN = function(player)
		local id = PlanEnvoy(player)
		if not id then return nil end
		local p = {}
		p[PlayerOperations.PARAM_PLAYER_ONE] = id
		-- Several to give: each one that lands earns new tries.
		local left = player:GetInfluence():GetTokensToGive()
		local ask = m_asked.decide_ENDTURN_BLOCKING_GIVE_INFLUENCE_TOKEN
		if ask and ask.left and left < ask.left then ask.n = 1 end
		if ask then ask.left = left end
		UI.RequestPlayerOperation(Me(), PlayerOperations.GIVE_INFLUENCE_TOKEN, p)
		return id
	end,
	ENDTURN_BLOCKING_COMMEMORATION_AVAILABLE = function(_, try)
		local choices = {}
		for i, index in ipairs(Game.GetEras():GetPlayerCommemorateChoices(Me())) do
			local row, rank = GameInfo.CommemorationTypes[index], 99
			for j, name in ipairs(DEDICATION_PRIORITY) do if row and row.CommemorationType == name then rank = j end end
			choices[#choices + 1] = { index = index, row = row, rank = 100 * rank + i }
		end
		table.sort(choices, function(x, y) return x.rank < y.rank end)
		-- Each choice by index, then by hash; a heroic age wants more than one.
		local best = choices[(math.ceil(try / 2) - 1) % math.max(#choices, 1) + 1]
		if not best then return nil end
		local p = {}
		p[PlayerOperations.PARAM_COMMEMORATION_TYPE] = try % 2 == 1 and best.index or best.row and best.row.Hash or best.index
		UI.RequestPlayerOperation(Me(), PlayerOperations.COMMEMORATE, p)
		return best.row and best.row.CommemorationType or best.index
	end,
	-- The government has been chosen (or is fine as it is): tell the game so.
	ENDTURN_BLOCKING_CONSIDER_GOVERNMENT_CHANGE = function(player)
		player:GetCulture():SetGovernmentChangeConsidered(true)
		return "considered"
	end,
	ENDTURN_BLOCKING_WORLD_CONGRESS_SESSION = function()
		UI.RequestPlayerOperation(Me(), PlayerOperations.WORLD_CONGRESS_SUBMIT_TURN, {})
		return "submit"
	end,
}

-- A leader wants to talk, on our turn or theirs: end it without agreeing to anything.
function DoLeaders()
	local open = false
	for _, name in ipairs({ "DiplomacyActionView", "DiplomacyDealView" }) do
		local ok, shown = pcall(function() return not ContextPtr:LookUpControl("/InGame/" .. name):IsHidden() end)
		open = open or (ok and shown)
	end
	if not open then m_leaderSince, m_leaderTries = nil, 0 return false end
	m_leaderSince = m_leaderSince or m_clock
	if m_clock - m_leaderSince < SCREEN_SECONDS or m_leaderTries >= MAX_ATTEMPTS then return false end
	m_leaderSince, m_leaderTries = m_clock, m_leaderTries + 1
	for _, p in ipairs(PlayerManager.GetAliveMajors and PlayerManager.GetAliveMajors() or PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() then
			local session = DiplomacyManager.FindOpenSessionID(Me(), p:GetID())
			if session and session >= 0 then
				-- Some talks only end once answered.
				if m_leaderTries % 2 == 0 then DiplomacyManager.AddResponse(session, Me(), "NEGATIVE") end
				DiplomacyManager.CloseSession(session)
				Log("leader", { player = p:GetID(), try = m_leaderTries })
			end
		end
	end
	return true
end

function DoEndTurn()
	if m_endTurnAt and m_clock - m_endTurnAt < END_TURN_RETRY_SECONDS then return end
	local block = Try("blocking", BlockingName)
	if block == "ENDTURN_BLOCKING_CONSIDER_RAZE_CITY" and MayAsk("keep_city") then
		Try("keep_city", function()
			local city = Players[Me()]:GetCities():GetNextCapturedCity()
			local p, raze = {}, nil
			-- A city that would soon break away costs us the army that has to take it back.
			if m_asked.keep_city.n <= 2 and not StaysLoyal(city:GetX(), city:GetY()) then
				raze = CityDestroyDirectives and CityDestroyDirectives.RAZE
				p[UnitOperationTypes.PARAM_FLAGS] = raze
				if raze and not CityManager.CanStartCommand(city, CityCommandTypes.DESTROY, p) then raze = nil end
			end
			p[UnitOperationTypes.PARAM_FLAGS] = raze or 2   -- "keep", as in the game's RazeCity.lua
			CityManager.RequestCommand(city, CityCommandTypes.DESTROY, p)
			Log("keep_city", { city = city:GetID(), raze = raze ~= nil })
		end)
	elseif m_asked.keep_city and block ~= "ENDTURN_BLOCKING_CONSIDER_RAZE_CITY" then
		m_asked.keep_city.done = true
	end
	if block == "ENDTURN_BLOCKING_GOVERNOR_IDLE" then
		if m_asked.place_governor then m_asked.place_governor.done = nil end
		Try("place_governor", function() PlaceGovernor(Players[Me()]) end)
	elseif m_asked.place_governor then
		m_asked.place_governor.done = true
	end
	for key, a in pairs(m_asked) do
		if key:find("^decide_") and key ~= "decide_" .. tostring(block) then a.done = true end
	end
	if block and DECISIONS[block] then
		local may, ask = MayAsk("decide_" .. block)
		if may then
			local did = Try(block, function() return DECISIONS[block](Players[Me()], ask.n) end)
			Log("decide", { on = block, try = ask.n, item = did or "none" })
		end
	end
	if block then
		if block ~= m_lastBlock then Log("blocked", { by = block }) end
		m_lastBlock = block
		if Waiting() then return end   -- an order is still being retried
		-- A unit that accepts no order (path blocked by somebody) must not hold up the game:
		-- end the turn the way Shift+Enter does.
		if m_clock - m_turnStart < END_TURN_RETRY_SECONDS then return end
		if block == "ENDTURN_BLOCKING_UNITS" and (m_forced or 0) < MAX_ATTEMPTS then
			m_forced = (m_forced or 0) + 1
			m_endTurnAt = m_clock
			local unit = Players[Me()]:GetUnits():GetFirstReadyUnit()
			Log("force_end_turn", { try = m_forced, id = unit and unit:GetID(), x = unit and unit:GetX(),
				y = unit and unit:GetY(), moves = unit and unit:GetMovesRemaining() })
			UI.RequestAction(ActionTypes.ACTION_ENDTURN, { REASON = "UserForced" })
			return
		end
		SetStatus("T" .. Turn() .. "  직접 처리 필요: " .. (BLOCK_TEXT[block] or block)
			.. (block == "ENDTURN_BLOCKING_GIVE_INFLUENCE_TOKEN" and Envoys() or ""))
		return
	end
	m_lastBlock = nil
	if UI.CanEndTurn() then
		m_endTurnAt = m_clock
		Log("end_turn", { seconds = m_clock - m_turnStart })
		UI.RequestAction(ActionTypes.ACTION_ENDTURN)
	end
end

------------------------------------------------------------------ advice
function Name(row) return Locale.Lookup(row.Name) end

function Advice(player)
	local lines = {}
	local function add(kind, text) lines[#lines + 1] = kind .. ": " .. text end
	Try("advise_research", function()
		if player:GetTechs():GetResearchingTech() == -1 then
			local row = PlanResearch(player)
			if row then add("연구", Name(row)) end
		end
	end)
	Try("advise_civic", function()
		if player:GetCulture():GetProgressingCivic() == -1 then
			local row = PlanCivic(player)
			if row then add("제도", Name(row)) end
		end
	end)
	Try("advise_government", function()
		local row = PlanGovernment(player)
		if row then add("정부", Name(row)) end
	end)
	Try("advise_policy", function()
		for _, row in pairs(PlanPolicies(player) or {}) do add("정책", Name(row)) end
	end)
	Try("advise_pantheon", function()
		local row = PlanPantheon(player)
		if row then add("종교관", Name(row)) end
	end)
	Try("advise_governor", function()
		local row = PlanGovernor(player)
		if row then add("총독", Name(row)) end
	end)
	Try("advise_purchase", function()
		local plan = PlanPurchase(player)
		if plan then add("금으로 구매", Name(plan.row)) end
	end)
	Try("advise_production", function()
		for _, city in player:GetCities():Members() do
			local queue = city:GetBuildQueue()
			if queue:GetCurrentProductionTypeHash() == 0 then
				local row = PlanProduction(player, queue, city)
				if row then add(Locale.Lookup(city:GetName()), Name(row)) end
			end
		end
	end)
	Try("advise_war", function()
		local target = PlanWar(player)
		if target then
			add("전쟁 선포", Locale.Lookup(PlayerConfigurations[target.player]:GetCivilizationShortDescription()))
		end
	end)
	Try("advise_unit", function()
		local unit = player:GetUnits():GetFirstReadyUnit()
		local plan = unit and PlanUnit(unit, 0)
		if plan then
			local where = ""
			if plan.x then where = " -> (" .. plan.x .. ", " .. plan.y .. ")" end
			add(Name(UnitInfo(unit)), TEXT[plan.name] .. where)
		end
	end)
	if #lines == 0 then lines[1] = "지금 추천할 결정이 없습니다" end
	return lines
end

function Advise()
	local player = Players[Me()]
	if not player or not player:IsTurnActive() then return end
	Confirm("tick")
	Try("phase", function() UpdatePhase(player) end)
	local lines = Advice(player)
	local key = table.concat(lines, " | ")
	if key == m_lastAdvice then return end
	m_lastAdvice = key
	SetStatus(table.concat(lines, "[NEWLINE]"))
	Confirm("advise")
	Log("advice", { text = key })
end

------------------------------------------------------------------ main loop
function OpenPlayerScreen()
	for _, name in ipairs(PLAYER_SCREENS) do
		local open = Try("screen_" .. name, function()
			local screen = ContextPtr:LookUpControl("/InGame/" .. name)
			return screen and not screen:IsHidden()
		end)
		if open then return name end
	end
end

-- At the start of a turn everybody can move. Greece v22, turn 31: a new era began, the movement came back
-- late, and the bot ended the turn with the whole army standing in front of a city without a garrison.
function MovesPending()
	if m_clock - m_turnStart >= LATE_MOVES then return false end
	for _, unit in Players[Me()]:GetUnits():Members() do
		if IsArmy(unit) and unit:GetMovesRemaining() <= 0 then
			if not m_late then m_late = true; Log("moves_late", { id = unit:GetID() }) end
			return true
		end
	end
	return false
end

function Tick()
	local player = Players[Me()]
	if m_over or not player then return end
	if Try("leaders", DoLeaders) then return end
	if not player:IsTurnActive() then return end
	-- Units get their movement back a moment after the turn begins; ending it before wastes the turn.
	if m_clock - m_turnStart < SETTLE_SECONDS then return end
	if not m_moved and Try("moves", MovesPending) then return end
	m_moved = true
	-- The next turn can look active before it has begun; orders given then would be forgotten.
	if m_endTurnAt and m_clock - m_endTurnAt < END_TURN_RETRY_SECONDS then return end
	Confirm("tick")
	if OpenPlayerScreen() then
		SetStatus("T" .. Turn() .. "  화면이 열려 있어 기다리는 중")
		return
	end
	if CountCities(player) > 0 then Confirm("found_city") end
	SetStatus("T" .. Turn() .. "  진행 중" .. (m_outlook and "[NEWLINE]" .. m_outlook or ""))
	-- One order per tick; each step is isolated so one API failure cannot stop the rest.
	if Try("research", function() return DoResearch(player) end) then return end
	if Try("civic", function() return DoCivic(player) end) then return end
	if Try("government", function() return DoGovernment(player) end) then return end
	if Try("policy", function() return DoPolicies(player) end) then return end
	if Try("pantheon", function() return DoPantheon(player) end) then return end
	if Try("governor_promotion", function() return DoGovernorPromotion(player) end) then return end
	if m_asked.governor_promotion then m_asked.governor_promotion.done = true end
	if Try("governor", function() return DoGovernor(player) end) then return end
	if not m_asked.place_governor and Try("place_governor", function() return PlaceGovernor(player) end) then
		m_asked.place_governor.done = true
		return
	end
	if Try("upgrade", function() return DoUpgrades(player) end) then return end
	if Try("purchase", function() return DoPurchase(player) end) then return end
	if Try("production", function() return DoProduction(player) end) then return end
	if Try("recruit", function() return DoRecruit(player) end) then return end
	if Try("promotions", function() return DoPromotions(player) end) then return end
	Try("phase", function() UpdatePhase(player) end)
	m_foundAt = nil
	if Try("war", function() return DoWar(player) end) then return end
	Try("siege_log", function() LogSiege(player) end)
	if Try("units", function() return DoUnits(player) end) then return end
	Try("end_turn", DoEndTurn)
end

function OnUpdate(dt)
	m_clock = m_clock + dt
	if m_mode == OFF then return end
	-- Outside the turn check: some popups hold up the turn change itself.
	m_sincePopup = m_sincePopup + dt
	if m_mode == AUTO and m_sincePopup >= POPUP_SECONDS then
		m_sincePopup = 0
		Try("popups", function() LuaEvents.SpeedrunBot_ClosePopups() end)
	end
	m_sinceTick = m_sinceTick + dt
	if m_sinceTick < (m_mode == AUTO and TICK_SECONDS or ADVISE_SECONDS) then return end
	m_sinceTick = 0
	if m_mode == AUTO then Try("tick", Tick) else Try("advise", Advise) end
end

function LogState()
	local player = Players[Me()]
	local units = 0
	for _ in player:GetUnits():Members() do units = units + 1 end
	Log("turn", {
		cities = CountCities(player), units = units, growing = IsGrowing(), army = CountArmy(player),
		science = player:GetTechs():GetScienceYield(),
		culture = player:GetCulture():GetCultureYield(),
		gold = player:GetTreasury():GetGoldBalance(), income = Income(player),
	})
end

-- Damage that no fight explains: floods, fires, eruptions.
function LogHurt()
	local now = {}
	for _, unit in Players[Me()]:GetUnits():Members() do
		local id, damage = unit:GetID(), unit:GetDamage()
		local lost = m_health[id] and damage - m_health[id] or 0
		if lost >= 10 then
			Log("hurt", { id = id, x = unit:GetX(), y = unit:GetY(), lost = lost, hp = 100 - damage,
				feature = FeatureName(Map.GetPlot(unit:GetX(), unit:GetY())) })
		end
		now[id] = damage
	end
	m_health = now
end

function Suzerain(p)
	local ok, id = pcall(function() return p:GetInfluence():GetSuzerain() end)
	return ok and id or -1
end

function LogSuzerains()
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and not p:IsMajor() then
			local now = Suzerain(p)
			if now ~= (m_suzerains[p:GetID()] or -1) then Log("suzerain", { minor = p:GetID(), suzerain = now, war = AtWarWith(p:GetID()) }) end
			m_suzerains[p:GetID()] = now
		end
	end
end

-- The city-state that would hurt most as an ally of the enemy: the nearest one that is not ours.
function EnvoyAdvice()
	local best, bestDistance
	for _, p in ipairs(PlayerManager.GetAlive()) do
		if p:GetID() ~= Me() and not p:IsMajor() and Suzerain(p) ~= Me() then
			for _, city in p:GetCities():Members() do
				local t = PlayersVisibility[Me()]:IsRevealed(city:GetX(), city:GetY()) and AsTarget(p, city:GetX(), city:GetY(), city)
				if t and t.distance <= MINOR_DISTANCE and (not best or t.distance < bestDistance) then best, bestDistance = city, t.distance end
			end
		end
	end
	return best and Locale.Lookup(best:GetName())
end

function Envoys()
	local name = Try("envoy_advice", EnvoyAdvice)
	return name and ("[NEWLINE]추천: " .. name .. " (적의 동맹이 되면 뒤에서 공격받습니다)") or ""
end

function OnTurnBegin()
	Try("hurt", LogHurt)
	Try("suzerains", LogSuzerains)
	if m_endTurnAt then Confirm("end_turn") end
	m_endTurnAt, m_lastBlock = nil, nil
	m_turnStart, m_moved, m_late = m_clock, false, false
	m_unitOrders, m_asked, m_badPlots, m_attacked = {}, {}, {}, {}
	m_swapped = {}
	m_sites.value, m_sites.key = {}, nil
	m_fields, m_failedAttacks, m_foundAt, m_resting = {}, {}, nil, {}
	m_pendingMove, m_problem, m_forced = nil, nil, nil
	Try("state", LogState)
end

function LogStart()
	Try("apis", LogApis)
	local cfg = PlayerConfigurations[Me()]
	Log("start", {
		civ = cfg:GetCivilizationTypeName(), leader = cfg:GetLeaderTypeName(),
		difficulty = GameInfo.Difficulties[cfg:GetHandicapTypeID()].DifficultyType,
		speed = GameInfo.GameSpeeds[GameConfiguration.GetGameSpeedType()].GameSpeedType,
		tuner = Options.GetAppOption("Debug", "EnableTuner"),
	})
end

function SetMode(mode)
	local wasOff = m_mode == OFF
	m_mode = mode
	m_lastAdvice = nil
	m_over = false
	Try("ui_button", function() Controls.ToggleButton:SetText("BOT: " .. m_mode) end)
	SetStatus(m_mode == OFF and "꺼짐" or "시작")
	if wasOff and m_mode ~= OFF then
		Try("start_info", LogStart)
		Try("state", LogState)
	end
	Log("mode", { mode = m_mode })
end

function Subscribe(name, handler)
	Try("event_" .. name, function()
		Events[name].Add(function(...)
			local args, n = { ... }, select("#", ...)
			Try("on_" .. name, function() handler(unpack(args, 1, n)) end)
		end)
	end)
end

function Initialize()
	Log("loaded", { version = VERSION })
	ContextPtr:SetHide(false)
	ContextPtr:SetUpdate(OnUpdate)
	Controls.ToggleButton:RegisterCallback(Mouse.eLClick, function()
		SetMode(m_mode == ADVISE and AUTO or ADVISE)
	end)
	Controls.ToggleButton:RegisterCallback(Mouse.eRClick, function() SetMode(OFF) end)
	Subscribe("LocalPlayerTurnBegin", OnTurnBegin)
	Subscribe("TeamVictory", function(team, victory)
		local mine = Try("team", function() return Players[Me()]:GetTeam() end)
		Log("victory", { team = team, victory = victory, won = (team == mine) })
		m_over = true
		SetStatus((team == mine and "승리! T" or "패배 T") .. Turn())
	end)
	-- What the player does by hand, as material for tuning the bot.
	Subscribe("UnitMoveComplete", function(who, unitID, x, y)
		if who == Me() and m_mode ~= AUTO then Log("player_move", { id = unitID, x = x, y = y }) end
	end)
	Subscribe("Combat", function(r)
		local a, d = r[CombatResultParameters.ATTACKER], r[CombatResultParameters.DEFENDER]
		local from, to = a[CombatResultParameters.ID], d[CombatResultParameters.ID]
		if from.player == Me() then m_attacked[from.id] = true end
		if from.player == Me() or to.player == Me() then
			m_lastFight = Turn()
			local id, side = from.player == Me() and from.id or to.id, from.player == Me() and a or d
			if m_health[id] then m_health[id] = m_health[id] + (side[CombatResultParameters.DAMAGE_TO] or 0) end
			Log("combat", { attacker = from.player, unit = from.id, defender = to.player, target = to.id, mode = m_mode,
				taken = a[CombatResultParameters.DAMAGE_TO], dealt = d[CombatResultParameters.DAMAGE_TO] })
		end
	end)
	Subscribe("PlayerDefeat", function(who) Log("defeat", { player = who, me = (who == Me()) }) end)
end

Initialize()
