-- A small battle for the real bot: hex map, Civ VI combat formula, an enemy that fights back.
-- Loaded after tests/fake_civ.lua, whose constants it reuses; the bot itself is not changed.
-- What the enemy does is a guess fitted to a few logged games, not the game's own AI.
local S = {}
SIM = S
local WIDTH, HEIGHT = 24, 16
local rnd = math.random
local function rows(list, key)
	local t = {}
	for i, r in ipairs(list) do r.Index = i - 1; r.Hash = 1000 + i; r.Name = r[key]; t[r[key]] = r; t[i - 1] = r end
	return setmetatable(t, { __call = function() local i = 0; return function() i = i + 1; return list[i] end end })
end
local LAND, MELEE, SPEAR = "FORMATION_CLASS_LAND_COMBAT", "PROMOTION_CLASS_MELEE", "PROMOTION_CLASS_ANTI_CAVALRY"
-- Costs are those of online speed. `turn` is when the technology is usually there.
GameInfo.Units = rows({
	{ UnitType = "UNIT_SETTLER", FoundCity = true, FormationClass = "FORMATION_CLASS_CIVILIAN", Combat = 0, Cost = 40, BaseMoves = 2, turn = 999 },
	{ UnitType = "UNIT_WARRIOR", FormationClass = LAND, Combat = 20, Cost = 20, BaseMoves = 2, PromotionClass = MELEE, turn = 1 },
	{ UnitType = "UNIT_SCOUT", FormationClass = LAND, Combat = 10, Cost = 15, BaseMoves = 3, turn = 999 },
	{ UnitType = "UNIT_BATTERING_RAM", FormationClass = "FORMATION_CLASS_SUPPORT", Combat = 0, Cost = 32, BaseMoves = 2, turn = 28 },
	{ UnitType = "UNIT_BUILDER", FormationClass = "FORMATION_CLASS_CIVILIAN", Combat = 0, BuildCharges = 3, Cost = 25, BaseMoves = 2, turn = 999 },
	{ UnitType = "UNIT_ARCHER", FormationClass = LAND, Combat = 15, RangedCombat = 25, Range = 2, Cost = 30, BaseMoves = 2, PromotionClass = "PROMOTION_CLASS_RANGED", turn = 21 },
	{ UnitType = "UNIT_SPEARMAN", FormationClass = LAND, Combat = 25, Cost = 32, BaseMoves = 2, PromotionClass = SPEAR, turn = 35 },
	{ UnitType = "UNIT_SWORDSMAN", FormationClass = LAND, Combat = 35, Cost = 45, BaseMoves = 2, PromotionClass = MELEE, turn = 50 },
	{ UnitType = "UNIT_CATAPULT", FormationClass = LAND, Combat = 25, Bombard = 35, Range = 2, Cost = 60, BaseMoves = 2, PromotionClass = "PROMOTION_CLASS_SIEGE", turn = 48 },
	{ UnitType = "UNIT_HORSEMAN", FormationClass = LAND, Combat = 36, Cost = 40, BaseMoves = 4, PromotionClass = "PROMOTION_CLASS_LIGHT_CAVALRY", turn = 999 },
	-- For the late siege (`late`): what Poland v35 marched with from turn 70 on.
	{ UnitType = "UNIT_HEAVY_CHARIOT", FormationClass = LAND, Combat = 28, Cost = 33, BaseMoves = 2, PromotionClass = "PROMOTION_CLASS_HEAVY_CAVALRY", turn = 999 },
	{ UnitType = "UNIT_CROSSBOWMAN", FormationClass = LAND, Combat = 30, RangedCombat = 40, Range = 2, Cost = 90, BaseMoves = 2, PromotionClass = "PROMOTION_CLASS_RANGED", turn = 999, late = true },
	{ UnitType = "UNIT_TREBUCHET", FormationClass = LAND, Combat = 35, Bombard = 45, Range = 2, Cost = 100, BaseMoves = 2, PromotionClass = "PROMOTION_CLASS_SIEGE", turn = 999, late = true },
	{ UnitType = "UNIT_MAN_AT_ARMS", FormationClass = LAND, Combat = 45, Cost = 80, BaseMoves = 2, PromotionClass = MELEE, turn = 999, late = true },
	{ UnitType = "UNIT_PIKEMAN", FormationClass = LAND, Combat = 45, Cost = 90, BaseMoves = 2, PromotionClass = SPEAR, turn = 999, late = true },
	{ UnitType = "UNIT_KNIGHT", FormationClass = LAND, Combat = 50, Cost = 110, BaseMoves = 4, PromotionClass = "PROMOTION_CLASS_HEAVY_CAVALRY", turn = 999 },
}, "UnitType")
for row in GameInfo.Units() do row.Shot = row.RangedCombat or row.Bombard end

-- ---------------------------------------------------------------- map (odd rows are shifted right, as in the game)
local plots = {}
local function plotAt(x, y) if x >= 0 and y >= 0 and x < WIDTH and y < HEIGHT then return plots[y * WIDTH + x] end end
local function dist(a, b, c, d)
	local q = (a - (b - b % 2) / 2) - (c - (d - d % 2) / 2)
	local r = b - d
	return math.max(math.abs(q), math.abs(r), math.abs(q + r))
end
local EVEN = { [0] = { 1, 0 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 } }
local ODD = { [0] = { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 0 }, { 0, -1 }, { 1, -1 } }
Map = { GetPlotCount = function() return WIDTH * HEIGHT end, GetPlotDistance = dist, GetPlot = plotAt,
	GetPlotByIndex = function(i) return plots[i] end,
	GetAdjacentPlot = function(x, y, dir) local p = plots[y * WIDTH + x]; return p and p.near[dir] end }
local function makeMap()
	plots = {}
	for i = 0, WIDTH * HEIGHT - 1 do
		local p = { i = i, x = i % WIDTH, y = math.floor(i / WIDTH), owner = -1, near = {}, cost = 1, bonus = 0, feature = -1, farm = -1 }
		local roll = rnd()
		if roll < S.rough then p.cost, p.bonus = 2, 3 elseif roll < S.rough + 0.05 then p.wall = true
		elseif roll < S.rough + 0.05 + 0.07 then p.feature = 0 end
		function p:GetX() return self.x end
		function p:GetY() return self.y end
		function p:GetIndex() return self.i end
		function p:IsWater() return false end
		function p:IsImpassable() return self.wall or false end
		function p:GetMovementCost() return self.cost end
		function p:GetFeatureType() return self.feature end
		function p:GetDistrictType() return -1 end
		function p:GetResourceType() return -1 end
		function p:IsHills() return self.bonus > 0 end
		function p:GetImprovementType() return self.farm end
		function p:IsImprovementPillaged() return self.pillaged or false end
		function p:GetOwner() return self.owner end
		function p:IsFreshWater() return false end
		plots[i] = p
	end
	for _, p in pairs(plots) do
		for dir, d in pairs(p.y % 2 == 0 and EVEN or ODD) do p.near[dir] = plotAt(p.x + d[1], p.y + d[2]) end
	end
end

-- ---------------------------------------------------------------- units and cities
local units, cities, nextId = { [0] = {}, [1] = {} }, {}, 1
local vis = {}
local function see() vis = {} end
local function occupant(p, support)
	for side = 0, 1 do for _, u in ipairs(units[side]) do
		if u.x == p.x and u.y == p.y and (u.info.FormationClass ~= LAND) == (support or false) then return u end
	end end
end
local methods = {}
function methods:GetID() return self.id end
function methods:GetX() return self.x end
function methods:GetY() return self.y end
function methods:GetDamage() return self.damage end
function methods:GetUnitType() return self.kind end
function methods:GetComponentID() return self end
function methods:GetMovesRemaining() return self.moves end
function methods:GetMaxMoves() return self.info.BaseMoves end
function methods:IsReadyToMove() return self.ready and self.moves > 0 end
function methods:GetExperience() return self.experience end
local meta = { __index = methods }
local function spawn(side, kind, x, y)
	local home = plotAt(x, y)
	local best, bestDistance
	for _, p in pairs(plots) do
		if not p.wall and not occupant(p, kind == "UNIT_BATTERING_RAM") and not (p.city and p.city.side ~= side) then
			local d = dist(x, y, p.x, p.y) + p.i / 1e4
			if not best or d < bestDistance then best, bestDistance = p, d end
		end
	end
	local u = setmetatable({ id = nextId, side = side, kind = kind, info = GameInfo.Units[kind], x = best.x, y = best.y, damage = 0,
		moves = GameInfo.Units[kind].BaseMoves, ready = true, xp = 0, level = 1, dug = 0, acted = true }, meta)
	u.experience = { GetLevel = function() return u.level end }
	nextId = nextId + 1
	table.insert(units[side], u)
	see()
	return u
end
local function remove(u)
	for i, v in ipairs(units[u.side]) do if v == u then table.remove(units[u.side], i) break end end
	S.lost[u.side] = S.lost[u.side] + (u.info.Combat > 0 and 1 or 0)
	see()
end

local function bestMelee(side)
	local best = 20
	for _, u in ipairs(units[side]) do if not u.info.Shot then best = math.max(best, u.info.Combat) end end
	return best
end
-- The numbers logged for Amsterdam: 13 without a garrison, 23 with a warrior inside.
local function cityStrength(c)
	local inside = occupant(plotAt(c.x, c.y))
	local s = math.max(bestMelee(c.side) - 10, inside and inside.side == c.side and inside.info.Combat or 0) + 3
	return s + (c.walls > 0 and 3 or 0) + (c.side == 1 and S.bonus + (S.fortress or 0) or 0)
end
local function strength(u, attacking)
	local s = u.info.Combat - u.damage / 10 + (u.level - 1) * 5
	if not attacking then s = s + plotAt(u.x, u.y).bonus + math.min(2, u.dug) * 3 end
	if u.side == 1 then s = s + S.bonus elseif S.turn >= S.oligarchy then s = s + 4 end
	return s
end
local function shot(u) return u.info.Shot - u.damage / 10 + (u.level - 1) * 5 + (u.side == 1 and S.bonus or 0) end
local function damage(diff, luck) return math.floor(30 * math.exp(diff / 25) * (luck and 0.8 + 0.4 * rnd() or 1) + 0.5) end

local SHOT_LOSS = 6   -- logged shots did 32 on average, the bare formula gives 41
local function hasRam(side, c)
	for _, u in ipairs(units[side]) do if u.kind == "UNIT_BATTERING_RAM" and dist(u.x, u.y, c.x, c.y) <= 1 then return true end end
end
-- What an attack would do: damage taken, to the unit or city, and to its walls.
local function clash(u, x, y, ranged, luck)
	local c = plotAt(x, y).city
	local foe = not c and occupant(plotAt(x, y))
	if c and c.side ~= u.side then
		local d = cityStrength(c)
		local hit = damage((ranged and shot(u) - (u.info.Bombard and 0 or 17) or strength(u, true)) - d, luck)
		local taken = ranged and 0 or damage(d - strength(u, true), luck)
		if c.walls > 0 then
			local onWalls = ranged and hit * (u.info.Bombard and 1 or 0.5) or hasRam(u.side, c) and hit or hit * 0.15
			return taken, math.floor(hit * (1 - c.walls / S.wallHealth) * 0.5), math.floor(math.min(c.walls, onWalls)), c
		end
		return taken, hit, 0, c
	elseif foe and foe.side ~= u.side then
		if ranged then return 0, damage(shot(u) - (u.info.Bombard and 17 or 0) - SHOT_LOSS - strength(foe), luck), 0, foe end
		return damage(strength(foe) - strength(u, true), luck), damage(strength(u, true) - strength(foe), luck), 0, foe
	end
end

local R = CombatResultParameters
CombatManager = { SimulateAttackInto = function(u, kind, x, y)
	local taken, dealt, walls, foe = clash(u, x, y, kind == CombatTypes.RANGED or kind == CombatTypes.BOMBARD)
	if not taken then return nil end
	local health = foe.health and 200 or 100
	return { [R.ATTACKER] = { [R.DAMAGE_TO] = taken, [R.FINAL_DAMAGE_TO] = u.damage + taken, [R.MAX_HIT_POINTS] = 100 },
		[R.DEFENDER] = { [R.DAMAGE_TO] = dealt, [R.DEFENSE_DAMAGE_TO] = walls, [R.FINAL_DAMAGE_TO] = (foe.health and 200 - foe.health or foe.damage) + dealt,
			[R.MAX_HIT_POINTS] = health } }
end }

local function gain(u, xp)
	u.xp = u.xp + xp
	if not u.promo and u.xp >= 15 * u.level * (u.level + 1) / 2 and u.level < 5 then u.promo = true end
	if u.promo and u.side == 1 then u.promo, u.level, u.damage = false, u.level + 1, math.max(0, u.damage - 50) end
end
local function fight(u, x, y, ranged)
	local taken, dealt, walls, foe = clash(u, x, y, ranged, true)
	if not taken then return end
	u.moves, u.ready, u.acted, u.dug = 0, false, true, 0
	local k = u.side == 0 and (foe.health and "city" or ranged and "shot" or "attack") or ranged and "shotAt" or "defend"
	local s = S.stats[k]; s[1], s[2], s[3] = s[1] + 1, s[2] + dealt, s[3] + taken
	if u.side == 1 then foe.blows = (foe.blows or 0) + 1 end
	u.damage = u.damage + taken
	if not foe.health or not ranged then gain(u, 4) end
	if foe.health then
		foe.walls = foe.walls - walls
		foe.health = foe.health - dealt
		if foe.health <= 0 then
			if ranged then foe.health = 1 elseif u.damage < 100 then S.won = foe.side == 1; S.over = true else foe.health = 1 end
		end
	else
		foe.damage = foe.damage + dealt
		gain(foe, 3)
		if foe.damage >= 100 then
			if ranged or u.damage < 100 then remove(foe) else foe.damage = 99 end
			if not ranged and u.damage < 100 and not occupant(plotAt(x, y)) then u.x, u.y = x, y see() end
		end
	end
	if u.side == 0 or not foe.health then
		Fire("Combat", { [R.ATTACKER] = { [R.ID] = { player = u.side, id = u.id }, [R.DAMAGE_TO] = taken },
			[R.DEFENDER] = { [R.ID] = { player = foe.side, id = foe.id or 0 }, [R.DAMAGE_TO] = dealt } })
	end
	if u.damage >= 100 then remove(u) end
end

-- ---------------------------------------------------------------- movement: terrain costs, zones of control, closed borders
local function reachable(u)
	local support = u.info.FormationClass ~= LAND
	local taken, zone = {}, {}
	for side = 0, 1 do for _, v in ipairs(units[side]) do
		local p = plotAt(v.x, v.y)
		if (v.info.FormationClass ~= LAND) == support or side ~= u.side then taken[p.i] = side == u.side and 1 or 2 end
		if side ~= u.side and S.war and not v.info.Shot and v.info.Combat > 0 then
			for _, n in pairs(p.near) do zone[n.i] = true end
		end
	end end
	local here = plotAt(u.x, u.y)
	local left, queue, out = { [here.i] = u.moves }, { here }, {}
	local at = 1
	while queue[at] do
		local p = queue[at]; at = at + 1
		local moves = left[p.i]
		if moves > 0 and (p == here or not zone[p.i]) then
			for _, n in pairs(p.near) do
				local foreign = n.owner ~= -1 and n.owner ~= u.side and not S.war
				if not n.wall and taken[n.i] ~= 2 and not (n.city and n.city.side ~= u.side) and not foreign
					and (moves >= n.cost or (p == here and moves >= u.info.BaseMoves)) then
					local rest = math.max(0, moves - n.cost)
					if rest > (left[n.i] or -1) then left[n.i] = rest; queue[#queue + 1] = n end
				end
			end
		end
	end
	for i, rest in pairs(left) do if i ~= here.i and not taken[i] then out[#out + 1] = i end end
	table.sort(out)
	return out, left
end
local function moveTo(u, p)
	local out, left = reachable(u)
	for _, i in ipairs(out) do
		if i == p.i then
			u.x, u.y, u.moves, u.acted, u.dug = p.x, p.y, left[i], true, 0
			for _, foe in ipairs(units[1 - u.side]) do   -- zone of control ends the move
				if S.war and foe.info.Combat > 0 and not foe.info.Shot and dist(foe.x, foe.y, u.x, u.y) == 1 then u.moves = 0 end
			end
			see()
			return true
		end
	end
end

-- Two plots away, hills and woods in between hide the target, unless the archer stands on a hill.
local function sees(u, x, y)
	local here = plotAt(u.x, u.y)
	if here.bonus > 0 or dist(u.x, u.y, x, y) <= 1 then return true end
	for _, n in pairs(here.near) do
		if n.bonus == 0 and not n.wall and dist(n.x, n.y, x, y) == 1 then return true end
	end
	return false
end

-- ---------------------------------------------------------------- the API the bot uses
local function members(list, get) return { Members = function() return ipairs(list) end,
	FindID = function(_, id) for _, u in ipairs(list) do if u.id == id then return u end end end, GetNextCapturedCity = function() end,
	GetFirstReadyUnit = function() for _, u in ipairs(list) do if u.ready and u.moves > 0 then return u end end end } end
local function makeCity(side, x, y)
	local c = { side = side, x = x, y = y, health = 200, walls = 0, id = side + 1, prod = 0, stock = 0 }
	plotAt(x, y).city, plotAt(x, y).wall, plotAt(x, y).cost, plotAt(x, y).bonus, plotAt(x, y).feature = c, nil, 1, 3, -1
	for _, p in pairs(plots) do
		local d = dist(x, y, p.x, p.y)
		if d <= 2 then p.owner = side; if d > 0 and not p.wall and rnd() < 0.25 then p.farm = 0 end end
	end
	function c:GetX() return self.x end
	function c:GetY() return self.y end
	function c:GetID() return self.id end
	function c:GetName() return "CITY" end
	function c:IsOriginalCapital() return true end
	function c:GetDistrictID() return 7 end
	function c:GetAssignedGovernor() end
	function c:GetPopulation() return 4 end
	function c:GetReligion() return { GetMajorityReligion = function() return -1 end } end
	function c:GetCulturalIdentity() return { GetLoyalty = function() return 100 end, GetLoyaltyPerTurn = function() return 0 end } end
	local queue = { GetCurrentProductionTypeHash = function() return c.prod end,
		CanProduce = function(_, hash)
			local row = GameInfo.Units[hash - 1001]
			return row and row.Hash == hash and Known(row) and not S.building and not (S.noRam and row.UnitType == "UNIT_BATTERING_RAM") or false end }
	function c:GetBuildQueue() return queue end
	local district = { IsUnderSiege = function() return c.siege or false end, GetDefenseStrength = function() return cityStrength(c) end,
		GetMaxDamage = function(_, kind) return kind == 1 and (c.walls > 0 and S.wallHealth or 0) or 200 end,
		GetDamage = function(_, kind) return kind == 1 and (c.walls > 0 and S.wallHealth - c.walls or 0) or 200 - c.health end }
	c.districts = { FindID = function() return district end }
	cities[side] = c
	return c
end
local U = UnitOperationTypes
function Known(row) if S.late then return row.late or false end return S.turn >= (row.turn or 1) end
local farmOp
UnitManager = {
	GetReachableMovement = function(u) return (reachable(u)) end,
	CanStartCommand = function(u, op) if op == "promote" then return u.promo and u.moves > 0, { { 1 } } end return false end,
	RequestCommand = function(u, op)
		if op == "promote" and u.promo then u.promo, u.level, u.damage, u.moves, u.ready = false, u.level + 1, math.max(0, u.damage - 50), 0, false end end,
	CanStartOperation = function(u, op, _, p)
		if u.moves <= 0 and op ~= U.FORTIFY and op ~= U.SKIP_TURN then return false end
		if op == U.RANGE_ATTACK then return u.info.Shot ~= nil and not (u.info.Bombard and u.moves < u.info.BaseMoves) and dist(u.x, u.y, p.x, p.y) <= u.info.Range and sees(u, p.x, p.y) end
		if op == U.SWAP_UNITS then
			local v, there, here = occupant(plotAt(p.x, p.y)), plotAt(p.x, p.y), plotAt(u.x, u.y)
			local function may(w, plot) return w.moves >= plot.cost or w.moves >= w.info.BaseMoves end
			return v ~= nil and v ~= u and v.side == u.side and v.moves > 0 and dist(u.x, u.y, p.x, p.y) == 1 and may(u, there) and may(v, here)
		end
		if op == U.MOVE_TO then
			if p.mod then return true end
			for _, i in ipairs((reachable(u))) do if plots[i].x == p.x and plots[i].y == p.y then return true end end
			return false
		end
		if op == GameInfo.UnitOperations.UNITOPERATION_PILLAGE.Hash then return plotAt(u.x, u.y).farm == 0 and not plotAt(u.x, u.y).pillaged end
		return op == U.FORTIFY or op == U.SKIP_TURN or op == GameInfo.UnitOperations.UNITOPERATION_SKIP_TURN.Hash
	end,
	RequestOperation = function(u, op, p)
		if op == U.RANGE_ATTACK then fight(u, p.x, p.y, true)
		elseif op == U.SWAP_UNITS then
			local v = occupant(plotAt(p.x, p.y))
			u.moves, v.moves = math.max(0, u.moves - plotAt(v.x, v.y).cost), math.max(0, v.moves - plotAt(u.x, u.y).cost)
			u.x, u.y, v.x, v.y = v.x, v.y, u.x, u.y
			u.acted, v.acted, u.dug, v.dug = true, true, 0, 0
			S.swaps = (S.swaps or 0) + 1
			see()
		elseif op == U.MOVE_TO and p.mod then
			if dist(u.x, u.y, p.x, p.y) == 1 then fight(u, p.x, p.y, false) end
		elseif op == U.MOVE_TO then moveTo(u, plotAt(p.x, p.y))
		elseif op == GameInfo.UnitOperations.UNITOPERATION_PILLAGE.Hash then
			plotAt(u.x, u.y).pillaged = true; u.damage = math.max(0, u.damage - 50); u.moves, u.ready, u.acted = 0, false, true
		else u.ready = false end
	end,
}
CityManager = {
	CanStartCommand = function(c, _, p) local row = GameInfo.Units[p[1] - 1001]; return row and Known(row) and S.gold >= 4 * row.Cost or false end,
	RequestCommand = function(c, op, p)
		local row = GameInfo.Units[p[1] - 1001]
		S.gold = S.gold - 4 * row.Cost
		spawn(0, row.UnitType, c.x, c.y).moves = 0 end,
	RequestOperation = function(c, _, p) c.prod = p[1] or p[2] or 0 end,
}
local base = Players[0]
function base:GetCities() return members({ cities[0] }) end
function base:GetUnits() return members(units[0]) end
function base:GetTreasury() return { GetGoldBalance = function() return S.gold end } end
function base:GetDistricts() return cities[0].districts end
function base:GetDiplomacy() return { IsAtWarWith = function(_, id) return id == 1 and S.war or false end } end
Players[1] = { GetID = function() return 1 end, IsMajor = function() return true end, GetReligion = function() return { GetReligionTypeCreated = function() return -1 end } end, GetInfluence = function() return { GetSuzerain = function() return -1 end } end,
	GetCities = function() return members({ cities[1] }) end, GetUnits = function() return members(units[1]) end,
	GetDistricts = function() return cities[1].districts end }
ALIVE = { Players[0], Players[1] }
PlayersVisibility = { [0] = { IsRevealed = function() return true end, IsVisible = function(_, x, y)
	local i = y * WIDTH + x
	if vis[i] == nil then
		vis[i] = dist(x, y, cities[0].x, cities[0].y) <= 3
		for _, u in ipairs(units[0]) do if not vis[i] and dist(x, y, u.x, u.y) <= 3 then vis[i] = true end end
	end
	return vis[i] end } }
UI.RequestPlayerOperation = function(_, op) if op == "war" then S.war = true; S.warTurn = S.turn end end
DiplomacyManager.RequestSession = function() S.war = true; S.warTurn = S.turn end
Game.GetCurrentGameTurn = function() return S.turn end

-- ---------------------------------------------------------------- the enemy
local function enemyTurn()
	local c = cities[1]
	local close = 99
	for _, u in ipairs(units[0]) do close = math.min(close, dist(u.x, u.y, c.x, c.y)) end
	local list = {}
	for i, u in ipairs(units[1]) do list[i] = u end
	-- One of them guards the city when we are near.
	-- Logged cities stood empty about every other turn, even with us at the gates.
	local guard = occupant(plotAt(c.x, c.y))
	local stays = rnd() < S.guard
	if guard and not stays then guard = nil end
	if S.war and close <= 3 and not guard and stays then
		for _, u in ipairs(list) do
			if not guard and not u.info.Shot and dist(u.x, u.y, c.x, c.y) <= 2 and moveTo(u, plotAt(c.x, c.y)) then guard = u; u.moves = 0 end
		end
	end
	for _, u in ipairs(list) do
		if u.damage < 100 and S.war and not S.over then
			local range = u.info.Shot and u.info.Range or 1
			local spots = { { p = plotAt(u.x, u.y), rest = u.moves } }
			if u ~= guard then
				local out, left = reachable(u)
				for _, i in ipairs(out) do spots[#spots + 1] = { p = plots[i], rest = left[i] } end
			end
			local best, bestScore = nil, 0
			local weak = u.damage >= S.retreat
			for _, s in ipairs(spots) do
				if s.rest > 0 then
					for _, foe in ipairs(units[0]) do
						if foe.info.Combat > 0 and dist(s.p.x, s.p.y, foe.x, foe.y) <= range and dist(foe.x, foe.y, c.x, c.y) <= S.chase then
							local taken, dealt = clash(u, foe.x, foe.y, u.info.Shot ~= nil)
							if taken then
								local score = dealt - S.caution * taken + (foe.damage + dealt >= 100 and 100 or 0) + 0.3 * foe.damage + s.p.bonus
								if u.damage + taken >= 100 or (weak and taken > 0 and foe.damage + dealt < 100) then score = -1 end
								if score > bestScore then best, bestScore = { s = s, foe = foe }, score end
							end
						end
					end
				end
			end
			if best and rnd() < S.aggression then
				if best.s.p.i == plotAt(u.x, u.y).i or moveTo(u, best.s.p) then
					if u.moves > 0 or best.s.rest > 0 then fight(u, best.foe.x, best.foe.y, u.info.Shot ~= nil) end
				end
			elseif u ~= guard then
				-- Towards the nearest of us, or home to heal.
				local goal, away = weak and c or nil, 99
				if not goal then for _, foe in ipairs(units[0]) do
					local d = dist(u.x, u.y, foe.x, foe.y)
					if d < away and dist(foe.x, foe.y, c.x, c.y) <= S.chase then goal, away = foe, d end
				end end
				goal = goal or (dist(u.x, u.y, c.x, c.y) > 3 and c)
				local step, at = nil, goal and dist(u.x, u.y, goal.x, goal.y) or 0
				if goal and at > range then
					for _, s in ipairs(spots) do local d = dist(s.p.x, s.p.y, goal.x, goal.y); if d < at and d >= (goal == c and 0 or range) then step, at = s.p, d end end
					if step and step.i ~= plotAt(u.x, u.y).i then moveTo(u, step) end
				end
			end
		end
	end
	if c.walls > 0 and S.war then      -- the city shoots
		local best
		for _, foe in ipairs(units[0]) do
			if foe.info.Combat > 0 and dist(foe.x, foe.y, c.x, c.y) <= 2 and (not best or foe.damage > best.damage) then best = foe end
		end
		if best then best.damage = best.damage + damage(cityStrength(c) - strength(best), true); if best.damage >= 100 then remove(best) end end
	end
end

local function heal(side)
	for _, u in ipairs(units[side]) do
		if not u.acted then
			local p = plotAt(u.x, u.y)
			u.damage = math.max(0, u.damage - (p.city and 20 or p.owner == side and 15 or p.owner == -1 and 10 or 5))
			u.dug = u.dug + 1
		end
		u.acted = false
		u.moves, u.ready = u.info.BaseMoves, true
	end
end
local function siege(c)
	for _, n in pairs(plotAt(c.x, c.y).near) do
		if not n.wall then
			local held = false
			for _, u in ipairs(units[1 - c.side]) do if u.info.Combat > 0 and not u.info.Shot and dist(u.x, u.y, n.x, n.y) <= 1 then held = true end end
			if not held then return false end
		end
	end
	return true
end

S.spawn = spawn
function S.setup(seed, p)
	math.randomseed(seed); for _ = 1, 5 do rnd() end
	for k, v in pairs(p) do S[k] = v end
	S.turn, S.war, S.over, S.won, S.gold, S.lost = S.start, false, false, false, 60, { [0] = 0, [1] = 0 }
	S.stats = { attack = { 0, 0, 0 }, shot = { 0, 0, 0 }, city = { 0, 0, 0 }, defend = { 0, 0, 0 }, shotAt = { 0, 0, 0 } }
	S.blows = { 0, 0, 0, 0, 0, 0, 0, 0 }
	S.enemyTypes = { "UNIT_WARRIOR", "UNIT_WARRIOR", "UNIT_ARCHER" }
	local mid = math.floor(HEIGHT / 2)
	repeat          -- a map on which the two can reach each other
		makeMap()
		units, cities, nextId = { [0] = {}, [1] = {} }, {}, 1
		makeCity(0, 4 + rnd(0, 1), mid + rnd(-2, 2))
		makeCity(1, cities[0].x + S.distance, mid + rnd(-2, 2))
		local seen, queue, at = { [plotAt(cities[0].x, cities[0].y).i] = true }, { plotAt(cities[0].x, cities[0].y) }, 1
		while queue[at] do
			for _, n in pairs(queue[at].near) do if not n.wall and not seen[n.i] then seen[n.i] = true; queue[#queue + 1] = n end end
			at = at + 1
		end
		if S.neck then          -- a neck of land in front of the city, a few plots wide
			for _, p in pairs(plots) do
				if p.x > cities[1].x - 8 and p.x < cities[1].x - 1 and math.abs(p.y - cities[1].y) > S.neck then p.wall = true end
			end
			seen, queue, at = { [plotAt(cities[0].x, cities[0].y).i] = true }, { plotAt(cities[0].x, cities[0].y) }, 1
			while queue[at] do
				for _, n in pairs(queue[at].near) do if not n.wall and not seen[n.i] then seen[n.i] = true; queue[#queue + 1] = n end end
				at = at + 1
			end
		end
	until seen[plotAt(cities[1].x, cities[1].y).i]
	if S.late then
		for kind, n in pairs(S.thin and { UNIT_WARRIOR = 2, UNIT_HEAVY_CHARIOT = 3, UNIT_ARCHER = 1, UNIT_CROSSBOWMAN = 2 } or { UNIT_HEAVY_CHARIOT = 3, UNIT_CROSSBOWMAN = 5, UNIT_TREBUCHET = S.engineTurn and 0 or 3 }) do
			for _ = 1, n do spawn(0, kind, cities[0].x, cities[0].y) end
		end
		local guards = { "UNIT_PIKEMAN", "UNIT_CROSSBOWMAN", "UNIT_MAN_AT_ARMS" }
		for i = 1, S.guards or 3 do spawn(1, guards[(i - 1) % 3 + 1], cities[1].x, cities[1].y) end
		if S.wallTurn <= S.start then cities[1].walls = S.wallHealth end
	else
	for _ = 1, S.ours do spawn(0, "UNIT_WARRIOR", cities[0].x, cities[0].y) end
	for _ = 1, S.theirs do spawn(1, "UNIT_WARRIOR", cities[1].x, cities[1].y) end
	end
	S.enemyStock = 0
	heal(0); heal(1); see()
end

function S.endTurn()
	enemyTurn()
	for _, u in ipairs(units[0]) do if u.blows then S.blows[math.min(8, u.blows)] = S.blows[math.min(8, u.blows)] + 1; u.blows = nil end end
	if rnd() < S.floods then       -- a flood somewhere along the rivers
		for side = 0, 1 do for i = #units[side], 1, -1 do local u = units[side][i]
			if plotAt(u.x, u.y).feature == 0 then u.damage = u.damage + rnd(20, 70); if u.damage >= 100 then remove(u) end end end end
	end
	local c = cities[1]
	c.siege = siege(c)
	if not c.siege then c.health = math.min(200, c.health + 20) end
	S.turn = S.turn + 1
	if S.turn == S.engineTurn then for _ = 1, 3 do spawn(0, "UNIT_TREBUCHET", cities[0].x, cities[0].y) end end
	if S.turn == S.wallTurn then c.walls = S.wallHealth end
	-- Their production: more of it goes into the army once we are at war.
	S.enemyStock = S.enemyStock + S.theirRate * (S.war and 1 or 0.6) * (1 + 0.01 * S.turn)
	local pick = S.next or S.late and "UNIT_PIKEMAN" or "UNIT_WARRIOR"
	if S.enemyStock >= GameInfo.Units[pick].Cost then
		S.enemyStock = S.enemyStock - GameInfo.Units[pick].Cost
		spawn(1, pick, c.x, c.y)
		local r = rnd()
		if S.late then S.next = r < 0.35 and "UNIT_CROSSBOWMAN" or r < 0.6 and "UNIT_PIKEMAN" or r < 0.85 and "UNIT_MAN_AT_ARMS" or "UNIT_KNIGHT" else
		S.next = S.turn >= S.steel and rnd() < 0.5 and "UNIT_SWORDSMAN" or S.turn >= S.horses and r < 0.35 and "UNIT_HORSEMAN" or S.turn >= 25 and r < 0.65 and "UNIT_ARCHER"
			or S.turn >= 40 and "UNIT_SPEARMAN" or "UNIT_WARRIOR"
		end
	end
	-- Ours.
	local own = cities[0]
	S.gold = S.gold + S.income
	if S.turn == 46 and S.waste then own.stock = own.stock - S.waste end   -- what if production goes to something else in the middle of the war
	-- The opening: a second city and a builder paid for before the army, then the yield of each. The bot orders them
	-- before the battle starts here; settler = 0 and builder = 0 leave them out.
	local extra = 0
	if S.turn == S.start + 1 then own.stock = own.stock - (S.settler or 0) - (S.builder or 0) end
	if S.settler and S.turn >= S.start + 12 and S.settler > 0 then extra = extra + math.min(5, 2 + 0.15 * (S.turn - S.start - 12)) end
	if S.builder and S.turn >= S.start + 8 and S.builder > 0 then extra = extra + (S.mines or 2) end
	own.stock = own.stock + S.ourRate * (1 + 0.01 * S.turn) + extra
	local row = own.prod ~= 0 and GameInfo.Units[own.prod - 1001]
	if row and own.stock >= row.Cost then own.stock = own.stock - row.Cost; spawn(0, row.UnitType, own.x, own.y); own.prod = 0
	elseif not row then own.prod, own.stock = 0, math.min(own.stock, 30) end
	heal(0); heal(1); see()
	if #units[0] == 0 and S.turn > (S.late and S.start or 60) then S.over = true end
end
function S.result()
	return S.won, S.turn, S.lost[0], S.lost[1], S.warTurn or -1, S.stats, S.blows, 200 - cities[1].health
end
