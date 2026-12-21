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
BP.GROUP_LABEL = LABEL

local function codex() return Polestar and Polestar.Codex end

-- The spec lines the plan is for (Settings' Spec): false is Forever Leveling
-- BiS's main line, a number another of its lines, and { weights = spec } a
-- spec not set up in FLBiS, judged by its weights alone (as the plan does):
-- the tracker, Dungeons tab and Auction House follow the spec you plan for,
-- not FLBiS's own.
local function lineIndexes()
	local mode = BP.EffectiveSpecMode()
	local wspec = mode:match("^spec:(.+)$")
	if wspec then return { { weights = wspec } } end
	local one = tonumber(mode:match("^line:(%d+)$"))
	if one then return { one == 1 and false or one } end
	if mode == "both" then
		local out = {}
		for i, l in ipairs(BP.SpecLines()) do out[#out + 1] = (l.index == 1) and false or l.index; if i >= 3 then break end end
		if #out > 0 then return out end
	end
	return { false }
end
BP.PlanLines = lineIndexes

local function itemRec(id)
	if BP.ItemRec then return BP.ItemRec(id) end
	local IDB = Polestar and Polestar.ItemDB
	return IDB and IDB.Get and IDB.Get(id) or nil
end

-- A spec's weights at your level (FLBiS's), cached per spec and level.
local wcache = {}
local function weightsOf(spec)
	local lv = UnitLevel("player") or 60
	local k = spec .. ":" .. lv
	if wcache[k] == nil then
		local FLB = BP.FLB()
		local _, classFile = UnitClass("player")
		local ok, w = pcall(FLB and FLB.GetWeights or function() end, classFile, spec, lv)
		wcache[k] = (ok and type(w) == "table") and w or false
	end
	return wcache[k] or nil
end

-- The inventory slots an item would replace (the weaker ring or trinket;
-- a two-hander both hands).
local REPLACES = { finger = { 11, 12 }, trinket = { 13, 14 }, w1h = { 16 }, wmh = { 16 }, woh = { 17 }, shield = { 17 }, held = { 17 }, ranged = { 18 } }

-- By a spec's weights: the item's score and its gain over what you wear
-- (nil: no weights or no data).
local function weightsGain(id, spec)
	local w, rec = weightsOf(spec), itemRec(id)
	if not (w and rec and BP.RoughScore) then return nil end
	local mine = BP.RoughScore(rec, w)
	local function worn(inv)
		local link = GetInventoryItemLink and GetInventoryItemLink("player", inv)
		local wid = link and tonumber(link:match("item:(%d+)"))
		local wrec = wid and itemRec(wid)
		return wrec and BP.RoughScore(wrec, w) or 0
	end
	local group = BP.INV_GROUP[rec.inv]
	local old
	if group == "w2h" then old = worn(16) + worn(17)
	elseif REPLACES[group] then
		for _, inv in ipairs(REPLACES[group]) do local v = worn(inv); old = old and math.min(old, v) or v end
	else
		local inv
		for _, sl in ipairs(BP.SLOTS) do if sl.key == group then inv = sl.inv end end
		old = inv and worn(inv) or 0
	end
	return mine - (old or 0), mine, old or 0
end

-- What you own, as the yardstick for an upgrade: worn, in your bags, and in
-- the gear set of the spec you plan for (questing in Shadow gear with
-- Redemption in your bags, a Holy staff is measured against Redemption).
-- { [group] = { [id] = true } }, gear you can use; kept until your bags,
-- gear, sets or plan change.
local ownedCache
function BP.ForgetOwned() ownedCache = nil end
function BP.OwnedItems()
	if ownedCache then return ownedCache end
	local out = {}
	local _, classFile = UnitClass("player")
	local level = UnitLevel and UnitLevel("player") or 60
	local function add(oid)
		local rec = oid and itemRec(oid)
		local g = rec and BP.INV_GROUP[rec.inv]
		if g and BP.Usable and BP.Usable(rec, classFile, level) then
			out[g] = out[g] or {}
			out[g][oid] = true
		end
	end
	for inv = 1, 18 do add(GetInventoryItemID and GetInventoryItemID("player", inv)) end
	local okB, bags = pcall(BP.Moments and BP.Moments.BagCounts or function() return {} end)
	for oid in pairs(okB and type(bags) == "table" and bags or {}) do add(oid) end
	local spec = BP.LastPlan and BP.LastPlan.spec
	local okG, sets = pcall(BP.GearSetSpecs or function() return {} end)
	local gs = spec and okG and type(sets) == "table" and sets[tostring(spec):lower()] or nil
	for _, oid in pairs(gs and gs.items or {}) do add(oid) end
	ownedCache = out
	return out
end
do
	local f = CreateFrame("Frame")
	for _, e in ipairs({ "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "EQUIPMENT_SETS_CHANGED" }) do pcall(f.RegisterEvent, f, e) end
	f:SetScript("OnEvent", function() ownedCache = nil end)
	BP.On("PLAN", function() ownedCache = nil end)
end

local MAIN, OFF = { w2h = true, w1h = true, wmh = true }, { woh = true, shield = true, held = true }
-- An item against the best you own for its slot, by score(id): -> the
-- item's total, the best you own's total (nil: you own nothing for it), and
-- that item's id (not for weapons: your hands are a pair). A
-- weapon counts as your hands: a one-hander with your best off-hand, an
-- off-hand with your best one-hander, against your best two-hander or pair;
-- a ring or trinket against the weaker of your best two.
function BP.OwnedCompare(id, score)
	local rec = itemRec(id)
	local g = rec and BP.INV_GROUP[rec.inv]
	if not g then return nil end
	local own = BP.OwnedItems()
	local cache = {}
	local function sc(oid)
		if cache[oid] == nil then
			local ok, v = pcall(score, oid)
			cache[oid] = (ok and type(v) == "number") and v or false
		end
		return cache[oid] or nil
	end
	local function nth(groups, n)
		local list = {}
		for _, gg in ipairs(groups) do
			for oid in pairs(own[gg] or {}) do
				if oid ~= id then local v = sc(oid); if v then list[#list + 1] = { v = v, id = oid } end end
			end
		end
		table.sort(list, function(a, b) if a.v ~= b.v then return a.v > b.v end return a.id < b.id end)
		local e = list[n]
		if e then return e.v, e.id end
	end
	local mine = sc(id)
	if not mine then return nil end
	if MAIN[g] or OFF[g] then
		local two, one, off = nth({ "w2h" }, 1) or 0, nth({ "w1h", "wmh" }, 1) or 0, nth({ "woh", "shield", "held" }, 1) or 0
		local ref = math.max(two, one + off)
		if ref <= 0 then return nil end
		if g == "w2h" then return mine, ref end
		if OFF[g] then return one + mine, ref end
		return mine + off, ref
	end
	if g == "finger" or g == "trinket" then
		local best = nth({ g }, 1)
		if not best then return nil end
		local second, secondId = nth({ g }, 2)
		return mine, second or 0, secondId
	end
	local best, bestId = nth({ g }, 1)
	if not best then return nil end
	return mine, best, bestId
end

-- How much an item is worth to your spec, as Forever Leveling BiS scores it
-- (the best of your spec's lines), or nil: nothing for you.
function BP.SpecScore(id)
	local FLB = BP.FLB()
	if not (FLB and FLB.ScoreItem) then return nil end
	local best
	for _, idx in ipairs(lineIndexes()) do
		local ok, sc
		if type(idx) == "table" then
			local _, s2 = weightsGain(id, idx.weights)
			ok, sc = true, s2
		else
			ok, sc = pcall(FLB.ScoreItem, id, nil, idx or nil)
		end
		if ok and type(sc) == "number" and sc > 0 and (not best or sc > best) then best = sc end
	end
	return best
end

-- How much an item (an id or a link) would improve on what you wear:
-- points, percent (nil for an empty slot), or nil when it is no upgrade; a
-- third result true while the game is still loading it. As the plan counts it.
function BP.UpgradeOf(id, later)
	local FLB = BP.FLB()
	if not (FLB and FLB.GetGain) then return nil end
	local points, sum, n, up, empty, loading = 0, 0, 0, false, false, false
	for _, idx in ipairs(lineIndexes()) do
		local iid = type(id) == "number" and id or tonumber(tostring(id):match("item:(%d+)"))
		if type(idx) == "table" then
			local gn, mine, old = weightsGain(iid, idx.weights)
			-- Something you own beats what you wear: the gain is over that.
			if gn and mine and iid then
				local w = weightsOf(idx.weights)
				local cand, ref = BP.OwnedCompare(iid, function(oid) local r = itemRec(oid); return r and w and BP.RoughScore(r, w) end)
				if ref and ref > old + 0.05 then gn, old = cand - ref, ref end
			end
			if gn and gn > 0 then
				up = true
				points = points + gn
				if old > 0 then sum, n = sum + gn / old * 100, n + 1 else empty = true end
			end
		else
			local line = idx or nil
			local okG, gn, ld = pcall(FLB.GetGain, id, line)
			-- Gear you can wear only at a later level: Forever Leveling BiS's later gain.
			if later and okG and gn == nil then okG, gn, ld = pcall(FLB.GetGain, id, line, { later = true }) end
			if okG and gn == nil and ld == true then loading = true end
			local okS, sc = false, nil
			if okG and type(gn) == "number" then okS, sc = pcall(FLB.ScoreItem, id, nil, line) end
			local old = (okS and type(sc) == "number") and (sc - gn) or nil
			-- Something you own beats what you wear: the gain is over that.
			if old and iid then
				local cand, ref = BP.OwnedCompare(iid, function(oid)
					local ok2, v = pcall(FLB.ScoreItem, oid, nil, line)
					return ok2 and v or nil
				end)
				if ref and ref > old + 0.05 then gn, old = cand - ref, ref end
			end
			if okG and type(gn) == "number" and gn > 0 then
				up = true
				points = points + gn
				if old then
					if old > 0 then sum, n = sum + gn / old * 100, n + 1 else empty = true end
				end
			end
		end
	end
	if not up then return nil, nil, loading end
	return points, (not empty and n > 0) and (sum / n) or nil
end

local function worthIt(points, pct)
	if not points then return false end
	local min = BP.Settings().minUpgrade or 0
	if min <= 0 or pct == nil then return true end -- an empty slot is always worth filling
	return pct >= min
end
BP.WorthIt = worthIt

-- The highest quest level that is grey (trivial) at a player level: Polestar's
-- rule, else the Classic one it follows.
local function greyLevel(level)
	local QDB = Polestar and Polestar.QuestDB
	if QDB and QDB.GreyLevel then
		local ok, g = pcall(QDB.GreyLevel, level)
		if ok and type(g) == "number" then return g end
	end
	if level <= 5 then return 0 end
	if level <= 39 then return level - 5 - math.floor(level / 10) end
	if level <= 59 then return level - 1 - math.floor(level / 5) end
	return level - 9
end

-- The level at which a quest of level qLevel goes grey for you (after it,
-- Polestar and this list stop offering it, and it pays little XP), or nil.
function BP.GreyAt(qLevel, level)
	if not qLevel or qLevel <= 0 then return nil end
	level = level or UnitLevel("player") or 1
	for l = level + 1, 60 do
		if greyLevel(l) >= qLevel then return l end
	end
	return nil
end
BP.LAST_CHANCE = 2 -- levels: "goes grey at 53" shows from 51

-- The best gear reward of a quest for you: { item, points, pct, slot } or nil.
local function bestReward(q, atLevel)
	local C = codex()
	local rec = C and C.Quest(q)
	if not rec then return nil end
	local IDB = Polestar and Polestar.ItemDB
	local _, classFile = UnitClass("player")
	local level = atLevel or UnitLevel("player") or 1
	local best
	local function try(id)
		local it = IDB and IDB.Get and IDB.Get(id)
		local group = it and BP.INV_GROUP[it.inv]
		if not group or (it.req or 0) > level or not BP.Usable(it, classFile, level) then return end
		local points, pct = BP.UpgradeOf(id, atLevel ~= nil)
		if worthIt(points, pct) and (not best or (pct or 1e9) > (best.pct or 1e9)) then
			best = { item = id, points = points, pct = pct, slot = LABEL[group] or group }
		end
	end
	for _, id in ipairs(rec.rewards or {}) do try(id) end
	for _, id in ipairs(rec.choices or {}) do try(id) end
	if best then
		best.quest, best.title, best.minLevel = q, rec.title, rec.minLevel
		-- How long it stays good: "lasts to 55" when that is 5 levels or more away.
		local to = BP.LastsTo and BP.LastsTo(best.item)
		if to and to - level >= 5 then best.lasts = to end
		-- Last chance: the quest goes grey within two levels.
		local grey = BP.GreyAt(rec.level, UnitLevel("player") or 1)
		if grey and grey - (UnitLevel("player") or 1) <= BP.LAST_CHANCE then best.greyAt = grey end
	end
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

-- Best first: one that lasts (the longer the better), then the bigger gain.
function Z.Better(a, b)
	if (a.lasts or 0) ~= (b.lasts or 0) then return (a.lasts or 0) > (b.lasts or 0) end
	if (a.pct or 1e9) ~= (b.pct or 1e9) then return (a.pct or 1e9) > (b.pct or 1e9) end
	return a.quest < b.quest
end

---------------------------------------------------------------------------
-- Quests by zone, read once in the background: map -> quests whose giver
-- stands there and that reward gear; npc -> those quests too. Polestar's own
-- list of quests you can take is used when it runs (its quest markers on);
-- else each quest is checked here with Polestar's own rule (CheckAvailable).
---------------------------------------------------------------------------

local index -- { byMap = { [map] = { q, ... } }, byNpc = { [npc] = { q, ... } }, done = bool, n, total }

local function givesGear(rec)
	local IDB = Polestar and Polestar.ItemDB
	if not (IDB and IDB.Get) then return false end
	for _, list in ipairs({ rec.rewards or {}, rec.choices or {} }) do
		for _, id in ipairs(list) do
			local it = IDB.Get(id)
			if it and BP.INV_GROUP[it.inv] then return true end
		end
	end
	return false
end

local function addTo(t, k, q)
	local list = t[k]
	if not list then list = {}; t[k] = list end
	if list[#list] ~= q then list[#list + 1] = q end
end

local function buildSome(budget)
	local C = codex()
	if not (C and C.Load and C.Load()) then return false end
	if not index.ids then
		index.ids = {}
		C.Each("quest", function(k) index.ids[#index.ids + 1] = tonumber(k) end)
		index.total, index.n = #index.ids, 0
	end
	local stop = math.min(index.total, index.n + budget)
	for i = index.n + 1, stop do
		local q = index.ids[i]
		local rec = q and C.Quest(q)
		if rec and givesGear(rec) then
			for _, npcId in ipairs(rec.start and rec.start.npc or {}) do
				addTo(index.byNpc, npcId, q)
				local npc = C.Npc(npcId)
				local seen = {}
				for _, sp in ipairs(npc and npc.spawns or {}) do
					if sp.map and not seen[sp.map] then seen[sp.map] = true; addTo(index.byMap, sp.map, q) end
				end
			end
		end
	end
	index.n = stop
	if stop >= index.total then index.done, index.ids = true, nil end
	return true
end

local worker
local function ensureIndex()
	if index and index.done then return true end
	if not index then index = { byMap = {}, byNpc = {}, done = false } end
	if worker then return false end
	worker = CreateFrame("Frame")
	worker:SetScript("OnUpdate", function(self)
		local ok, more = pcall(buildSome, 300)
		if not ok or not more or index.done then
			self:SetScript("OnUpdate", nil)
			worker = nil
			Z.Clear()
			if BP.Tracker and BP.Tracker.Refresh then BP.Tracker.Refresh() end
		end
	end)
	return false
end

-- Still reading the zone index (the tracker says so instead of "nothing").
function Z.Reading()
	local QDB = Polestar and Polestar.QuestDB
	if QDB and QDB.GetAvailableQuests then
		local ok, avail = pcall(QDB.GetAvailableQuests)
		if ok and type(avail) == "table" and #avail > 0 then return false end
	end
	return not (index and index.done)
end

-- Read the quests again (Clear caches, and tests).
function Z.ClearIndex()
	index = nil
	if worker then worker:SetScript("OnUpdate", nil); worker = nil end
	Z.Clear()
end

-- For tests and /bpath zone: read the rest now.
function Z.BuildNow()
	if not index then index = { byMap = {}, byNpc = {}, done = false } end
	while not index.done do
		if not buildSome(1e9) then break end
	end
	if worker then worker:SetScript("OnUpdate", nil); worker = nil end
	return index.done
end

-- Can you take quest q now? Polestar's rule (level, grey, faction, race,
-- class, done, in your log, earlier quests, exclusive ones).
local function canTake(q, atLevel)
	local QDB = Polestar and Polestar.QuestDB
	local K = Polestar and Polestar.Compat
	local function isDone(id)
		if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return C_QuestLog.IsQuestFlaggedCompleted(id) == true end
		return K and K.IsQuestComplete and K.IsQuestComplete(id) or false
	end
	local function isOn(id) return K and K.IsOnQuest and K.IsOnQuest(id) or false end
	if QDB and QDB.CheckAvailable and QDB.PlayerContext then
		local ctx = QDB.PlayerContext()
		if atLevel and type(ctx) == "table" then ctx.level = atLevel end
		local ok, can, why = pcall(QDB.CheckAvailable, q, ctx, isDone, isOn, {})
		if ok and why ~= "unknown" then return can == true end
	end
	-- Polestar's quest data not loaded: the plain checks.
	if isDone(q) or isOn(q) then return false end
	local rec = codex() and codex().Quest(q)
	if rec and rec.minLevel and rec.minLevel > (atLevel or UnitLevel("player") or 1) then return false end
	local fac = UnitFactionGroup and UnitFactionGroup("player")
	if rec and rec.faction and ((rec.faction == "A" and fac ~= "Alliance") or (rec.faction == "H" and fac ~= "Horde")) then return false end
	return true
end

-- Quests to consider in map: Polestar's list when it runs, else the index.
local function questsIn(map)
	local QDB = Polestar and Polestar.QuestDB
	if QDB and QDB.GetAvailableQuests then
		local ok, avail = pcall(QDB.GetAvailableQuests)
		if ok and type(avail) == "table" and #avail > 0 then return avail, "polestar" end
	end
	if not ensureIndex() then return {}, "reading" end
	local out = {}
	for _, q in ipairs(index.byMap[map] or {}) do
		if canTake(q) then out[#out + 1] = q end
	end
	return out, "index"
end

-- Upgrades from quests you can take now whose giver is in map (the zone you
-- are in), best first; with a plan, the ones it doesn't already chase.
function Z.Upgrades(map)
	map = map or playerMap()
	if not map then return {} end
	-- Asked again when the zone, Upgrade at least or the spec change.
	local s = BP.Settings()
	local key = tostring(map) .. ":" .. tostring(s.minUpgrade) .. ":" .. tostring(BP.EffectiveSpecMode())
	if cache.key == key and cache.list then return cache.list end
	if not (codex() and codex().Load and codex().Load()) then return {} end
	local avail, how = questsIn(map)
	if how == "reading" then return {} end -- not cached: asked again once read
	local skip = planned()
	local out = {}
	for _, q in ipairs(avail) do
		local npcId, spot, npc = giverIn(q, map)
		-- Not one you can go and do now: its NPCs want a standing you don't
		-- have (the Blackmaw of Ursolan), or one was hostile to you.
		local blocked = BP.RepGates and BP.RepGates.QuestBlocked(q)
		if npcId and not blocked then
			local r = bestReward(q)
			if r and not skip[r.item] then
				r.npc, r.npcName, r.spot = npcId, npc and npc.name, spot
				out[#out + 1] = r
			end
		end
	end
	table.sort(out, Z.Better)
	cache.key, cache.list = key, out
	return out
end

-- Quest chains for an upgrade whose next step is here (the plan's Quests
-- list): a chain you are partway through, or one that starts in this zone.
-- Each as a zone row: { item, slot, points, pct, title, quest, chain = { done,
-- total, next }, seconds (the time left), chips (Quests tab's) }. Quests the
-- zone list already has (you can take them here) are left out.
function Z.ChainsHere(map, skipQuests)
	map = map or playerMap()
	local plan = BP.LastPlan
	if not (map and plan and plan.quests and BP.ChainSteps) then return {} end
	local key = "chains:" .. tostring(map) .. ":" .. tostring(plan)
	if cache.chainsKey == key and cache.chains then return cache.chains end
	local out = {}
	for i, en in ipairs(plan.quests) do
		if i > 25 then break end -- the best 25 by gain: a zone change stays quick
		local it = en.items and en.items[1]
		if it and not (skipQuests and skipQuests[en.quest]) then
			local ok, chain = pcall(BP.ChainSteps, en.quest, "next")
			local nxt = ok and chain and not chain.finished and chain.steps[chain.step or 0]
			local stop = nxt and nxt.stop
			if stop and stop.map == map then
				out[#out + 1] = { item = it.id, slot = it.slot or "", points = it.gain, pct = it.gainPct, title = en.title, quest = en.quest,
					npcName = stop.name, spot = stop.x and { map = stop.map, x = stop.x, y = stop.y } or nil,
					chain = { done = chain.done, total = chain.total, next = nxt.title }, seconds = en.seconds,
					chips = BP.QuestsView and BP.QuestsView.Chips(en) or nil }
			end
		end
	end
	table.sort(out, function(a, b) return (a.points or 0) > (b.points or 0) end)
	cache.chainsKey, cache.chains = key, out
	return out
end

-- A chain row in a few words: "Saving Sharpbeak 4 of 7 done, next The
-- Divination, ~1.5 h to go, Dungeon: Zul'Farrak".
function Z.ChainText(r)
	local c = r.chain or {}
	local bits = { (r.title or "a quest") .. (c.total and c.total > 1 and string.format(" %d of %d done", c.done or 0, c.total) or "") }
	if c.next and c.next ~= r.title then bits[#bits + 1] = "next " .. c.next end
	if r.seconds then bits[#bits + 1] = BP.EffortText(r.seconds) .. " to go" end
	for _, ch in ipairs(r.chips or {}) do
		if ch.tone == "warning" or ch.tone == "danger" then bits[#bits + 1] = ch.text end
	end
	return table.concat(bits, ", ")
end

-- /bpath zone: what each step found, in chat (why the list is empty, or not).
function Z.Explain()
	local map = playerMap()
	BP.Print("Zone: " .. Z.MapName(map) .. " (map " .. tostring(map) .. ")")
	Z.BuildNow()
	local avail, how = questsIn(map)
	local gear = 0
	for _, q in ipairs(avail) do if giverIn(q, map) then gear = gear + 1 end end
	BP.Print(string.format("Quests with gear rewards you can take now, giver in this zone: %d (%s)", gear,
		how == "polestar" and "Polestar's list" or "checked with Polestar's rules"))
	Z.Clear()
	local ups = Z.Upgrades(map)
	local min = BP.Settings().minUpgrade or 0
	BP.Print(string.format("Upgrades for you here%s: %d", min > 0 and (" (" .. min .. "% or more)") or "", #ups))
	for i, r in ipairs(ups) do
		if i > 5 then break end
		local name = BP.ItemLink(r.item)
		BP.Print("  " .. (r.title or "?") .. ": " .. name .. "  " .. BP.GainText({ gainPct = r.pct, newSlot = r.pct == nil, value = r.points }) .. " " .. r.slot)
	end
end

-- Upgrades here from quests that open at your next two levels: "At 52".
function Z.Soon(map)
	map = map or playerMap()
	local level = UnitLevel("player") or 1
	if not map or level >= 60 or not ensureIndex() then return {} end
	local s = BP.Settings()
	local key = "soon:" .. tostring(map) .. ":" .. level .. ":" .. tostring(s.minUpgrade) .. ":" .. tostring(BP.EffectiveSpecMode())
	if cache.soonKey == key and cache.soon then return cache.soon end
	local C, skip, out = codex(), planned(), {}
	for _, q in ipairs(index.byMap[map] or {}) do
		local rec = C and C.Quest(q)
		local min = rec and rec.minLevel
		if min and min > level and min <= level + 2 and canTake(q, min) then
			-- Its reward may need the new level too: scored as you will be.
			local r = bestReward(q, min)
			if r and not skip[r.item] then
				local npcId, spot, npc = giverIn(q, map)
				r.npc, r.npcName, r.spot, r.atLevel = npcId, npc and npc.name, spot, min
				out[#out + 1] = r
			end
		end
	end
	table.sort(out, Z.Better)
	cache.soonKey, cache.soon = key, out
	return out
end

-- One line for chat: "+34% Hands (lasts to 55)" or "Earth Warder's Gloves +34%".
local function short(r, hints)
	local gain = BP.GainText({ gainPct = r.pct, newSlot = r.pct == nil, value = r.points })
	local lasts = (r.lasts and (", lasts to " .. r.lasts) or "") .. (r.greyAt and (", grey at " .. r.greyAt) or "")
	if hints then return gain .. " " .. r.slot .. lasts end
	local name = BP.ItemLink(r.item)
	return name .. " " .. gain .. " " .. r.slot .. lasts
end
Z.Short = short

function Z.Hints() return BP.Settings().discoverHints == "hints" end

-- Entering a zone: a line in chat when it has upgrades for you. Leaving one
-- you spent a few minutes in: the ones you didn't take. Notes of the "all"
-- kind (Settings, Chat).
local here = { map = nil, at = 0, ups = nil }
local function onZone()
	if BP.ChatLevel() ~= "all" then return end
	local map = playerMap()
	if not map or map == here.map then return end
	local now = GetTime and GetTime() or 0
	-- Leaving: what was here and is still there.
	if here.map and here.ups and now - here.at > 120 then
		local left = {}
		for _, r in ipairs(here.ups) do
			if canTake(r.quest) and (r.lasts or r.greyAt or (r.pct or 100) >= 20) then left[#left + 1] = r end
			if #left >= 2 then break end
		end
		if #left > 0 then
			local bits = {}
			for _, r in ipairs(left) do bits[#bits + 1] = (Z.Hints() and "a quest" or (r.title or "a quest")) .. " (" .. short(r, true) .. ")" end
			BP.Note("Left " .. Z.MapName(here.map) .. " with upgrades still there: " .. table.concat(bits, "; "))
		end
	end
	Z.Clear()
	local ups = Z.Upgrades(map)
	here.map, here.at, here.ups = map, now, ups
	if #ups > 0 then
		local bits = {}
		for i, r in ipairs(ups) do
			if i > 2 then break end
			bits[#bits + 1] = short(r, Z.Hints())
		end
		BP.Note(Z.MapName(map) .. ": " .. #ups .. (#ups == 1 and " upgrade" or " upgrades") .. " for you here  ·  " .. table.concat(bits, "; "))
	end
	-- Chains for an upgrade with their next step here: how far along, the
	-- time left, and a dungeon or elite on the way.
	local skip = {}
	for _, r in ipairs(ups) do if r.quest then skip[r.quest] = true end end
	local okC, chains = pcall(Z.ChainsHere, map, skip)
	if okC and #chains > 0 then
		local bits = {}
		for i, r in ipairs(chains) do
			if i > 2 then break end
			bits[#bits + 1] = (Z.Hints() and (short(r, true) .. " from a quest chain") or (short(r, false) .. ": " .. Z.ChainText(r)))
		end
		BP.Note(Z.MapName(map) .. ": the next step of " .. #chains .. (#chains == 1 and " quest chain" or " quest chains") .. " for an upgrade  ·  " .. table.concat(bits, "; "))
	end
end

-- A new level, in one line: how your gear came along (gear: Moments' part,
-- or nil), the upgrade quests it just opened here, and the ones here that go
-- grey at the next level (a last chance: an important note).
local function onLevel(newLevel, gear)
	Z.Clear()
	local hints = Z.Hints()
	local opened, closing = {}, {}
	for _, r in ipairs(Z.Upgrades()) do
		if r.minLevel == newLevel then opened[#opened + 1] = r end
		if r.greyAt and r.greyAt == newLevel + 1 then closing[#closing + 1] = r end
	end
	local function list(rs)
		local bits = {}
		for i, r in ipairs(rs) do
			if i > 2 then break end
			bits[#bits + 1] = (hints and "" or ((r.title or "a quest") .. ": ")) .. short(r, hints)
		end
		return table.concat(bits, "; ")
	end
	local parts = {}
	if gear then parts[#parts + 1] = gear end
	if #opened > 0 then
		parts[#parts + 1] = "opened " .. #opened .. (#opened == 1 and " upgrade quest" or " upgrade quests") .. " here: " .. list(opened)
	end
	if #closing > 0 then
		parts[#parts + 1] = "|c" .. BP.Hex("warning") .. "last chance|r (grey at " .. (newLevel + 1) .. "): " .. list(closing)
	end
	if #parts == 0 then return end
	BP.Note("Level " .. newLevel .. ": " .. table.concat(parts, "  ·  "), #closing > 0)
end
Z.OnZone, Z.OnLevel = onZone, onLevel

-- The zone's name, for the tracker's heading.
function Z.MapName(map)
	map = map or playerMap()
	local info = map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
	return info and info.name or "this zone"
end

-- What a quest giver starts that is an upgrade for you (any zone): lines for
-- its tooltip.
function Z.GiverLines(npcId)
	if not npcId then return {} end
	local QDB = Polestar and Polestar.QuestDB
	local qs
	if QDB and QDB.AvailableFrom then
		local ok, got = pcall(QDB.AvailableFrom, npcId)
		if ok and type(got) == "table" then qs = got end
	end
	if not qs then
		-- Polestar's quest tracking off: what this giver starts, checked here.
		qs = {}
		local starts
		if QDB and QDB.StartedByNpc then
			local ok, got = pcall(QDB.StartedByNpc, npcId)
			if ok and type(got) == "table" then starts = got end
		end
		if not starts and index and index.done then starts = index.byNpc[npcId] end
		if not starts then ensureIndex() end
		for _, q in ipairs(starts or {}) do if canTake(q) then qs[#qs + 1] = q end end
	end
	local out = {}
	for _, q in ipairs(qs) do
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
ev:SetScript("OnEvent", function(_, event)
	Z.Clear()
	-- After the client settles (the map and quest data follow the event).
	-- (A new level's line is Moments', which adds the gear's progress.)
	if event == "ZONE_CHANGED_NEW_AREA" and C_Timer and C_Timer.After then C_Timer.After(3, onZone) end
end)
BP.On("PLAN", function() Z.Clear() end)
BP.On("LONGEVITY", function()
	Z.Clear()
	if BP.Tracker and BP.Tracker.Refresh then BP.Tracker.Refresh() end
end)
BP.On("LOGIN", function() if C_Timer and C_Timer.After then C_Timer.After(10, onZone) end end)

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
			local name = BP.ItemName(r.item)
			local gain = BP.GainText({ gainPct = r.pct, newSlot = r.pct == nil, value = r.points })
			local add = H.AddLine or function(tt, l, rt) tt:AddDoubleLine(l, rt) end
			add(tooltip, "|cffe6ba66BiS Path|r " .. (r.title or "Quest") .. ": " .. name, gain .. " " .. r.slot, 1, 1, 1, 0.42, 0.85, 0.6)
		end
	end)
end)
