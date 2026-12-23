-- Speedrun Bot: runs entirely in the InGame UI context, so it does not use FireTuner.
-- ADVISE shows the recommended moves on screen; AUTO plays them (used to test and tune the advice).
-- Plan* functions only decide, Do* functions carry the decision out, so both modes agree.
-- It only reads what the player can see.

local TICK_SECONDS = 0.25          -- pause between orders, lets the game core catch up
local END_TURN_RETRY_SECONDS = 3
local MAX_ORDERS_PER_UNIT = 4      -- per turn, before we stop trying
local TARGET_CITIES = 3
local EXPLORERS = 2
local MIN_CITY_DISTANCE = 4
local SETTLE_SEARCH_RADIUS = 7

local TECH_PRIORITY = { "TECH_MINING", "TECH_BRONZE_WORKING", "TECH_IRON_WORKING" }
local CIVIC_PRIORITY = { "CIVIC_CODE_OF_LAWS", "CIVIC_CRAFTSMANSHIP", "CIVIC_MILITARY_TRADITION" }

local OFF, ADVISE, AUTO = "OFF", "ADVISE", "AUTO"
local ADVISE_SECONDS = 1.0         -- how often the advice is refreshed

local m_mode = OFF
local m_lastAdvice = nil
local m_clock = 0                  -- seconds since load, summed from frame times
local m_sinceTick = 0
local m_turnStart = 0
local m_endTurnAt = nil
local m_unitOrders = {}            -- unitID -> orders given this turn
local m_cityOrders = {}            -- cityID -> production requests this turn
local m_explorers = {}             -- unitID -> true
local m_seenErrors = {}
local m_lastBlock = nil
local m_researchAsked, m_civicAsked = false, false

-- What has been seen to WORK (state really changed), not merely requested.
local CAP_ORDER = { "tick", "advise", "found_city", "research", "civic", "production", "move", "end_turn" }
local m_caps = {}

------------------------------------------------------------------ logging
local function Encode(v)
	local t = type(v)
	if t == "number" then return string.format("%.10g", v) end
	if t == "boolean" then return tostring(v) end
	local s = tostring(v):gsub('[%c"\\]', " ")
	return '"' .. s .. '"'
end

local function Turn()
	local ok, turn = pcall(function() return Game.GetCurrentGameTurn() end)
	return ok and turn or -1
end

-- One line per event: SRBOT {"ev":"...","turn":1,"t":12.5,...}
local function Log(ev, fields)
	local parts = { '"ev":' .. Encode(ev), '"turn":' .. Encode(Turn()), '"t":' .. Encode(m_clock) }
	for k, v in pairs(fields or {}) do parts[#parts + 1] = Encode(k) .. ":" .. Encode(v) end
	print("SRBOT {" .. table.concat(parts, ",") .. "}")
end

-- Run fn; on failure log each distinct error once and return nil.
local function Try(name, fn)
	local ok, result = pcall(fn)
	if ok then return result end
	local key = name .. ":" .. tostring(result)
	if not m_seenErrors[key] then
		m_seenErrors[key] = true
		Log("error", { where = name, msg = result })
	end
	return nil
end

local function SetStatus(text)
	Try("ui_status", function() Controls.StatusLabel:SetText(text) end)
end

local function Confirm(cap)
	if m_caps[cap] then return end
	m_caps[cap] = true
	Log("capability", { name = cap })
	local shown = {}
	for _, name in ipairs(CAP_ORDER) do
		shown[#shown + 1] = name .. (m_caps[name] and "=OK" or "=?")
	end
	Try("ui_caps", function() Controls.CapsLabel:SetText(table.concat(shown, "  ")) end)
end

------------------------------------------------------------------ helpers
local function Me() return Game.GetLocalPlayer() end

local function CountCities(player)
	local n = 0
	for _ in player:GetCities():Members() do n = n + 1 end
	return n
end

local function UnitInfo(unit) return GameInfo.Units[unit:GetUnitType()] end

local function PickByPriority(rows, priority, allowed, cost)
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
local function PlanResearch(player)
	local techs = player:GetTechs()
	return PickByPriority(GameInfo.Technologies, TECH_PRIORITY,
		function(r) return not techs:HasTech(r.Index) and techs:CanResearch(r.Index) end,
		function(r) return techs:GetResearchCost(r.Index) end)
end

local function PlanCivic(player)
	local culture = player:GetCulture()
	return PickByPriority(GameInfo.Civics, CIVIC_PRIORITY,
		function(r) return not culture:HasCivic(r.Index) and culture:CanProgress(r.Index) end,
		function(r) return culture:GetCultureCost(r.Index) end)
end

local function DoResearch(player)
	local techs = player:GetTechs()
	if techs:GetResearchingTech() ~= -1 then
		if m_researchAsked then Confirm("research") end
		return false
	end
	if m_researchAsked then return false end
	local row = PlanResearch(player)
	if not row then return false end
	local p = {}
	p[PlayerOperations.PARAM_TECH_TYPE] = row.Hash
	p[PlayerOperations.PARAM_INSERT_MODE] = PlayerOperations.VALUE_EXCLUSIVE
	m_researchAsked = true
	UI.RequestPlayerOperation(Me(), PlayerOperations.RESEARCH, p)
	Log("research", { item = row.TechnologyType })
	return true
end

local function DoCivic(player)
	local culture = player:GetCulture()
	if culture:GetProgressingCivic() ~= -1 then
		if m_civicAsked then Confirm("civic") end
		return false
	end
	if m_civicAsked then return false end
	local row = PlanCivic(player)
	if not row then return false end
	local p = {}
	p[PlayerOperations.PARAM_CIVIC_TYPE] = row.Hash
	p[PlayerOperations.PARAM_INSERT_MODE] = PlayerOperations.VALUE_EXCLUSIVE
	m_civicAsked = true
	UI.RequestPlayerOperation(Me(), PlayerOperations.PROGRESS_CIVIC, p)
	Log("civic", { item = row.CivicType })
	return true
end

------------------------------------------------------------------ production
local function PlanProduction(player, queue)
	local function can(row) return row and queue:CanProduce(row.Hash, false, true) end

	local settlers = 0
	for _, unit in player:GetUnits():Members() do
		local info = UnitInfo(unit)
		if info and info.FoundCity then settlers = settlers + 1 end
	end
	local settler = GameInfo.Units["UNIT_SETTLER"]
	if CountCities(player) + settlers < TARGET_CITIES and can(settler) then return settler, "unit" end

	-- Strongest land unit available; picks up unique units of any civ by itself.
	local best
	for row in GameInfo.Units() do
		if row.FormationClass == "FORMATION_CLASS_LAND_COMBAT" and not row.MustPurchase
			and (row.Combat or 0) > 0 and (not best or row.Combat > best.Combat) and can(row) then
			best = row
		end
	end
	local monument = GameInfo.Buildings["BUILDING_MONUMENT"]
	if best and Turn() > 5 and can(monument) then return monument, "building" end
	if best then return best, "unit" end
	if can(monument) then return monument, "building" end
end

local function DoProduction(player)
	for _, city in player:GetCities():Members() do
		local id = city:GetID()
		local queue = city:GetBuildQueue()
		if queue:GetCurrentProductionTypeHash() ~= 0 then
			if m_cityOrders[id] then Confirm("production") end
		elseif not m_cityOrders[id] then
			m_cityOrders[id] = true
			local row, kind = PlanProduction(player, queue)
			if row then
				local p = {}
				if kind == "unit" then
					p[CityOperationTypes.PARAM_UNIT_TYPE] = row.Hash
					p[CityOperationTypes.PARAM_MILITARY_FORMATION_TYPE] = MilitaryFormationTypes.STANDARD_MILITARY_FORMATION
				else
					p[CityOperationTypes.PARAM_BUILDING_TYPE] = row.Hash
				end
				p[CityOperationTypes.PARAM_INSERT_MODE] = CityOperationTypes.VALUE_EXCLUSIVE
				CityManager.RequestOperation(city, CityOperationTypes.BUILD, p)
				Log("production", { city = id, item = row.UnitType or row.BuildingType })
				return true
			end
		end
	end
	return false
end

------------------------------------------------------------------ units
local function KnownCityPlots()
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

local function FindCitySite(unit)
	local ux, uy = unit:GetX(), unit:GetY()
	local vis, cities = PlayersVisibility[Me()], KnownCityPlots()
	local best, bestScore
	for i = 0, Map.GetPlotCount() - 1 do
		local plot = Map.GetPlotByIndex(i)
		local x, y = plot:GetX(), plot:GetY()
		local d = Map.GetPlotDistance(ux, uy, x, y)
		if d > 0 and d <= SETTLE_SEARCH_RADIUS and vis:IsRevealed(x, y)
			and not plot:IsWater() and not plot:IsImpassable()
			and (plot:GetOwner() == -1 or plot:GetOwner() == Me()) then
			local free = true
			for _, c in ipairs(cities) do
				if Map.GetPlotDistance(c[1], c[2], x, y) < MIN_CITY_DISTANCE then free = false; break end
			end
			if free then
				local score = (plot:IsFreshWater() and 3 or 0) - d
				if not best or score > bestScore then best, bestScore = plot, score end
			end
		end
	end
	return best
end

local function CanOrder(unit, op, params)
	if params then return UnitManager.CanStartOperation(unit, op, nil, params) end
	return UnitManager.CanStartOperation(unit, op, nil)
end

local m_pendingMove = nil

-- Decide one order without giving it: { name, op, params }, or nil.
local function PlanUnit(unit, tries)
	local info = UnitInfo(unit)
	local id = unit:GetID()
	if tries < MAX_ORDERS_PER_UNIT - 1 then
		if info.FoundCity then
			if CanOrder(unit, UnitOperationTypes.FOUND_CITY) then
				return { name = "found_city", op = UnitOperationTypes.FOUND_CITY }
			end
			local site = FindCitySite(unit)
			if site then
				local p = {}
				p[UnitOperationTypes.PARAM_X] = site:GetX()
				p[UnitOperationTypes.PARAM_Y] = site:GetY()
				if CanOrder(unit, UnitOperationTypes.MOVE_TO, p) then
					return { name = "move", op = UnitOperationTypes.MOVE_TO, params = p,
						x = site:GetX(), y = site:GetY() }
				end
			end
		elseif (info.Combat or 0) > 0 then
			local n = 0
			for _, other in Players[Me()]:GetUnits():Members() do
				if m_explorers[other:GetID()] and other:GetID() ~= id then n = n + 1 end
			end
			if n < EXPLORERS and tries == 0 and CanOrder(unit, UnitOperationTypes.AUTOMATE_EXPLORE) then
				return { name = "explore", op = UnitOperationTypes.AUTOMATE_EXPLORE }
			end
			if CanOrder(unit, UnitOperationTypes.FORTIFY) then
				return { name = "fortify", op = UnitOperationTypes.FORTIFY }
			end
		end
	end
	if CanOrder(unit, UnitOperationTypes.SKIP_TURN) then
		return { name = "skip", op = UnitOperationTypes.SKIP_TURN }
	end
	return nil
end

local function GiveOrder(unit, plan)
	local id = unit:GetID()
	m_explorers[id] = (plan.name == "explore") or nil
	if plan.name == "explore" or plan.name == "move" then
		m_pendingMove = { id = id, x = unit:GetX(), y = unit:GetY() }
	end
	if plan.params then UnitManager.RequestOperation(unit, plan.op, plan.params)
	else UnitManager.RequestOperation(unit, plan.op) end
end

local function DoUnits(player)
	if m_pendingMove then
		local moved = player:GetUnits():FindID(m_pendingMove.id)
		if moved and (moved:GetX() ~= m_pendingMove.x or moved:GetY() ~= m_pendingMove.y) then
			Confirm("move")
			m_pendingMove = nil
		end
	end
	local unit = player:GetUnits():GetFirstReadyUnit()
	if not unit then return false end
	local id = unit:GetID()
	local tries = m_unitOrders[id] or 0
	if tries >= MAX_ORDERS_PER_UNIT then return false end
	m_unitOrders[id] = tries + 1
	local plan = PlanUnit(unit, tries)
	Log("unit", { id = id, type = UnitInfo(unit).UnitType, order = plan and plan.name or "none",
		x = unit:GetX(), y = unit:GetY() })
	if plan then GiveOrder(unit, plan) end
	return true
end

------------------------------------------------------------------ end of turn
local function BlockingName()
	local block = NotificationManager.GetFirstEndTurnBlocking(Me())
	if not block or block == EndTurnBlockingTypes.NO_ENDTURN_BLOCKING then return nil end
	for name, value in pairs(EndTurnBlockingTypes) do
		if value == block then return name end
	end
	return tostring(block)
end

local function DoEndTurn()
	if m_endTurnAt and m_clock - m_endTurnAt < END_TURN_RETRY_SECONDS then return end
	local block = Try("blocking", BlockingName)
	if block then
		if block ~= m_lastBlock then Log("blocked", { by = block }) end
		m_lastBlock = block
		SetStatus("T" .. Turn() .. "  NEEDS YOU: " .. block)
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
local function Name(row) return Locale.Lookup(row.Name) end

local function Advice(player)
	local lines = {}
	local function add(kind, text) lines[#lines + 1] = kind .. ": " .. text end
	Try("advise_research", function()
		if player:GetTechs():GetResearchingTech() == -1 then
			local row = PlanResearch(player)
			if row then add("Research", Name(row)) end
		end
	end)
	Try("advise_civic", function()
		if player:GetCulture():GetProgressingCivic() == -1 then
			local row = PlanCivic(player)
			if row then add("Civic", Name(row)) end
		end
	end)
	Try("advise_production", function()
		for _, city in player:GetCities():Members() do
			local queue = city:GetBuildQueue()
			if queue:GetCurrentProductionTypeHash() == 0 then
				local row = PlanProduction(player, queue)
				if row then add(Locale.Lookup(city:GetName()), Name(row)) end
			end
		end
	end)
	Try("advise_unit", function()
		local unit = player:GetUnits():GetFirstReadyUnit()
		local plan = unit and PlanUnit(unit, 0)
		if plan then
			local where = ""
			if plan.x then where = " -> (" .. plan.x .. ", " .. plan.y .. ")" end
			add(Name(UnitInfo(unit)), plan.name .. where)
		end
	end)
	if #lines == 0 then lines[1] = "No open decision that I can advise on" end
	return lines
end

local function Advise()
	local player = Players[Me()]
	if not player or not player:IsTurnActive() then return end
	Confirm("tick")
	local lines = Advice(player)
	local key = table.concat(lines, " | ")
	if key == m_lastAdvice then return end
	m_lastAdvice = key
	Controls.StatusLabel:SetText(table.concat(lines, "[NEWLINE]"))
	Confirm("advise")
	Log("advice", { text = key })
end

------------------------------------------------------------------ main loop
local function Tick()
	local player = Players[Me()]
	if not player or not player:IsTurnActive() then return end
	Confirm("tick")
	if CountCities(player) > 0 then Confirm("found_city") end
	SetStatus("T" .. Turn() .. "  playing")
	-- One order per tick; each step is isolated so one API failure cannot stop the rest.
	if Try("research", function() return DoResearch(player) end) then return end
	if Try("civic", function() return DoCivic(player) end) then return end
	if Try("production", function() return DoProduction(player) end) then return end
	if Try("units", function() return DoUnits(player) end) then return end
	Try("end_turn", DoEndTurn)
end

local function OnUpdate(dt)
	m_clock = m_clock + dt
	if m_mode == OFF then return end
	m_sinceTick = m_sinceTick + dt
	if m_sinceTick < (m_mode == AUTO and TICK_SECONDS or ADVISE_SECONDS) then return end
	m_sinceTick = 0
	if m_mode == AUTO then Try("tick", Tick) else Try("advise", Advise) end
end

local function LogState()
	local player = Players[Me()]
	local units = 0
	for _ in player:GetUnits():Members() do units = units + 1 end
	Log("turn", {
		cities = CountCities(player), units = units,
		science = player:GetTechs():GetScienceYield(),
		culture = player:GetCulture():GetCultureYield(),
		gold = player:GetTreasury():GetGoldBalance(),
	})
end

local function OnTurnBegin()
	if m_endTurnAt then Confirm("end_turn") end
	m_endTurnAt, m_lastBlock = nil, nil
	m_turnStart = m_clock
	m_unitOrders, m_cityOrders = {}, {}
	m_researchAsked, m_civicAsked = false, false
	Try("state", LogState)
end

local function LogStart()
	local cfg = PlayerConfigurations[Me()]
	Log("start", {
		civ = cfg:GetCivilizationTypeName(), leader = cfg:GetLeaderTypeName(),
		difficulty = GameInfo.Difficulties[cfg:GetHandicapTypeID()].DifficultyType,
		speed = GameInfo.GameSpeeds[GameConfiguration.GetGameSpeedType()].GameSpeedType,
		tuner = Options.GetAppOption("Debug", "EnableTuner"),
	})
end

local function SetMode(mode)
	local wasOff = m_mode == OFF
	m_mode = mode
	m_lastAdvice = nil
	Try("ui_button", function() Controls.ToggleButton:SetText("BOT: " .. m_mode) end)
	SetStatus(m_mode == OFF and "stopped" or "starting")
	if wasOff and m_mode ~= OFF then
		Try("start_info", LogStart)
		Try("state", LogState)
	end
	Log("mode", { mode = m_mode })
end

local function Subscribe(name, handler)
	Try("event_" .. name, function() Events[name].Add(handler) end)
end

local function Initialize()
	Log("loaded", { version = 1 })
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
	end)
	Subscribe("PlayerDefeat", function(who) Log("defeat", { player = who, me = (who == Me()) }) end)
end

Initialize()
