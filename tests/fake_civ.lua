-- Minimal stand-in for the parts of Civ VI's UI-context API the bot calls.
-- It checks the bot's logic, NOT that the real game behaves the same way.
LOG, REQUESTS, LABEL = {}, {}, {}
CLOCK = 0
W = { turn = 1, active = true, tech = -1, civic = -1, techs = {}, block = nil, breakResearch = false,
	slots = {}, gov = 0, govOpen = false, pantheon = false, titles = 0, cost = 35, changed = false, policyForm = 1, policyCalls = 0, canBuy = false, war = false, warForm = 1, warCalls = 0, cityHP = 100, lossy = false, idle = false, buildDrops = 0, stuck = false }
print = function(s) LOG[#LOG + 1] = s end
local function rows(list, key)
	local t = {}
	for i, r in ipairs(list) do r.Index = i - 1; r.Hash = 1000 + i; r.Name = r[key]; t[r[key]] = r; t[i - 1] = r end
	return setmetatable(t, { __call = function() local i = 0; return function() i = i + 1; return list[i] end end })
end
GameInfo = {
	Technologies = rows({ { TechnologyType = "TECH_POTTERY", c = 10 }, { TechnologyType = "TECH_MINING", c = 20 },
		{ TechnologyType = "TECH_MASONRY", c = 30 }, { TechnologyType = "TECH_THE_WHEEL", c = 90 } }, "TechnologyType"),
	Civics = rows({ { CivicType = "CIVIC_CODE_OF_LAWS", c = 5 } }, "CivicType"),
	Units = rows({ { UnitType = "UNIT_SETTLER", FoundCity = true, FormationClass = "FORMATION_CLASS_CIVILIAN", Combat = 0 },
		{ UnitType = "UNIT_WARRIOR", FormationClass = "FORMATION_CLASS_LAND_COMBAT", Combat = 20, Cost = 40 },
		{ UnitType = "UNIT_SCOUT", FormationClass = "FORMATION_CLASS_LAND_COMBAT", Combat = 10, Cost = 30 },
		{ UnitType = "UNIT_SPEARMAN", FormationClass = "FORMATION_CLASS_LAND_COMBAT", Combat = 25, Cost = 65 },
		{ UnitType = "UNIT_BATTERING_RAM", FormationClass = "FORMATION_CLASS_SUPPORT", Combat = 0, Cost = 65 },
		{ UnitType = "UNIT_TRADER", MakeTradeRoute = true, FormationClass = "FORMATION_CLASS_CIVILIAN", Combat = 0 },
		{ UnitType = "UNIT_BUILDER", FormationClass = "FORMATION_CLASS_CIVILIAN", Combat = 0, BuildCharges = 3, Cost = 50 },
		{ UnitType = "UNIT_ARCHER", FormationClass = "FORMATION_CLASS_LAND_COMBAT", Combat = 15, RangedCombat = 25, Range = 2, Cost = 60,
			PromotionClass = "PROMOTION_CLASS_RANGED" } }, "UnitType"),
	Features = rows({ { F = "a", FeatureType = "FEATURE_FLOODPLAINS_GRASSLAND" }, { F = "b", FeatureType = "FEATURE_BURNING_FOREST" } }, "F"),
	Resources = rows({ { R = "RESOURCE_IRON", ResourceClassType = "RESOURCECLASS_STRATEGIC" } }, "R"),
	CivilizationTraits = rows({ { CivilizationType = "CIVILIZATION_ROME", TraitType = "TRAIT_ROME" } }, "CivilizationType"),
	LeaderTraits = rows({ { LeaderType = "LEADER_TRAJAN", TraitType = "TRAIT_TRAJAN" } }, "LeaderType"),
	UnitOperations = rows({ { T = "UNITOPERATION_PILLAGE" }, { T = "UNITOPERATION_PLUNDER_TRADE_ROUTE" }, { T = "UNITOPERATION_SKIP_TURN" }, { T = "UNITOPERATION_REPAIR" } }, "T"),
	Improvements = rows({ { T = "IMPROVEMENT_FARM", PlunderType = "PLUNDER_HEAL", PlunderAmount = 50 },
		{ T = "IMPROVEMENT_MINE", PlunderType = "PLUNDER_SCIENCE", PlunderAmount = 25 } }, "T"),
	Buildings = rows({ { BuildingType = "BUILDING_MONUMENT" } }, "BuildingType"),
	Policies = rows({ { PolicyType = "POLICY_DISCIPLINE", GovernmentSlotType = "SLOT_MILITARY" },
		{ PolicyType = "POLICY_GOD_KING", GovernmentSlotType = "SLOT_ECONOMIC" },
		{ PolicyType = "POLICY_URBAN_PLANNING", GovernmentSlotType = "SLOT_ECONOMIC" } }, "PolicyType"),
	GovernmentSlots = { [0] = { GovernmentSlotType = "SLOT_MILITARY" }, [1] = { GovernmentSlotType = "SLOT_ECONOMIC" } },
	Governments = rows({ { GovernmentType = "GOVERNMENT_CHIEFDOM" }, { GovernmentType = "GOVERNMENT_OLIGARCHY" } }, "GovernmentType"),
	Governors = rows({ { GovernorType = "GOVERNOR_THE_RESOURCE_MANAGER" } }, "GovernorType"),
	GreatPersonIndividuals = rows({ { GreatPersonIndividualType = "GREAT_PERSON_INDIVIDUAL_SUN_TZU", GreatPersonClassType = "GREAT_PERSON_CLASS_GENERAL" } }, "GreatPersonIndividualType"),
	Yields = { YIELD_GOLD = { Index = 2 } },
	Beliefs = rows({ { BeliefType = "BELIEF_GOD_OF_THE_FORGE", BeliefClassType = "BELIEF_CLASS_PANTHEON" } }, "BeliefType"),
	Difficulties = { [7] = { DifficultyType = "DIFFICULTY_DEITY" } },
	GameSpeeds = { [1] = { GameSpeedType = "GAMESPEED_ONLINE" } },
}
Locale = { Lookup = function(s) return s end }
PlayerOperations = { RECRUIT_GREAT_PERSON = "recruit", PARAM_GREAT_PERSON_INDIVIDUAL_TYPE = 77, PARAM_TECH_TYPE = 1, PARAM_CIVIC_TYPE = 2, PARAM_INSERT_MODE = 3, VALUE_EXCLUSIVE = 4, PARAM_BELIEF_TYPE = 6, PARAM_GOVERNOR_TYPE = 7, APPOINT_GOVERNOR = "governor", ASSIGN_GOVERNOR = "assign", PARAM_PLAYER_ONE = 8, PARAM_PLAYER_TWO = 10, DIPLOMACY_DECLARE_WAR = "war", PARAM_CITY_DEST = 9, FOUND_PANTHEON = "pantheon", RESEARCH = "research", PROGRESS_CIVIC = "civic" }
CityOperationTypes = { PARAM_UNIT_TYPE = 1, PARAM_BUILDING_TYPE = 2, PARAM_INSERT_MODE = 3, PARAM_MILITARY_FORMATION_TYPE = 5, VALUE_EXCLUSIVE = 4, BUILD = "build" }
CityCommandTypes = { PARAM_UNIT_TYPE = 1, PARAM_MILITARY_FORMATION_TYPE = 2, PARAM_YIELD_TYPE = 3, PURCHASE = "buy", DESTROY = "destroy" }
POPUPS_CLOSED = 0
LuaEvents = { SpeedrunBot_ClosePopups = function() POPUPS_CLOSED = POPUPS_CLOSED + 1 end }
UnitOperationMoveModifiers = { ATTACK = 16, MOVE_IGNORE_UNEXPLORED_DESTINATION = 64 }
CombatTypes = { RANGED = 1, BOMBARD = 2 }
CombatResultParameters = { ATTACKER = 1, DEFENDER = 2, DAMAGE_TO = 3, FINAL_DAMAGE_TO = 4, MAX_HIT_POINTS = 5, ID = 6, DEFENSE_DAMAGE_TO = 7 }
UnitCommandTypes = { PROMOTE = "promote", UPGRADE = "upgrade", PARAM_PROMOTION_TYPE = 1 }
UnitOperationResults = { IMPROVEMENTS = 1, BEST_IMPROVEMENT = 2 }
UnitCommandResults = { PROMOTIONS = 1 }
MilitaryFormationTypes = { STANDARD_MILITARY_FORMATION = 0 }
UnitOperationTypes = { PARAM_X = "x", PARAM_Y = "y", PARAM_MODIFIERS = "mod", PARAM_FLAGS = "flags", RANGE_ATTACK = "range", BUILD_IMPROVEMENT = "improve", PARAM_IMPROVEMENT_TYPE = "imp", FOUND_CITY = "found", MOVE_TO = "move", SWAP_UNITS = "swap", FORTIFY = "fortify", SKIP_TURN = "skip" }
EndTurnBlockingTypes = { NO_ENDTURN_BLOCKING = 0, ENDTURN_BLOCKING_PANTHEON = 9, ENDTURN_BLOCKING_UNITS = 11, ENDTURN_BLOCKING_GOVERNOR_IDLE = 10, ENDTURN_BLOCKING_CONSIDER_RAZE_CITY = 12 }
ActionTypes = { ACTION_ENDTURN = "end" }
Mouse = { eLClick = 1, eRClick = 2 }
local handlers = {}
Events = setmetatable({}, { __index = function(_, n) return { Add = function(f) handlers[n] = f end } end })
function Fire(n, ...) handlers[n](...) end

CITIES, UNITS = {}, {}
local function members(list) return { GetNextCapturedCity = function() return list[#list] end, Members = function() return ipairs(list) end,
	FindID = function(_, id) for _, u in ipairs(list) do if u.id == id then return u end end end,
	GetFirstReadyUnit = function() for _, u in ipairs(list) do if u.ready and u:GetMovesRemaining() > 0 then return u end end end } end
-- Two fighting units on one plot: the game accepts neither fortify nor skip.
function Stacked(u)
	for _, o in ipairs(UNITS) do
		if o ~= u and o.x == u.x and o.y == u.y and o:GetUnitType() == "UNIT_WARRIOR" and u:GetUnitType() == "UNIT_WARRIOR" then return true end
	end
end
function AddUnit(id, kind, x, y)
	local u = { id = id, x = x, y = y, ready = true, moves = 2, damage = 0 }
	function u:GetMovesRemaining() return CLOCK < (W.lagUntil or 0) and 0 or self.moves end
	function u:GetDamage() return self.damage end
	function u:GetExperience() return { GetLevel = function() return self.level or 1 end } end
	function u:GetComponentID() return self end
	function u:GetMaxMoves() return 2 end
	function u:IsReadyToMove() return self.ready and self:GetMovesRemaining() > 0 end
	function u:GetID() return self.id end
	function u:GetX() return self.x end
	function u:GetY() return self.y end
	function u:GetUnitType() return kind end
	UNITS[#UNITS + 1] = u
end
local function addCity(x, y)
	local c = { id = #CITIES + 1, prod = 0 }
	function c:GetID() return self.id end
	function c:GetX() return x end
	function c:GetY() return y end
	function c:GetAssignedGovernor() return W.governed and W.governed[self.id] or nil end
	function c:GetCulturalIdentity() return { GetLoyalty = function() return W.loyalty and W.loyalty[c.id] or 100 end,
		GetLoyaltyPerTurn = function() return W.loyalty and W.loyalty[c.id] and -5 or 0 end } end
	function c:GetReligion() return { GetMajorityReligion = function() return -1 end } end
	function c:GetPopulation() return c.people or 3 end
	function c:GetName() return "CITY" .. self.id end
	function c:GetBuildQueue() return { GetCurrentProductionTypeHash = function() return c.prod end, CanProduce = function() return true end } end
	CITIES[#CITIES + 1] = c
end
-- Hex distance for the six directions in DIRS below.
local function dist(a, b, c, d)
	local dx, dy = a - c, b - d
	if dx * dy >= 0 then return math.max(math.abs(dx), math.abs(dy)) end
	return math.abs(dx) + math.abs(dy)
end
local P = {}
function P:IsTurnActive() return W.active end
function P:GetID() return 0 end
function P:GetTeam() return 0 end
function P:GetCities() return members(CITIES) end
function P:GetUnits() return members(UNITS) end
function P:GetResources() return { IsResourceVisible = function() return not W.hidden end } end
function P:GetTreasury() return { GetGoldBalance = function() return 10 end, GetGoldYield = function() return 14 end, GetTotalMaintenance = function() return 4 end } end
function P:GetTechs()
	if W.breakResearch then error("no such API") end
	return { GetResearchingTech = function() return W.tech end, HasTech = function() return false end,
		CanResearch = function() return true end, GetScienceYield = function() return 2.5 end,
		GetResearchCost = function(_, i) return GameInfo.Technologies[i].c end } end
function P:GetCulture() return { GetProgressingCivic = function() return W.civic end, HasCivic = function() return false end,
	CanProgress = function() return true end, GetCultureCost = function() return 5 end, GetCultureYield = function() return 1 end,
	GetNumPolicySlots = function() return W.slots[0] and 2 or 0 end, GetSlotPolicy = function(_, i) return W.slots[i] end,
	GetSlotType = function(_, i) return i end, IsPolicyUnlocked = function() return true end, IsPolicyObsolete = function() return false end,
	GetCostToUnlockPolicies = function() return W.cost end, PolicyChangeMade = function() return W.changed end,
	RequestPolicyChanges = function(_, clear, add) REQUESTS[#REQUESTS + 1] = "policy"
		W.policyCalls = W.policyCalls + 1
		if W.policyCalls < W.policyForm then return end
		for slot, id in pairs(add) do W.slots[slot] = id > 1000 and id - 1001 or id end end,
	GetCurrentGovernment = function() return W.gov end, IsGovernmentUnlocked = function() return W.govOpen end,
	RequestChangeGovernment = function(_, hash) REQUESTS[#REQUESTS + 1] = "government"; W.gov = hash - 1001 end } end
function P:GetGovernors() return { CanAppoint = function() return W.titles > 0 end, HasGovernor = function() return W.idle end,
	GetGovernor = function() return { GetAssignedCity = function() return W.governed and CITIES[1] or nil end } end } end
function P:GetReligion() return { CanCreatePantheon = function() return W.pantheon end, GetReligionTypeCreated = function() return W.ownFaith or -1 end } end
function P:IsMajor() return true end
function P:GetDiplomacy() return { IsAtWarWith = function(_, id) return id == 1 and W.war or id == 2 and W.war2 end } end
Players = { [0] = P }
ALIVE = { P }
PlayerManager = { GetAlive = function() return ALIVE end }
ENEMY_CITIES, ENEMY_UNITS = {}, {}
function AddEnemyUnit(x, y, kind, damage)
	ENEMY_UNITS[#ENEMY_UNITS + 1] = { GetDamage = function() return damage or 0 end, GetX = function() return x end, GetY = function() return y end,
		GetUnitType = function() return kind or "UNIT_WARRIOR" end, GetID = function() return 900 end }
end
function AddEnemy(x, y)
	local c = {}
	function c:GetX() return x end
	function c:GetY() return y end
	function c:IsOriginalCapital() return not W.lesser end
	function c:GetDistrictID() return 7 end
	ENEMY_CITIES[1] = c
	local e = {}
	function e:GetID() return 1 end
	function e:GetInfluence() return { GetSuzerain = function() return W.suzerain or -1 end } end
	function e:IsMajor() return not W.minor end
	function e:GetDistricts() return { FindID = function(_, id)
		if id ~= 7 then return nil end
		return { IsUnderSiege = function() return SIEGE end, GetDefenseStrength = function() return W.defence or 20 end,
			GetMaxDamage = function(_, kind) return kind == 1 and (W.walls or 0) or 200 end,
			GetDamage = function(_, kind) return kind == 1 and 0 or 100 - W.cityHP end }
	end } end
	function e:GetCities() return members(ENEMY_CITIES) end
	function e:GetReligion() return { GetReligionTypeCreated = function() return W.theirFaith or -1 end } end
	function e:GetUnits() return members(ENEMY_UNITS) end
	Players[1] = e
	ALIVE = { P, e }
end
-- A city-state, player 2, next to the enemy of AddEnemy.
function AddCityState(x, y)
	local c = { GetName = function() return "Bologna" end, GetX = function() return x end, GetY = function() return y end, IsOriginalCapital = function() return true end,
		GetDistrictID = function() return 7 end }
	Players[2] = { GetID = function() return 2 end, IsMajor = function() return false end,
		GetInfluence = function() return { GetSuzerain = function() return -1 end } end,
		GetDistricts = function() return { FindID = function() return { IsUnderSiege = function() return false end,
			GetDefenseStrength = function() return 20 end, GetDamage = function() return 0 end,
			GetMaxDamage = function(_, kind) return kind == 1 and 0 or 200 end } end } end,
		GetCities = function() return members({ c }) end, GetUnits = function() return members({}) end }
	PlayerConfigurations[2] = { GetCivilizationTypeName = function() return "CIVILIZATION_BOLOGNA" end }
	ALIVE[#ALIVE + 1] = Players[2]
end
local function declare()
	W.warCalls = W.warCalls + 1
	if W.warCalls >= W.warForm then W.war = true end
end
DiplomacyManager = { RequestSession = function() REQUESTS[#REQUESTS + 1] = "session"; declare() end }
CombatManager = { SimulateAttackInto = function(u, _, x, y)
	for _, e in ipairs(ENEMY_UNITS) do
		if W.field and e:GetX() == x and e:GetY() == y then
			return { { [3] = 20, [4] = u.damage + 20, [5] = 100 }, { [3] = 30, [4] = e:GetDamage() + 30, [5] = 100 } }
		end
	end
	return { { [3] = 20, [4] = W.lossy and 100 or u.damage + 20, [5] = 100 }, { [3] = W.wallHit and 0 or 30, [4] = 130 - W.cityHP, [5] = 100, [7] = W.wallHit } } end }
PlayersVisibility = { [0] = { IsRevealed = function(_, x) return x < 12 end, IsVisible = function() return true end } }
PlayerConfigurations = { [0] = { GetCivilizationTypeName = function() return "CIVILIZATION_ROME" end,
	GetLeaderTypeName = function() return "LEADER_TRAJAN" end, GetHandicapTypeID = function() return 7 end },
	[1] = { GetCivilizationShortDescription = function() return "NETHERLANDS" end,
		GetCivilizationTypeName = function() return W.free and "CIVILIZATION_FREE_CITIES" or "CIVILIZATION_NETHERLANDS" end } }
GameConfiguration = { GetGameSpeedType = function() return 1 end }
Options = { GetAppOption = function() return 0 end }
GREAT = {}   -- people on offer: { Individual = n, may = true }
Game = { GetGreatPeople = function() return { GetTimeline = function() return GREAT end, CanRecruitPerson = function(_, _, n)
	for _, g in ipairs(GREAT) do if g.Individual == n then return g.may end end end } end, GetReligion = function() return { IsInSomePantheon = function() return false end } end, GetLocalPlayer = function() return 0 end, GetCurrentGameTurn = function() return W.turn end }
OWNED = {}   -- "x,y" -> owner; borders of player 1 are closed in peace
PILLAGED = {}   -- "x,y" -> true: the improvement in FARMS is wrecked
FEATURES = {}   -- "x,y" -> index in GameInfo.Features
WALLS, FARMS = {}, {}   -- "x,y" -> true / improvement index
Map = { GetPlotCount = function() return 400 end, GetPlotDistance = dist, GetPlotByIndex = function(i)
	local x, y = i % 20, math.floor(i / 20)
	local key = x .. "," .. y
	return { GetX = function() return x end, GetY = function() return y end, IsWater = function() return false end,
		GetIndex = function() return i end, GetMovementCost = function() return 1 end,
		GetFeatureType = function() return FEATURES[key] or -1 end, GetDistrictType = function() return -1 end, GetResourceType = function() return IRON == key and 0 or -1 end, IsHills = function() return false end,
		GetImprovementType = function() return FARMS[key] or -1 end, IsImprovementPillaged = function() return PILLAGED[key] or false end,
		IsImpassable = function() return WALLS[key] or false end, GetOwner = function() return OWNED[key] or FARMS[key] and 1 or -1 end,
		IsFreshWater = function() return false end } end }
function Map.GetPlot(x, y) if x >= 0 and y >= 0 and x < 20 and y < 20 then return Map.GetPlotByIndex(y * 20 + x) end end
local DIRS = { [0] = { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { -1, -1 } }
function Map.GetAdjacentPlot(x, y, dir) return Map.GetPlot(x + DIRS[dir][1], y + DIRS[dir][2]) end
UI = {
	RequestPlayerOperation = function(_, op, p) REQUESTS[#REQUESTS + 1] = op
		if op == "recruit" then for _, g in ipairs(GREAT) do if g.Individual == p[77] then g.may = false end end return end
		if op == "research" then W.tech = p[1] - 1001 elseif op == "war" then if p[10] == 2 then W.war2 = true else declare() end elseif op == "assign" then W.assigned = p[9]; if p[9] == 1 then W.idle, W.block = false, nil end elseif op == "governor" then if p[7] == 0 then W.titles = W.titles - 1 end elseif op == "pantheon" then W.pantheon = false else W.civic = p[2] - 1001 end end,
	CanEndTurn = function() return true end,
	RequestAction = function(a, p) REQUESTS[#REQUESTS + 1] = a
		if W.frozen and not (p and p.REASON == "UserForced" and not W.noForce) then return end
		W.turn = W.turn + 1
		W.lagUntil = W.lag and CLOCK + W.lag
		for _, u in ipairs(UNITS) do u.ready = not u.asleep; u.moves = 2 end
		Fire("LocalPlayerTurnBegin") end,
}
DefenseTypes = { DISTRICT_GARRISON = 0, DISTRICT_OUTER = 1 }
SIEGE = false
CityManager = {
	CanStartCommand = function(_, _, p) return W.canBuy or (W.poor and p[1] == GameInfo.Units.UNIT_SCOUT.Hash) end,
	RequestCommand = function(_, op, p)
		if op == "destroy" then W.kept = p.flags; W.block = nil return end
		REQUESTS[#REQUESTS + 1] = "buy"; W.canBuy = false
		AddUnit(3, p[1] == GameInfo.Units.UNIT_SETTLER.Hash and "UNIT_SETTLER" or "UNIT_WARRIOR", 6, 6) end, RequestOperation = function(c, _, p) REQUESTS[#REQUESTS + 1] = "build"
	if W.buildDrops > 0 then W.buildDrops = W.buildDrops - 1 else c.prod = p[1] or p[2] end end }
UnitManager = {
	GetReachableMovement = function(u)
		local out = {}
		if W.rough and u.moves < 2 then return out end   -- hills and woods all around
		for dir = 0, 5 do local p = Map.GetAdjacentPlot(u.x, u.y, dir)
			if p and not p.IsImpassable() and not (OWNED[p.GetX() .. "," .. p.GetY()] == 1 and not W.war) then out[#out + 1] = p.GetIndex() end end
		return out end,
	CanStartCommand = function(u, op) if op == "upgrade" then return u.old or false end return u.promo, { { 77 } } end,
	RequestCommand = function(u, op, p) REQUESTS[#REQUESTS + 1] = op; if op == "upgrade" then u.old = false return end u.promo = false; u.got = p[1] end,
	CanStartOperation = function(u, op, _, p)
		if W.frozen then return false end
		if op == GameInfo.UnitOperations.UNITOPERATION_PLUNDER_TRADE_ROUTE.Hash then
			for _, e in ipairs(ENEMY_UNITS) do
				if e:GetUnitType() == "UNIT_TRADER" and e:GetX() == u.x and e:GetY() == u.y then return u.moves > 0 end
			end
			return false
		end
		if op == "improve" and p.imp and W.noTech then return false end
		if op == "improve" then return true, { { 0 }, 0 } end
		if op ~= "found" then return true end
		for _, c in ipairs(CITIES) do if dist(c:GetX(), c:GetY(), u.x, u.y) < 4 then return false end end
		return true end,
	RequestOperation = function(u, op, p) REQUESTS[#REQUESTS + 1] = op
		if op == "improve" then FARMS[u.x .. "," .. u.y] = 1; u.ready, u.moves = false, 0 return end
		if op == GameInfo.UnitOperations.UNITOPERATION_REPAIR.Hash then REQUESTS[#REQUESTS] = "repair"; PILLAGED[u.x .. "," .. u.y] = nil; u.ready, u.moves = false, 0 return end
		if op == "found" then addCity(u.x, u.y); for i, v in ipairs(UNITS) do if v == u then table.remove(UNITS, i) break end end
		elseif op == "move" and p.mod then
			REQUESTS[#REQUESTS] = "attack"
			if W.stuck then return end
			u.moves, u.ready, u.damage = 0, false, u.damage + 20
			W.cityHP = W.cityHP - 30
			if W.cityHP <= 0 then ENEMY_CITIES[1] = nil
				if W.minor then addCity(p.x, p.y); W.block = 12 else Fire("TeamVictory", 0, 2) end end
		elseif op == "move" then if not W.stuck then u.x, u.y, u.asleep = p.x, p.y, false; u.ready = u.id == 3 or W.rough; u.moves = u.moves - 1 end
		elseif op == GameInfo.UnitOperations.UNITOPERATION_PILLAGE.Hash then
			REQUESTS[#REQUESTS] = "pillage"
			FARMS[u.x .. "," .. u.y] = nil; u.damage = math.max(0, u.damage - 50); u.moves, u.ready = 0, false
		elseif not Stacked(u) then u.ready, u.asleep = false, op == "fortify" end end,
}
NotificationManager = { GetFirstEndTurnBlocking = function() return W.block or (W.frozen and 11) or 0 end }
Controls = {}
for _, n in ipairs({ "StatusLabel", "CapsLabel", "ToggleButton" }) do
	Controls[n] = { SetText = function(_, s) LABEL[n] = s end, RegisterCallback = function(_, b, f) if b == 1 then Click = f else RightClick = f end end }
end
OPEN = {}
ContextPtr = { LookUpControl = function(_, path) return { IsHidden = function() return not OPEN[path] end } end, SetHide = function() end, SetUpdate = function(_, f) Update = f end }
function Run(seconds) for _ = 1, seconds * 10 do CLOCK = CLOCK + 0.1; Update(0.1) end end
Players[0].GetTrade = function() return { GetNumOutgoingRoutes = function() return 0 end, GetOutgoingRouteCapacity = function() return 0 end } end
