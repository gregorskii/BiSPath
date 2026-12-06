-- BiS Path: upgrades in the zone you are in. While you level, the quests here
-- that you can take now (Polestar's list: level, faction, done, chains) and
-- whose reward is an upgrade for you (Forever Leveling BiS's gain, for the
-- spec you plan for), at or above your Upgrade at least setting. The tracker
-- lists them; a quest giver's tooltip names the upgrade it starts.
local _, ns = ...
local BP = ns.BP

local Z = {}
BP.Zone = Z

local LABEL = {
	head = "Head", neck = "Neck", shoulder = "Shoulder", back = "Back", chest = "Chest", wrist = "Wrist",
	hands = "Hands", waist = "Waist", legs = "Legs", feet = "Feet", finger = "Ring", trinket = "Trinket",
	w2h = "Two-hand", w1h = "One-hand", wmh = "Main hand", woh = "Off hand", shield = "Shield",
	held = "Off hand", ranged = "Ranged",
}

local function codex() return Polestar and Polestar.Codex end

-- The spec lines the plan is for (Settings' Spec): nil is Forever Leveling
-- BiS's main line.
local function lineIndexes()
	local s = BP.Settings()
	local mode = s.specMode or "main"
	local one = tonumber(mode:match("^line:(%d+)$"))
	if one then return { one == 1 and false or one } end
	if mode == "both" then
		local out = {}
		for i, l in ipairs(BP.SpecLines()) do out[#out + 1] = (l.index == 1) and false or l.index; if i >= 3 then break end end
		if #out > 0 then return out end
	end
	return { false }
end

-- How much an item would improve on what you wear: points, percent (nil for
-- an empty slot), or nil when it is no upgrade. As the plan counts it.
function BP.UpgradeOf(id)
	local FLB = BP.FLB()
	if not (FLB and FLB.GetGain) then return nil end
	local points, sum, n, up, empty = 0, 0, 0, false, false
	for _, idx in ipairs(lineIndexes()) do
		local line = idx or nil
		local okG, gn = pcall(FLB.GetGain, id, line)
		if okG and type(gn) == "number" and gn > 0 then
			up = true
			points = points + gn
			local okS, sc = pcall(FLB.ScoreItem, id, nil, line)
			if okS and type(sc) == "number" then
				local old = sc - gn
				if old > 0 then sum, n = sum + gn / old * 100, n + 1 else empty = true end
			end
		end
	end
	if not up then return nil end
	return points, (not empty and n > 0) and (sum / n) or nil
end

local function worthIt(points, pct)
	if not points then return false end
	local min = BP.Settings().minUpgrade or 0
	if min <= 0 or pct == nil then return true end -- an empty slot is always worth filling
	return pct >= min
end

-- The best gear reward of a quest for you: { item, points, pct, slot } or nil.
local function bestReward(q)
	local C = codex()
	local rec = C and C.Quest(q)
	if not rec then return nil end
	local IDB = Polestar and Polestar.ItemDB
	local _, classFile = UnitClass("player")
	local level = UnitLevel("player") or 1
	local best
	local function try(id)
		local it = IDB and IDB.Get and IDB.Get(id)
		local group = it and BP.INV_GROUP[it.inv]
		if not group or (it.req or 0) > level or not BP.Usable(it, classFile, level) then return end
		local points, pct = BP.UpgradeOf(id)
		if worthIt(points, pct) and (not best or (pct or 1e9) > (best.pct or 1e9)) then
			best = { item = id, points = points, pct = pct, slot = LABEL[group] or group }
		end
	end
	for _, id in ipairs(rec.rewards or {}) do try(id) end
	for _, id in ipairs(rec.choices or {}) do try(id) end
	if best then best.quest, best.title, best.minLevel = q, rec.title, rec.minLevel end
	return best
end

-- Items the plan already chases: the tracker lists those as picks.
local function planned()
	local out = {}
	for _, e in ipairs(BP.LastPlan and BP.LastPlan.slots or {}) do
		if e.pick and not e.have then out[e.pick.id] = true end
	end
	return out
end

local function playerMap()
	if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
	local ok, m = pcall(C_Map.GetBestMapForUnit, "player")
	return ok and m or nil
end

-- The quest giver of quest q standing in map, with a spot for the arrow.
local function giverIn(q, map)
	local C = codex()
	local rec = C and C.Quest(q)
	for _, npcId in ipairs(rec and rec.start and rec.start.npc or {}) do
		local npc = C.Npc(npcId)
		for _, sp in ipairs(npc and npc.spawns or {}) do
			if sp.map == map then return npcId, sp, npc end
		end
	end
end

local cache = {}
function Z.Clear() cache = {} end

-- Upgrades from quests you can take now whose giver is in map (the zone you
-- are in), best first; with a plan, the ones it doesn't already chase.
function Z.Upgrades(map)
	map = map or playerMap()
	if not map then return {} end
	if cache.map == map and cache.list then return cache.list end
	local QDB = Polestar and Polestar.QuestDB
	if not (QDB and QDB.GetAvailableQuests and codex() and codex().Load and codex().Load()) then return {} end
	local ok, avail = pcall(QDB.GetAvailableQuests)
	local skip = planned()
	local out = {}
	for _, q in ipairs(ok and avail or {}) do
		local npcId, spot, npc = giverIn(q, map)
		if npcId then
			local r = bestReward(q)
			if r and not skip[r.item] then
				r.npc, r.npcName, r.spot = npcId, npc and npc.name, spot
				out[#out + 1] = r
			end
		end
	end
	table.sort(out, function(a, b)
		if (a.pct or 1e9) ~= (b.pct or 1e9) then return (a.pct or 1e9) > (b.pct or 1e9) end
		return a.quest < b.quest
	end)
	cache.map, cache.list = map, out
	return out
end

-- The zone's name, for the tracker's heading.
function Z.MapName(map)
	map = map or playerMap()
	local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
	return info and info.name or "this zone"
end

-- What a quest giver starts that is an upgrade for you (any zone): lines for
-- its tooltip.
function Z.GiverLines(npcId)
	local QDB = Polestar and Polestar.QuestDB
	if not (npcId and QDB and QDB.AvailableFrom) then return {} end
	local ok, qs = pcall(QDB.AvailableFrom, npcId)
	local out = {}
	for _, q in ipairs(ok and qs or {}) do
		local r = bestReward(q)
		if r then out[#out + 1] = r end
	end
	return out
end

-- The answers change with your gear, level, quests, zone and settings.
local ev = CreateFrame("Frame")
for _, e in ipairs({ "ZONE_CHANGED_NEW_AREA", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "QUEST_ACCEPTED" }) do
	pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function() Z.Clear() end)
BP.On("PLAN", function() Z.Clear() end)

-- Quest givers' tooltips, through Polestar's tooltip hooks (one owner of the
-- client's hooks): "BiS Path: <quest> -> <item> +23% (Legs)".
BP.On("LOADED", function()
	local H = Polestar and Polestar.Hooks
	local Compat = Polestar and Polestar.Compat
	if not (H and H.UnitLines and Compat and Compat.GetNpcID) then return end
	H.UnitLines("bispath", function(tooltip, unit)
		if BP.Settings().giverTips == false then return end
		local okN, npcId = pcall(Compat.GetNpcID, unit)
		if not okN or not npcId then return end
		for _, r in ipairs(Z.GiverLines(npcId)) do
			local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(r.item)) or ("item " .. r.item)
			local gain = BP.GainText({ gainPct = r.pct, newSlot = r.pct == nil, value = r.points })
			local add = H.AddLine or function(tt, l, rt) tt:AddDoubleLine(l, rt) end
			add(tooltip, "|cffe6ba66BiS Path|r " .. (r.title or "Quest") .. ": " .. name, gain .. " " .. r.slot, 1, 1, 1, 0.42, 0.85, 0.6)
		end
	end)
end)
