-- Minimal stand-in for the parts of Civ VI's UI-context API the bot calls.
-- It checks the bot's logic, NOT that the real game behaves the same way.
LOG, REQUESTS, LABEL = {}, {}, {}
W = { turn = 1, active = true, tech = -1, civic = -1, techs = {}, block = nil, breakResearch = false,
	slots = {}, gov = 0, govOpen = false, pantheon = false, titles = 0, cost = 35, changed = false, policyForm = 1, policyCalls = 0, canBuy = false, idle = false, buildDrops = 0, stuck = false }
print = function(s) LOG[#LOG + 1] = s end
local function rows(list, key)
	local t = {}
	for i, r in ipairs(list) do r.Index = i - 1; r.Hash = 1000 + i; r.Name = r[key]; t[r[key]] = r; t[i - 1] = r end
	return setmetatable(t, { __call = function() local i = 0; return function() i = i + 1; return list[i] end end })
end
GameInfo = {
	Technologies = rows({ { TechnologyType = "TECH_POTTERY", c = 10 }, { TechnologyType = "TECH_MINING", c = 20 } }, "TechnologyType"),
	Civics = rows({ { CivicType = "CIVIC_CODE_OF_LAWS", c = 5 } }, "CivicType"),
	Units = rows({ { UnitType = "UNIT_SETTLER", FoundCity = true, FormationClass = "FORMATION_CLASS_CIVILIAN", Combat = 0 },
		{ UnitType = "UNIT_WARRIOR", FormationClass = "FORMATION_CLASS_LAND_COMBAT", Combat = 20 } }, "UnitType"),
	Buildings = rows({ { BuildingType = "BUILDING_MONUMENT" } }, "BuildingType"),
	Policies = rows({ { PolicyType = "POLICY_DISCIPLINE", GovernmentSlotType = "SLOT_MILITARY" },
		{ PolicyType = "POLICY_GOD_KING", GovernmentSlotType = "SLOT_ECONOMIC" },
		{ PolicyType = "POLICY_URBAN_PLANNING", GovernmentSlotType = "SLOT_ECONOMIC" } }, "PolicyType"),
	GovernmentSlots = { [0] = { GovernmentSlotType = "SLOT_MILITARY" }, [1] = { GovernmentSlotType = "SLOT_ECONOMIC" } },
	Governments = rows({ { GovernmentType = "GOVERNMENT_CHIEFDOM" }, { GovernmentType = "GOVERNMENT_OLIGARCHY" } }, "GovernmentType"),
	Governors = rows({ { GovernorType = "GOVERNOR_THE_RESOURCE_MANAGER" } }, "GovernorType"),
	Yields = { YIELD_GOLD = { Index = 2 } },
	Beliefs = rows({ { BeliefType = "BELIEF_GOD_OF_THE_FORGE", BeliefClassType = "BELIEF_CLASS_PANTHEON" } }, "BeliefType"),
	Difficulties = { [7] = { DifficultyType = "DIFFICULTY_DEITY" } },
	GameSpeeds = { [1] = { GameSpeedType = "GAMESPEED_ONLINE" } },
}
Locale = { Lookup = function(s) return s end }
PlayerOperations = { PARAM_TECH_TYPE = 1, PARAM_CIVIC_TYPE = 2, PARAM_INSERT_MODE = 3, VALUE_EXCLUSIVE = 4, PARAM_BELIEF_TYPE = 6, PARAM_GOVERNOR_TYPE = 7, APPOINT_GOVERNOR = "governor", ASSIGN_GOVERNOR = "assign", PARAM_PLAYER_ONE = 8, PARAM_CITY_DEST = 9, FOUND_PANTHEON = "pantheon", RESEARCH = "research", PROGRESS_CIVIC = "civic" }
CityOperationTypes = { PARAM_UNIT_TYPE = 1, PARAM_BUILDING_TYPE = 2, PARAM_INSERT_MODE = 3, PARAM_MILITARY_FORMATION_TYPE = 5, VALUE_EXCLUSIVE = 4, BUILD = "build" }
CityCommandTypes = { PARAM_UNIT_TYPE = 1, PARAM_MILITARY_FORMATION_TYPE = 2, PARAM_YIELD_TYPE = 3, PURCHASE = "buy" }
POPUPS_CLOSED = 0
LuaEvents = { SpeedrunBot_ClosePopups = function() POPUPS_CLOSED = POPUPS_CLOSED + 1 end }
MilitaryFormationTypes = { STANDARD_MILITARY_FORMATION = 0 }
UnitOperationTypes = { PARAM_X = "x", PARAM_Y = "y", FOUND_CITY = "found", MOVE_TO = "move", FORTIFY = "fortify", SKIP_TURN = "skip" }
EndTurnBlockingTypes = { NO_ENDTURN_BLOCKING = 0, ENDTURN_BLOCKING_PANTHEON = 9, ENDTURN_BLOCKING_GOVERNOR_IDLE = 10 }
ActionTypes = { ACTION_ENDTURN = "end" }
Mouse = { eLClick = 1, eRClick = 2 }
local handlers = {}
Events = setmetatable({}, { __index = function(_, n) return { Add = function(f) handlers[n] = f end } end })
function Fire(n, ...) handlers[n](...) end

CITIES, UNITS = {}, {}
local function members(list) return { Members = function() return ipairs(list) end,
	FindID = function(_, id) for _, u in ipairs(list) do if u.id == id then return u end end end,
	GetFirstReadyUnit = function() for _, u in ipairs(list) do if u.ready then return u end end end } end
function AddUnit(id, kind, x, y)
	local u = { id = id, x = x, y = y, ready = true }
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
	function c:GetAssignedGovernor() return nil end
	function c:GetName() return "CITY" .. self.id end
	function c:GetBuildQueue() return { GetCurrentProductionTypeHash = function() return c.prod end, CanProduce = function() return true end } end
	CITIES[#CITIES + 1] = c
end
local function dist(a, b, c, d) return math.max(math.abs(a - c), math.abs(b - d)) end
local P = {}
function P:IsTurnActive() return W.active end
function P:GetID() return 0 end
function P:GetTeam() return 0 end
function P:GetCities() return members(CITIES) end
function P:GetUnits() return members(UNITS) end
function P:GetTreasury() return { GetGoldBalance = function() return 10 end } end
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
	GetGovernor = function() return { GetAssignedCity = function() return nil end } end } end
function P:GetReligion() return { CanCreatePantheon = function() return W.pantheon end } end
Players = { [0] = P }
PlayerManager = { GetAlive = function() return { P } end }
PlayersVisibility = { [0] = { IsRevealed = function(_, x) return x < 12 end } }
PlayerConfigurations = { [0] = { GetCivilizationTypeName = function() return "CIVILIZATION_ROME" end,
	GetLeaderTypeName = function() return "LEADER_TRAJAN" end, GetHandicapTypeID = function() return 7 end } }
GameConfiguration = { GetGameSpeedType = function() return 1 end }
Options = { GetAppOption = function() return 0 end }
Game = { GetReligion = function() return { IsInSomePantheon = function() return false end } end, GetLocalPlayer = function() return 0 end, GetCurrentGameTurn = function() return W.turn end }
Map = { GetPlotCount = function() return 400 end, GetPlotDistance = dist, GetPlotByIndex = function(i)
	return { GetX = function() return i % 20 end, GetY = function() return math.floor(i / 20) end, IsWater = function() return false end,
		IsImpassable = function() return false end, GetOwner = function() return -1 end, IsFreshWater = function() return false end } end }
UI = {
	RequestPlayerOperation = function(_, op, p) REQUESTS[#REQUESTS + 1] = op
		if op == "research" then W.tech = p[1] - 1001 elseif op == "assign" then if p[9] == 1 then W.idle, W.block = false, nil end elseif op == "governor" then if p[7] == 0 then W.titles = W.titles - 1 end elseif op == "pantheon" then W.pantheon = false else W.civic = p[2] - 1001 end end,
	CanEndTurn = function() return true end,
	RequestAction = function(a) REQUESTS[#REQUESTS + 1] = a
		W.turn = W.turn + 1
		for _, u in ipairs(UNITS) do u.ready = true end
		Fire("LocalPlayerTurnBegin") end,
}
CityManager = { CanStartCommand = function() return W.canBuy end,
	RequestCommand = function() REQUESTS[#REQUESTS + 1] = "buy"; W.canBuy = false; AddUnit(3, "UNIT_SETTLER", 6, 6) end, RequestOperation = function(c, _, p) REQUESTS[#REQUESTS + 1] = "build"
	if W.buildDrops > 0 then W.buildDrops = W.buildDrops - 1 else c.prod = p[1] or p[2] end end }
UnitManager = {
	CanStartOperation = function(u, op)
		if op ~= "found" then return true end
		for _, c in ipairs(CITIES) do if dist(c:GetX(), c:GetY(), u.x, u.y) < 4 then return false end end
		return true end,
	RequestOperation = function(u, op, p) REQUESTS[#REQUESTS + 1] = op
		if op == "found" then addCity(u.x, u.y); for i, v in ipairs(UNITS) do if v == u then table.remove(UNITS, i) break end end
		elseif op == "move" then if not W.stuck then u.x, u.y = p.x, p.y; u.ready = u.id == 3 end
		else u.ready = false end end,
}
NotificationManager = { GetFirstEndTurnBlocking = function() return W.block or 0 end }
Controls = {}
for _, n in ipairs({ "StatusLabel", "CapsLabel", "ToggleButton" }) do
	Controls[n] = { SetText = function(_, s) LABEL[n] = s end, RegisterCallback = function(_, b, f) if b == 1 then Click = f else RightClick = f end end }
end
OPEN = {}
ContextPtr = { LookUpControl = function(_, path) return { IsHidden = function() return not OPEN[path] end } end, SetHide = function() end, SetUpdate = function(_, f) Update = f end }
function Run(seconds) for _ = 1, seconds * 10 do Update(0.1) end end
