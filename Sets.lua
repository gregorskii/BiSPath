-- Dungeon and raid item sets (Vestments of the Devout, Prophecy, ...) for the
-- Dungeons tab's Sets view: each set with a piece that drops in a dungeon or
-- raid and that you can wear, its pieces, where each drops, which you have,
-- and pins: a piece pinned to its slot is what Optimize plans for that slot.
--
-- No set data ships with BiS Path: the sets are read from the game as the
-- loot Polestar's Codex lists is looked at (an item's set: GetItemInfo's
-- set id; the set's name: C_Item.GetItemSetInfo), once a session, a slice a
-- frame. Forever's Tier 0.5 pieces come from their class's chain quest
-- (Forever.lua's map), listed under it.
local _, ns = ...
local BP = ns.BP

local S = {}
BP.Sets = S

local index, building, waiting, pending = nil, false, {}, {}
local partial -- the index while it's built: items the game loads meanwhile go in it
local BUDGET = 3 -- ms a frame (as Journal's trash index)

local function codex() return Polestar and Polestar.Codex end
local function itemDB(id)
	if BP.ItemRec then return BP.ItemRec(id) end
	local IDB = Polestar and Polestar.ItemDB
	return IDB and IDB.Get and IDB.Get(id)
end

-- The slot order sets are shown in (the paper doll's).
local ORDER = { head = 1, neck = 2, shoulder = 3, back = 4, chest = 5, wrist = 6, hands = 7, waist = 8, legs = 9, feet = 10,
	finger = 11, trinket = 12, w2h = 13, w1h = 13, wmh = 13, woh = 14, shield = 14, held = 14, ranged = 15 }

-- An item's set id, or false when it has none, or nil while the game hasn't
-- loaded the item (asked for: GET_ITEM_INFO_RECEIVED answers).
local function setOf(id)
	local Info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not Info then return false end
	local r = { pcall(Info, id) }
	if not r[1] then return false end
	if r[2] == nil then
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		return nil
	end
	local sid = r[17]
	return (type(sid) == "number" and sid > 0) and sid or false
end

local function setName(sid, fallback)
	local Info = C_Item and C_Item.GetItemSetInfo
	local ok, name = pcall(Info or function() end, sid)
	return (ok and type(name) == "string" and name ~= "") and name or fallback
end

-- Every dungeon and raid drop: { id, inst (Codex record), from = { name, npc }, chance, trash }.
local function drops()
	local out = {}
	local J = BP.Journal
	for _, kind in ipairs({ "dungeon", "raid" }) do
		-- Raids as the Dungeons tab's Raids view has them: Forever's own (Hyjal
		-- Summit, the Barrow Deeps) and Onyxia's added loot too (RaidLoot.lua).
		local list = (kind == "raid" and J and J.RaidList) and J.RaidList() or (J and J.Instances(kind)) or {}
		for _, e in ipairs(list) do
			for _, b in ipairs(e.rec.bosses or {}) do
				for _, id in ipairs(b.items or {}) do out[#out + 1] = { id = id, inst = e.rec, from = { name = b.name, npc = b.npc } } end
			end
			local t = J.Trash and J.Trash(e.rec)
			for _, id in ipairs(t and t.items or {}) do
				out[#out + 1] = { id = id, inst = e.rec, from = { name = t.mobOf[id] or "Trash", npc = t.npcOf[id] }, trash = true }
			end
		end
	end
	-- Forever's Tier 0.5 sets (Virtuous, Sorcerer's, ...): from their class's
	-- chain quest (Forever.lua), each piece under the stage that gives it.
	local T05 = BP.Forever and BP.Forever.T05
	if T05 then
		local side = (UnitFactionGroup and UnitFactionGroup("player")) == "Horde" and "H" or "A"
		local chain = { key = "t05", name = "Tier 0.5 quest chain", kind = "dungeon" }
		local C = Polestar and Polestar.Codex
		for id, q in pairs(T05) do
			local quest = q[side] or q.A or q.H
			local okQ, rec = pcall(function() return C and C.Quest(quest) end)
			out[#out + 1] = { id = id, inst = chain, from = { name = (okQ and rec and rec.title) or "a chain quest", quest = quest }, quest = true }
		end
	end
	return out
end

local function add(idx, d, sid)
	local set = idx.sets[sid]
	if not set then
		set = { id = sid, items = {}, src = {}, places = {}, kind = "dungeon" }
		idx.sets[sid] = set
	end
	local chance = (not d.quest) and BP.Moments and BP.Moments.ChanceOf and BP.Moments.ChanceOf(d.id, d.from.npc) or nil
	local cur = set.src[d.id]
	if not cur then
		set.items[#set.items + 1] = d.id
	end
	-- A piece from several places: the likeliest drop.
	if not cur or (chance or 0) > (cur.chance or 0) then
		set.src[d.id] = { inst = d.inst, from = d.from, chance = chance, trash = d.trash, quest = d.quest }
	end
	set.places[d.inst.name] = true
	if d.inst.kind == "raid" then set.kind = "raid" end
	if d.quest then set.t05 = true end
end

-- Each class's Tier 0.5 set, by the word every piece's name carries (Codex
-- names, English): the pieces' tooltips name no class on Forever, so the
-- Mage's and Warlock's cloth would pass as a priest's.
local T05_CLASS = { { "Virtuous", "PRIEST" }, { "Sorcerer's", "MAGE" }, { "Deathmist", "WARLOCK" }, { "Feralheart", "DRUID" },
	{ "Darkmantle", "ROGUE" }, { "Beastmaster", "HUNTER" }, { "Soulforge", "PALADIN" }, { "Five Thunders", "SHAMAN" }, { "Heroism", "WARRIOR" } }
local function t05Class(set)
	local C = codex()
	for _, id in ipairs(set.items) do
		local ok, name = pcall(function() return C and C.Name and C.Name("item", id) end)
		if ok and type(name) == "string" then
			for _, kv in ipairs(T05_CLASS) do if name:find(kv[1], 1, true) then return kv[2] end end
		end
	end
	return nil
end
S._t05Class = t05Class

-- Build the index (each drop's set), then call `done`.
function S.Build(done)
	if index then if done then done() end return end
	if done then waiting[#waiting + 1] = done end
	if building then return end
	local J = BP.Journal
	if not (codex() and J) then return end
	-- Trash first: its drops are pieces too (Devout Bracers: Stratholme's mobs).
	if J.TrashReady and not J.TrashReady() then
		J.BuildTrash(function() S.Build() end)
		return
	end
	building = true
	local list, i, idx = drops(), 1, { sets = {}, missing = 0 }
	partial = idx
	local clock = debugprofilestop
	local function step()
		local t0 = clock and clock() or 0
		while i <= #list do
			local d = list[i]
			local it = itemDB(d.id)
			if it and BP.INV_GROUP[it.inv] and (it.quality or 3) >= 2 then
				local sid = setOf(d.id)
				if sid then add(idx, d, sid)
				elseif sid == nil then pending[d.id] = d; idx.missing = idx.missing + 1 end
			elseif not it and BP.RaidLoot and BP.RaidLoot.Has and BP.RaidLoot.Has(d.id) then
				-- Forever's raid loot (Tier 1...) has no record until the game
				-- loads the item: in its set once it has (it's been asked for).
				setOf(d.id)
				pending[d.id] = d; idx.missing = idx.missing + 1
			end
			i = i + 1
			if clock and C_Timer and C_Timer.After and clock() - t0 > BUDGET and i <= #list then
				C_Timer.After(0, step)
				return
			end
		end
		index, building, partial = idx, false, nil
		local cbs = waiting
		waiting = {}
		for _, cb in ipairs(cbs) do pcall(cb) end
	end
	step()
end

function S.Ready() return index ~= nil end
function S.Forget() if not building then index = nil; pending = {} end end

-- An item the game had not loaded: in its set once it has.
local renderSoon = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function(_, _, id, ok)
	local d = pending[id]
	local idx = index or partial
	if not (d and idx) then return end
	pending[id] = nil
	if ok == false then return end
	local it = itemDB(id)
	if not (it and BP.INV_GROUP[it.inv] and (it.quality or 3) >= 2) then return end
	local sid = setOf(id)
	if sid then
		add(idx, d, sid)
		if not renderSoon and C_Timer and C_Timer.After then
			renderSoon = true
			C_Timer.After(0.5, function()
				renderSoon = false
				if BP.Journal and BP.Journal.state.kind == "sets" then BP.Journal.Render(true) end
			end)
		end
	end
end)

-- /bpath sets why: what the Sets view knows of Forever's raid sets (Tier 1),
-- in chat and kept with your character's settings (BiSPathChar.setsCheck)
-- for a bug report.
function S.Explain()
	local lines = {}
	local function P(m) lines[#lines + 1] = m; BP.Print(m) end
	local RL = BP.RaidLoot
	local n, recs, loaded, withSet, noSet, unknown, bySet = 0, 0, 0, 0, 0, 0, {}
	for _, id in ipairs(RL and RL.Ids() or {}) do
		n = n + 1
		if itemDB(id) then recs = recs + 1 end
		local Info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
		local ok, name = pcall(Info or function() end, id)
		if ok and name then loaded = loaded + 1 end
		local sid = setOf(id)
		if sid then withSet = withSet + 1; bySet[sid] = (bySet[sid] or 0) + 1
		elseif sid == false then noSet = noSet + 1 else unknown = unknown + 1 end
	end
	local pend = 0
	for _ in pairs(pending) do pend = pend + 1 end
	local nIdx, nRaid = 0, 0
	for _, set in pairs(index and index.sets or {}) do
		nIdx = nIdx + 1
		if set.kind == "raid" then nRaid = nRaid + 1 end
	end
	P(string.format("Sets: index %s, %d sets (%d raid), %d pieces waiting on the game.",
		index and "built" or (building and "building" or "not built"), nIdx, nRaid, pend))
	P(string.format("  Raid loot: %d items (probe %s), %d with a record, %d loaded by the game, %d in a set, %d in none, %d not known yet.",
		n, (RL and RL.Done()) and "done" or "not done", recs, loaded, withSet, noSet, unknown))
	local sids = {}
	for sid, c in pairs(bySet) do sids[#sids + 1] = string.format("%s %d (%d)", setName(sid, "?"), sid, c) end
	table.sort(sids)
	P("  Their sets: " .. (#sids > 0 and table.concat(sids, ", ") or "none"))
	local mine = {}
	for _, e in ipairs(S.List()) do if e.kind == "raid" then mine[#mine + 1] = e.name .. " " .. #e.items end end
	P("  Raid sets shown for you: " .. (#mine > 0 and table.concat(mine, ", ") or "none"))
	local all = {}
	for _, e in ipairs(S.List(true)) do if e.kind == "raid" and #all < 25 then all[#all + 1] = e.name .. " " .. #e.items end end
	P("  Raid sets for any class: " .. (#all > 0 and table.concat(all, ", ") or "none"))
	local c = BiSPathChar
	if type(c) == "table" then c.setsCheck = { at = time and time() or 0, lines = lines } end
	return lines
end

---------------------------------------------------------------------------
-- What a set is for you
---------------------------------------------------------------------------

-- The classes a piece's tooltip names ("Classes: Priest"), or nil when it
-- names none (or the game hasn't the tooltip yet). Cached.
local classLine = {}
local function classesOf(id)
	if classLine[id] ~= nil then return classLine[id] or nil end
	local TT = C_TooltipInfo and C_TooltipInfo.GetItemByID
	local pat = ITEM_CLASSES_ALLOWED and ("^" .. ITEM_CLASSES_ALLOWED:gsub("%%s", "(.+)") .. "$")
	if not (TT and pat) then return nil end
	local ok, data = pcall(TT, id)
	if not (ok and data and data.lines) then return nil end
	for _, line in ipairs(data.lines) do
		local m = type(line.leftText) == "string" and line.leftText:match(pat)
		if m then classLine[id] = m; return m end
	end
	classLine[id] = false
	return nil
end

-- Whether you'd wear set `set`: a piece your class wears (its armour, as
-- FLBiS's Sets view), and no piece's tooltip naming other classes only.
local function forYou(set, classFile)
	if not classFile then classFile = select(2, UnitClass("player")) end
	if set.t05 then
		local cls = t05Class(set)
		if cls then return cls == classFile end
	end
	local mine = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]
	local wear = false
	for _, id in ipairs(set.items) do
		local it = itemDB(id)
		if it and BP.Usable(it, classFile, math.max(60, it.req or 0)) then wear = true end
		local cls = classesOf(id)
		if cls and mine and not cls:find(mine, 1, true) then return false end
	end
	return wear
end

-- You have it: worn, in your bags or bank (as the game last saw it).
function S.Have(id)
	if C_Item and C_Item.IsEquippedItem and C_Item.IsEquippedItem(id) then return true end
	if IsEquippedItem and IsEquippedItem(id) then return true end
	local Count = (C_Item and C_Item.GetItemCount) or GetItemCount
	local ok, n = pcall(Count or function() return 0 end, id, true)
	return ok and (n or 0) > 0 or false
end

local function group(id)
	local it = itemDB(id)
	return it and BP.INV_GROUP[it.inv] or nil, it
end

-- The plan's slot a piece goes in (a ring or trinket: the first free one of the pair).
local WEAPON_SLOT = { w2h = "mainhand", w1h = "mainhand", wmh = "mainhand", woh = "offhand", shield = "offhand", held = "offhand", ranged = "ranged" }
function S.SlotKey(id)
	local g = group(id)
	if not g then return nil end
	if g == "finger" or g == "trinket" then
		local pins = BP.Settings().pins
		for _, k in ipairs({ g .. "1", g .. "2" }) do if pins[k] == id then return k end end
		return (pins[g .. "1"] and not pins[g .. "2"]) and (g .. "2") or (g .. "1")
	end
	return WEAPON_SLOT[g] or g
end

function S.SlotLabel(key)
	for _, sl in ipairs(BP.SLOTS) do if sl.key == key then return sl.label end end
	return key
end

function S.Pinned(id)
	for _, v in pairs(BP.Settings().pins) do if v == id then return true end end
	return false
end

-- A piece the plan's level is below: the plan goes to level 60 (Pre-raid
-- for a dungeon set's piece, Raid BiS, raids on, for a raid set's), or the
-- Optimize would leave the pin out. Returns the preset's name when it switched.
function S.Force60(id, kind)
	local it = itemDB(id)
	if not (it and (it.req or 0) > BP.TargetLevel()) then return nil end
	local mode = kind == "raid" and "bis" or "prebis"
	BP.SetTarget(mode)
	if BP.SyncControls then BP.SyncControls() end
	return mode == "bis" and "Raid BiS 60" or "Pre-raid 60"
end

-- Pin a piece to its slot (in place of what was pinned there), or unpin it.
-- `kind`: its set's ("dungeon" | "raid"), for S.Force60. `quiet`: no
-- Optimize (Pin missing runs it once for them all). Returns the slot key and
-- the preset switched to, if any.
function S.Pin(id, quiet, kind)
	local key = S.SlotKey(id)
	if not key then return end
	BP.Settings().pins[key] = id
	local forced = S.Force60(id, kind)
	if forced and not quiet then BP.Print("Your plan is now for level 60 (" .. forced .. "): the piece needs level " .. itemDB(id).req .. ".") end
	if not quiet and BP.RunOptimize then BP.RunOptimize() end
	return key, forced
end

function S.Unpin(id)
	local pins = BP.Settings().pins
	for k, v in pairs(pins) do if v == id then pins[k] = nil end end
	if BP.RunOptimize then BP.RunOptimize() end
end

-- Every piece you don't have pinned, then one Optimize. Returns how many.
function S.PinMissing(set)
	local n, forced = 0, nil
	for _, id in ipairs(set.items) do
		if not S.Have(id) and not S.Pinned(id) then
			local _, f = S.Pin(id, true, set.kind)
			forced = forced or f
			n = n + 1
		end
	end
	if forced then BP.Print("Your plan is now for level 60 (" .. forced .. "), the level " .. set.name .. " is worn at.") end
	if n > 0 and BP.RunOptimize then BP.RunOptimize() end
	return n
end

-- Your sets: { id, name, kind, items (slot order), src, have, pinned, req,
-- hi (the highest level a piece needs), places (names) }, dungeon sets
-- first, then by level and name. Empty until S.Build has run.
-- which: nil your class's sets; true every class's; a class file
-- ("WARRIOR") that class's. `mine` on each: a set your class wears.
function S.List(which)
	local out = {}
	for sid, set in pairs(index and index.sets or {}) do
		local mine = #set.items >= 2 and forYou(set)
		local shown = mine
		if which == true then shown = #set.items >= 2
		elseif type(which) == "string" then shown = #set.items >= 2 and forYou(set, which) end
		if shown then
			local first = itemDB(set.items[1])
			local e = { id = sid, kind = set.kind, src = set.src, items = {}, have = 0, pinned = 0, places = {}, mine = mine, t05 = set.t05 }
			for _, id in ipairs(set.items) do e.items[#e.items + 1] = id end
			table.sort(e.items, function(a, b)
				local ga, gb = group(a), group(b)
				local oa, ob = ORDER[ga] or 99, ORDER[gb] or 99
				if oa ~= ob then return oa < ob end
				return a < b
			end)
			for _, id in ipairs(e.items) do
				local it = itemDB(id)
				local r = it and it.req or 0
				e.req = math.min(e.req or r, r)
				e.hi = math.max(e.hi or r, r)
				if S.Have(id) then e.have = e.have + 1 end
				if S.Pinned(id) then e.pinned = e.pinned + 1 end
			end
			for name in pairs(set.places) do e.places[#e.places + 1] = name end
			table.sort(e.places)
			e.name = setName(sid, (first and BP.UIKit and BP.UIKit.itemName(set.items[1])) or ("Set " .. sid))
			out[#out + 1] = e
		end
	end
	table.sort(out, function(a, b)
		-- Tier 0.5 first: the chain's set, then dungeon sets, then raid sets.
		if (a.t05 or false) ~= (b.t05 or false) then return a.t05 == true end
		if a.kind ~= b.kind then return a.kind == "dungeon" end
		if (a.req or 0) ~= (b.req or 0) then return (a.req or 0) < (b.req or 0) end
		return a.name < b.name
	end)
	return out
end

---------------------------------------------------------------------------
-- The upgrade path of a Tier 0.5 set: how Dungeon Set 1 becomes Tier 0.5
---------------------------------------------------------------------------

-- Stage by the slot it upgrades (Forever.lua's T0.5 map, by slot): 1 wrist;
-- 2 hands, waist; 3 feet, legs, shoulders; 4 head, chest.
local STAGE_OF = { wrist = 1, hands = 2, waist = 2, feet = 3, legs = 3, shoulder = 3, head = 4, chest = 4 }

local function count(id)
	local n = 0
	local Count = (C_Item and C_Item.GetItemCount) or GetItemCount
	local ok, c = pcall(Count or function() return 0 end, id, true)
	if ok and type(c) == "number" then n = c end
	if n == 0 and S.Have(id) then n = 1 end
	return n
end

local function npcPlace(ids)
	local C = codex()
	local id = ids and ids[1]
	local ok, n = pcall(function() return id and C and C.Npc(id) end)
	if not (ok and n) then return nil end
	local zone
	local s = n.spawns and n.spawns[1]
	if s and s.map and BP.UIKit and BP.UIKit.zoneName then zone = BP.UIKit.zoneName(s.map) end
	return n.name, zone
end

local KILL_KINDS = { kill = true, event = true }
-- A chain step: { id, title, state, npc, zone, giver (npc id), ender,
-- asks = { { id = item, count, have } | { kill = text, count } }, gold
-- (copper), group (a group quest) }.
local stepCache = {} -- quest id -> the step's fixed parts (the data doesn't change in a session)

function S.Step(id, title, state, rec, turnIn)
	local key = tostring(id) .. (turnIn and "t" or "")
	local fixed = stepCache[key]
	if fixed then
		local step = { id = id, title = title or fixed.title, state = state, asks = {}, npc = fixed.npc, zone = fixed.zone,
			gold = fixed.gold, group = fixed.group, turnIn = turnIn }
		for _, a in ipairs(fixed.asks) do
			step.asks[#step.asks + 1] = { id = a.id, kill = a.kill, count = a.count, have = a.id and count(a.id) or nil }
		end
		return step
	end
	local C = codex()
	if not rec then
		local ok, r = pcall(function() return C and C.Quest(id) end)
		rec = ok and r or nil
	end
	local step = { id = id, title = title or (rec and rec.title) or ("Quest " .. tostring(id)), state = state, asks = {} }
	local giver = rec and rec.start and rec.start.npc and rec.start.npc[1]
	local ender = rec and rec["end"] and rec["end"].npc and rec["end"].npc[1]
	step.npc, step.zone = npcPlace({ ((state == "log" or turnIn) and ender) or giver or ender })
	step.turnIn = turnIn
	for _, o in ipairs(rec and rec.objectives or {}) do
		if o.type == "item" and o.id then
			step.asks[#step.asks + 1] = { id = o.id, count = o.count or 1, have = count(o.id) }
		elseif KILL_KINDS[o.type] then
			step.asks[#step.asks + 1] = { kill = o.text or "", count = o.count or 1 }
		end
	end
	for _, b in ipairs(rec and rec.bring or {}) do
		step.asks[#step.asks + 1] = { id = b.item, count = b.count or 1, have = count(b.item) }
	end
	local F = BP.Forever
	step.gold = F and F.QUEST_GOLD and F.QUEST_GOLD[id] or nil
	local kind = rec and rec.kind
	step.group = kind == "group-elite" or kind == "dungeon" or kind == "raid" or nil
	stepCache[key] = step
	return S.Step(id, title, state, nil, turnIn)
end

-- The set's upgrade stages (nil: not a Tier 0.5 set): { intro, stages = {
-- { n, quest, title, npc, zone, from = { ids: Dungeon Set 1 pieces it takes },
-- to = { ids: this set's pieces it gives }, mats = { { id, count, have } },
-- chain = { done, total, step (title of the next one) }, state = "done" |
-- "now" | "later" } }, done }. From the stage quests themselves (Polestar's
-- Codex) and Polestar's chain progress.
-- Dungeon Set 1 piece -> the Tier 0.5 stage quest it's handed in at, read
-- once from the stage quests (Forever.lua's map) for your side.
local handInIndex
local function handIns()
	if handInIndex then return handInIndex end
	local T05, C = BP.Forever and BP.Forever.T05, codex()
	if not (T05 and C) then return {} end
	local side = (UnitFactionGroup and UnitFactionGroup("player")) == "Horde" and "H" or "A"
	local idx, seen = {}, {}
	for _, m in pairs(T05) do
		local q = m[side] or m.A or m.H
		if q and not seen[q] then
			seen[q] = true
			local ok, rec = pcall(C.Quest, q)
			for _, o in ipairs(ok and rec and rec.objectives or {}) do
				if o.type == "item" and o.id and group(o.id) then idx[o.id] = q end
			end
		end
	end
	if next(idx) then handInIndex = idx end -- (none yet: the Codex may still be loading)
	return idx
end

-- The Tier 0.5 set a Dungeon Set 1 set turns into (from the sets listed), or nil.
function S.UpgradeOf(set)
	if not (set and set.items) then return nil end
	local idx = handIns()
	local quests = {}
	for _, id in ipairs(set.items) do if idx[id] then quests[idx[id]] = true end end
	if not next(quests) then return nil end
	local T05 = BP.Forever.T05
	local side = (UnitFactionGroup and UnitFactionGroup("player")) == "Horde" and "H" or "A"
	for _, other in ipairs(S.List(true)) do
		for _, id in ipairs(other.items) do
			local m = T05[id]
			local q = m and (m[side] or m.A or m.H)
			if q and quests[q] then return other end
		end
	end
	return nil
end

local pathCache = {} -- set's first item -> { at, path }: the Sets view redraws often
local PATH_TTL = 3

-- lookup: another class's set. Your progress isn't its progress (the side
-- chain is every class's), so none is shown: the steps, plainly.
function S.Path(set, lookup)
	local key = set and set.items and set.items[1]
	key = key and (tostring(key) .. (lookup and "l" or ""))
	local hit = key and pathCache[key]
	if hit and GetTime and GetTime() - hit.at < PATH_TTL then return hit.path end
	local path = S.BuildPath(set)
	if path and lookup then
		path.lookup, path.done = true, 0
		for _, st in ipairs(path.stages) do
			st.finished, st.state = false, "later"
			if st.chain then st.chain.done = 0; st.chain.step = nil end
			for _, m in ipairs(st.mats) do m.have = nil end
			local gold = 0
			for _, step in ipairs(st.steps or {}) do
				step.state = nil
				for _, a in ipairs(step.asks) do a.have = nil end
				gold = gold + (step.gold or 0)
			end
			st.gold = gold
		end
	end
	if key and GetTime then pathCache[key] = { at = GetTime(), path = path } end
	return path
end

function S.BuildPath(set)
	local T05 = BP.Forever and BP.Forever.T05
	if not (T05 and set) then return nil end
	local side = (UnitFactionGroup and UnitFactionGroup("player")) == "Horde" and "H" or "A"
	local byQuest, stages = {}, {}
	for _, id in ipairs(set.items) do
		local m = T05[id]
		local q = m and (m[side] or m.A or m.H)
		if q then
			local g = group(id)
			local st = byQuest[q]
			if not st then
				st = { n = STAGE_OF[g] or 5, quest = q, from = {}, to = {}, mats = {} }
				byQuest[q] = st
				stages[#stages + 1] = st
			end
			st.to[#st.to + 1] = id
		end
	end
	if #stages == 0 then return nil end
	table.sort(stages, function(a, b) return a.n < b.n end)
	local C = codex()
	local L = Polestar and Polestar.Lookup
	local done, prevQuest, prevTitle = 0, nil, nil
	for _, st in ipairs(stages) do
		local ok, rec = pcall(function() return C and C.Quest(st.quest) end)
		rec = ok and rec or nil
		st.title = rec and rec.title or ("Quest " .. st.quest)
		st.npc, st.zone = npcPlace(rec and rec["end"] and rec["end"].npc)
		for _, o in ipairs(rec and rec.objectives or {}) do
			if o.type == "item" and o.id then
				if group(o.id) then st.from[#st.from + 1] = o.id
				else st.mats[#st.mats + 1] = { id = o.id, count = o.count or 1, have = count(o.id) } end
			end
		end
		-- The side chain before it, from Polestar: only its own part (after the
		-- stage before it, up to this one), steps done of all, the next one.
		local okP, prog = false, nil
		if L and L.ChainProgress then okP, prog = pcall(L.ChainProgress, st.quest) end
		local last
		if okP and type(prog) == "table" and type(prog.quests) == "table" then
			local list, from, to = prog.quests, 0, #prog.quests
			for i, e in ipairs(list) do
				-- The stage before, by id or by title (the chain may list another
				-- class's copy of it).
				if prevQuest and (e.id == prevQuest or (prevTitle and e.title == prevTitle)) and i < to then from = i end
				if e.id == st.quest then to = i end
			end
			local d, n, nextStep = 0, 0, nil
			for i = from + 1, to - 1 do
				local e = list[i]
				n = n + 1
				if e.state == "done" then d = d + 1 elseif not nextStep then nextStep = e end
			end
			st.chain = { done = d, total = n, step = nextStep and nextStep.title, stepWhy = nextStep and nextStep.why }
			-- Each step, for the card: who gives it and where, what it asks
			-- (items with your count, kills), the gold it takes.
			st.steps = {}
			for i = from + 1, to - 1 do
				st.steps[#st.steps + 1] = S.Step(list[i].id, list[i].title, list[i].state)
			end
			last = list[to]
		end
		prevQuest, prevTitle = st.quest, st.title
		-- The stage's own quest, last: the pieces to bring, its materials, its gold.
		st.steps = st.steps or {}
		local own = S.Step(st.quest, st.title, nil, rec, true)
		st.steps[#st.steps + 1] = own
		local K = Polestar and Polestar.Compat
		local finished = (last and last.state == "done") or (K and K.IsQuestCompleted and K.IsQuestCompleted(st.quest)) or false
		if not finished then
			finished = true
			for _, id in ipairs(st.to) do if not S.Have(id) then finished = false end end
		end
		st.finished = finished and true or false
		own.state = st.finished and "done" or nil
		-- Gold still to pay, and whether any step wants a group.
		st.gold = 0
		for _, step in ipairs(st.steps) do
			if step.state ~= "done" then st.gold = st.gold + (step.gold or 0) end
			if step.group then st.group = true end
		end
		if st.finished then done = done + 1 end
	end
	local nowSet = false
	for _, st in ipairs(stages) do
		if st.finished then st.state = "done"
		elseif not nowSet then st.state, nowSet = "now", true
		else st.state = "later" end
	end
	return { stages = stages, done = done }
end

---------------------------------------------------------------------------
-- The road to 60: the stages of gearing, and where your worn gear is on it
---------------------------------------------------------------------------

-- Leveling greens -> dungeon blues -> Dungeon Set 1 -> Tier 0.5 -> raid
-- epics. A worn piece's stage: Tier 0.5 (Forever.lua's map), Dungeon Set 1
-- (a piece a Tier 0.5 stage takes), an epic or a raid-only drop, a blue, or
-- else leveling gear.
S.LADDER = {
	{ key = "leveling", label = "Leveling gear", short = "Leveling", icon = "icon-level" },
	{ key = "blues", label = "Dungeon blues", short = "Blues", icon = "icon-dungeon" },
	{ key = "d1", label = "Dungeon Set 1", short = "Set 1", icon = "layers" },
	{ key = "t05", label = "Tier 0.5", short = "Tier 0.5", icon = "qol-upgrade" },
	{ key = "raid", label = "Raid gear", short = "Raids", icon = "icon-elite" },
}

local function quality(id, inv)
	local q = inv and GetInventoryItemQuality and GetInventoryItemQuality("player", inv)
	if not q and C_Item and C_Item.GetItemQualityByID then
		local ok, v = pcall(C_Item.GetItemQualityByID, id)
		q = ok and v or nil
	end
	return q or 0
end

S.HERE_SHARE = 0.4 -- of your worn pieces at a stage or past it: you're there

-- A piece's stage on the road (1-5).
function S.Stage(id, inv)
	if not id then return nil end
	local T05 = BP.Forever and BP.Forever.T05
	if T05 and T05[id] then return 4 end
	if handIns()[id] then return 3 end
	local q = quality(id, inv)
	if q >= 4 or (BP.RaidOnly and BP.RaidOnly(id)) then return 5 end
	if q >= 3 then return 2 end
	return 1
end

-- Your worn gear on the road: { steps = { {key, label, short, icon, n} },
-- here = the highest stage HERE_SHARE of it has reached, worn = pieces
-- counted }. An empty slot isn't counted.
function S.Ladder()
	local steps = {}
	for i, st in ipairs(S.LADDER) do steps[i] = { key = st.key, label = st.label, short = st.short, icon = st.icon, n = 0 } end
	local got = {}
	for _, sl in ipairs(BP.SLOTS or {}) do
		local id = GetInventoryItemID and GetInventoryItemID("player", sl.inv)
		local stage = id and S.Stage(id, sl.inv)
		if stage then
			steps[stage].n = steps[stage].n + 1
			got[#got + 1] = stage
		end
	end
	-- Here: the highest stage at least HERE_SHARE of your pieces have reached
	-- (that stage or past it). Not the middle piece: rings, trinkets and
	-- weapons lag behind the armor, so 7 Tier 0.5 pieces with 8 blues said
	-- "Dungeon blues" when you're one piece from the whole set.
	local here = 1
	for stage = #S.LADDER, 1, -1 do
		local atOrPast = 0
		for _, g in ipairs(got) do if g >= stage then atOrPast = atOrPast + 1 end end
		if #got > 0 and atOrPast / #got >= S.HERE_SHARE then here = stage; break end
	end
	return { steps = steps, here = here, worn = #got }
end

-- Your Dungeon Set 1 set and the Tier 0.5 set it becomes, from the sets
-- listed (nil, nil until the Sets view's index is built).
function S.MyUpgradeSets()
	if not S.Ready() then return nil, nil end
	for _, set in ipairs(S.List()) do
		local up = set.kind == "dungeon" and S.UpgradeOf(set)
		if up and up ~= set then return set, up end
	end
	return nil, nil
end

---------------------------------------------------------------------------
-- Keys and attunements (Forever.lua's F.KEYS)
---------------------------------------------------------------------------

local function side() return (UnitFactionGroup and UnitFactionGroup("player")) == "Horde" and "H" or "A" end

local function questDone(q)
	local K = Polestar and Polestar.Compat
	if q and K and K.IsQuestCompleted then
		local ok, v = pcall(K.IsQuestCompleted, q)
		if ok and v then return true end
	end
	if q and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
		local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, q)
		if ok and v then return true end
	end
	return false
end

S.QuestDone = questDone

-- The lock on instance `instKey`, or on the part of it boss `npc` is in
-- (nil: none, or the boss is outside the locked part). Without a boss: the
-- instance's lock, whole or a part of it.
function S.Lock(instKey, npc)
	local F = BP.Forever
	local lock = instKey and F and F.KEYS and F.KEYS[instKey]
	if not lock then return nil end
	if npc and (lock.bosses or lock.wings) then
		local C = codex()
		local ok, rec = pcall(function() return C and C.Npc(npc) end)
		rec = ok and rec or nil
		if not rec then return nil end
		if lock.bosses and not lock.bosses[rec.name or ""] then return nil end
		if lock.wings and not lock.wings[rec.wing or ""] then return nil end
	end
	lock.key = instKey
	return lock
end

-- A rogue who can pick a lock's door (pick: the Lockpicking it takes).
function S.CanPick(lock)
	if not (lock and lock.pick) then return false end
	local _, classFile = UnitClass("player")
	return classFile == "ROGUE" and BP.SkillRank("Lockpicking") >= lock.pick
end

-- Whether you have a lock's key: the item, or its quest done (or a rogue's
-- picks open it).
function S.HasKey(lock)
	if not lock then return false end
	if lock.item and S.Have(lock.item) then return true end
	if S.CanPick(lock) then return true end
	return questDone(lock.quest and lock.quest[side()])
end

-- The steps to a lock's key (Polestar's chain progress up to its quest):
-- { steps, done, total }, or nil for a key that drops instead.
function S.KeySteps(lock)
	local q = lock and lock.quest and lock.quest[side()]
	if not q then return nil end
	local L = Polestar and Polestar.Lookup
	local list
	if L and L.ChainProgress then
		local ok, prog = pcall(L.ChainProgress, q)
		if ok and type(prog) == "table" and type(prog.quests) == "table" then list = prog.quests end
	end
	list = list or { { id = q, state = questDone(q) and "done" or "open" } }
	local out = { steps = {}, done = 0, total = #list }
	for _, e in ipairs(list) do
		out.steps[#out.steps + 1] = S.Step(e.id, e.title, e.state)
		if e.state == "done" then out.done = out.done + 1 end
	end
	return out
end

-- The key or attunement a pick's source is behind (Forever.lua's F.KEYS),
-- or nil: a drop in a locked instance, or behind a locked door in it; a
-- quest done in a wholly locked one.
function S.LockFor(src)
	local Sets = S
	local row = src and src.row
	if not row then return nil end
	local inst = row.instance or (src.bundle and type(src.bundle.key) == "string" and src.bundle.key:match("^i:(.+)$"))
	if not inst then return nil end
	if row.type == "drop" then
		local whole = Sets.Lock(inst)
		if whole and (whole.bosses or whole.wings) then return Sets.Lock(inst, row.src and row.src.npc) end
		return whole
	end
	local lock = Sets.Lock(inst)
	if lock and (lock.bosses or lock.wings) then return nil end
	return lock
end
BP.LockFor = S.LockFor

---------------------------------------------------------------------------
-- Set bonuses in a piece's score
---------------------------------------------------------------------------

-- A set's bonuses, read from the game's own tooltip (no set data ships):
-- { { n = pieces, stats = { [FLBiS stat key] = value } } }, lowest first.
-- A bonus the game shows as active has no count on its line: the active
-- lines take the counts just below the next one shown, which holds for the
-- dungeon sets (a bonus at every count from 2). A tooltip whose every line
-- has its count (none of the set worn) is kept for the account
-- (BiSPathDB.setBonuses) and wins over that guess.
-- English text only: in another language no bonus is read (the score is FLBiS's alone).
local BONUS_STATS = {
	{ "^Restores (%d+) mana per 5 sec", "manargn" },
	{ "^Increases damage and healing done by magical spells and effects by up to (%d+)", "splpwr" },
	{ "^Increases healing done by spells and effects by up to (%d+)", "splheal" },
	{ "^Increases damage done by Shadow spells and effects by up to (%d+)", "shasplpwr" },
	{ "^Increases damage done by Fire spells and effects by up to (%d+)", "firsplpwr" },
	{ "^Increases damage done by Frost spells and effects by up to (%d+)", "frosplpwr" },
	{ "^Increases damage done by Nature spells and effects by up to (%d+)", "natsplpwr" },
	{ "^Increases damage done by Arcane spells and effects by up to (%d+)", "arcsplpwr" },
	{ "^Increases damage done by Holy spells and effects by up to (%d+)", "holsplpwr" },
	{ "^%+(%d+) Attack Power", "atkpwr" },
	{ "^%+(%d+) ranged Attack Power", "rgdatkpwr" },
	{ "^Improves your chance to hit with spells by ([%d%.]+)%%", "hitPct" },
	{ "^Improves your chance to hit by ([%d%.]+)%%", "hitPct" },
	{ "^Improves your chance to get a critical strike with spells by ([%d%.]+)%%", "critPct" },
	{ "^Improves your chance to get a critical strike by ([%d%.]+)%%", "critPct" },
	-- Forever's Tier 1 words some bonuses so (Vestments of Conviction: "Increases Spirit by 10.").
	{ "^Increases Spirit by (%d+)", "spi" },
	{ "^Increases Stamina by (%d+)", "sta" },
	{ "^Increases Intellect by (%d+)", "int" },
	{ "^Increases Strength by (%d+)", "str" },
	{ "^Increases Agility by (%d+)", "agi" },
	{ "^Increases Attack Power by (%d+)", "atkpwr" },
	{ "^%+(%d+) Armor", "armor" },
	{ "^%+(%d+) Strength", "str" },
	{ "^%+(%d+) Agility", "agi" },
	{ "^%+(%d+) Stamina", "sta" },
	{ "^%+(%d+) Intellect", "int" },
	{ "^%+(%d+) Spirit", "spi" },
	{ "^Increased Defense %+(%d+)", "defrtng" },
}
-- A cast proc that gives mana ("Your spellcasts have a 5% chance to energize
-- you for 200 mana"): as mana every 5 seconds, a cast every 2.5 seconds.
local CAST_SECONDS = 2.5
local function bonusStats(text)
	text = text:gsub("^%s+", "")
	for _, p in ipairs(BONUS_STATS) do
		local v = text:match(p[1])
		if v then return { [p[2]] = tonumber(v) } end
	end
	-- "Increases healing done by up to 26 and damage done by up to 9 for all magical spells and effects."
	local heal, dmg = text:match("^Increases healing done by up to (%d+) and damage done by up to (%d+)")
	if heal then return { splheal = tonumber(heal), spldmg = tonumber(dmg) } end
	local chance, mana = text:match("^Your spellcasts have a (%d+)%% chance to energize you for (%d+) mana")
	if chance then return { manargn = tonumber(chance) / 100 * tonumber(mana) * 5 / CAST_SECONDS } end
	return nil -- resistances, a shield proc: not in a spec's weights
end
S._bonusStats = bonusStats

local bonusCache = {}
function S._ForgetBonuses() bonusCache = {} end -- for tests
local function bonusesOf(id, sid)
	if bonusCache[sid] then return bonusCache[sid] end
	local db = BP.Account and BP.Account()
	local kept = db and db.setBonuses and db.setBonuses[sid]
	-- A kept read with a line missing its text (an older version's, or the
	-- piece half loaded: Vestments of Conviction kept as a bare "(2)") is
	-- read again: a set without its bonuses lost every slot to one with them.
	if kept then
		local whole = #kept > 0
		for _, b in ipairs(kept) do if type(b.text) ~= "string" or b.text == "" then whole = false end end
		if whole then
			-- Its stats from the text again: a wording learned since counts.
			for _, b in ipairs(kept) do b.stats = bonusStats(b.text) or {} end
			bonusCache[sid] = kept
			return kept
		end
		db.setBonuses[sid] = nil
	end
	local TT = C_TooltipInfo and C_TooltipInfo.GetItemByID
	if not TT then return nil end
	local ok, data = pcall(TT, id)
	if not (ok and data and data.lines) then return nil end
	local grayPat = "^" .. (ITEM_SET_BONUS_GRAY or "(%d) Set: %s"):gsub("%(", "%%("):gsub("%)", "%%)"):gsub("%%d", "(%%d+)"):gsub("%%s", "(.+)") .. "$"
	local activePat = "^" .. (ITEM_SET_BONUS or "Set: %s"):gsub("%%s", "(.+)") .. "$"
	local rows, active = {}, {}
	for _, line in ipairs(data.lines) do
		local t = type(line.leftText) == "string" and line.leftText or ""
		local n, text = t:match(grayPat)
		if n then rows[#rows + 1] = { n = tonumber(n), text = text }
		else
			local a = t:match(activePat)
			if a then active[#active + 1] = { text = a } end
		end
	end
	if #rows == 0 and #active == 0 then return nil end
	-- Active lines carry no count: the counts just below the lowest one
	-- shown; with every line active, the top one at the pieces you wear (7
	-- Virtuous pieces: its +23 spell power at 7, so taking one off loses it,
	-- as FLBiS judges; counting up from 2 had put it at 6, lost by nothing).
	local wornN = 0
	for inv = 1, 19 do
		local w = GetInventoryItemID and GetInventoryItemID("player", inv)
		if w and setOf(w) == sid then wornN = wornN + 1 end
	end
	local low = rows[1] and rows[1].n or math.max(#active + 2, wornN + 1)
	for i, a in ipairs(active) do a.n = math.max(2, low - (#active - i + 1)) end
	local out = {}
	for _, list in ipairs({ active, rows }) do
		for _, r in ipairs(list) do out[#out + 1] = { n = r.n, stats = bonusStats(r.text) or {}, text = r.text } end
	end
	table.sort(out, function(a, b) return a.n < b.n end)
	bonusCache[sid] = out
	if #active == 0 and db then
		db.setBonuses = db.setBonuses or {}
		db.setBonuses[sid] = out
	end
	return out
end

-- The slots you hold a piece of each set in (worn or in your bags): { [sid] = { [slot group] = true } }.
local held
local function heldSets()
	if held then return held end
	held = {}
	local function note(id)
		local sid = id and setOf(id)
		local it = sid and itemDB(id)
		local g = it and BP.INV_GROUP[it.inv]
		if g then held[sid] = held[sid] or {}; held[sid][g] = true end
	end
	for inv = 1, 19 do note(GetInventoryItemID and GetInventoryItemID("player", inv)) end
	local Ctr = C_Container
	for bag = 0, 4 do
		local n = (Ctr and Ctr.GetContainerNumSlots and Ctr.GetContainerNumSlots(bag)) or (GetContainerNumSlots and GetContainerNumSlots(bag)) or 0
		for slot = 1, n do
			note((Ctr and Ctr.GetContainerItemID and Ctr.GetContainerItemID(bag, slot)) or (GetContainerItemID and GetContainerItemID(bag, slot)))
		end
	end
	return held
end
-- Forget what's held (Optimize asks again at its start: you may have new pieces).
function S.ForgetHeld() held = nil end

-- What a set piece's bonuses add to its score, priced with `weights` (a spec
-- line's, FLBiS keys): its share of the best next bonus the set reaches with
-- it, counting the pieces you hold in other slots. Three Virtuous pieces give
-- +8 mana every 5 seconds: with one held, each of the next two carries half
-- of that. 0 for an item in no set, or with no bonus the weights price.
-- `fresh` (Raid BiS: the gear you'd end up in, not a swap from what you
-- wear): the pieces you hold don't count, so every set is credited the same
-- way, its bonuses shared by the pieces they take. Otherwise a worn 7 of 8
-- credited each of its pieces the whole 8-piece bonus, and kept beating
-- better raid gear slot by slot.
function S.BonusCredit(id, weights, fresh)
	if not (id and weights) then return 0 end
	local sid = setOf(id)
	if not sid then return 0 end
	local bonuses = bonusesOf(id, sid)
	if not bonuses or #bonuses == 0 then return 0 end
	local it = itemDB(id)
	local g = it and BP.INV_GROUP[it.inv]
	local own = 0
	if not fresh then
		for slot in pairs(heldSets()[sid] or {}) do if slot ~= g then own = own + 1 end end
	end
	local function worth(stats)
		local t = 0
		for k, v in pairs(stats) do t = t + v * (weights[k] or 0) end
		return t
	end
	-- Each count past the pieces held: the bonuses up to it, shared by the
	-- pieces it takes; the best share.
	local best, sum = 0, 0
	for _, b in ipairs(bonuses) do
		if b.n > own then
			sum = sum + worth(b.stats)
			local share = sum / (b.n - own)
			if share > best then best = share end
		end
	end
	return best
end

-- What wearing `id` in place of the worn set piece `worn` costs: { name, from,
-- to, lost = the bonus text given up (nil when no bonus sits at `from`),
-- lostStats = that bonus's stats (FLBiS keys, to price) }, or
-- nil when `worn` is in no set or `id` is in the same one.
function S.LossOf(id, worn)
	local sid = worn and setOf(worn)
	if not sid or (id and setOf(id) == sid) then return nil end
	local from = 0
	for inv = 1, 19 do
		local w = GetInventoryItemID and GetInventoryItemID("player", inv)
		if w and setOf(w) == sid then from = from + 1 end
	end
	if from == 0 then return nil end
	local lost, lostStats
	for _, b in ipairs(bonusesOf(worn, sid) or {}) do
		if b.n == from then lost, lostStats = b.text or ("the " .. b.n .. "-piece bonus"), b.stats end
	end
	return { name = setName(sid, "its set"), from = from, to = from - 1, lost = lost, lostStats = lostStats }
end

---------------------------------------------------------------------------
-- Your class's Tier 0.5 chain, step by step, from Polestar's guide for it
-- (forever/class/<class>/dungeon-set-2: the whole order, Bodley's part
-- too, which Polestar's quest data leaves without prerequisites). Each step
-- marked done, next or later from your quest log, completed quests, bags,
-- reputation and level.
---------------------------------------------------------------------------

local function questDoneById(q)
	local K = Polestar and Polestar.Compat
	local ok, v = pcall(K and K.IsQuestCompleted or function() end, q)
	return ok and v and true or false
end
local function onQuest(q)
	local K = Polestar and Polestar.Compat
	local ok, v = pcall(K and K.IsOnQuest or function() end, q)
	return ok and v and true or false
end

-- "{npc:16033}" and the like as names: the guide's own names, else the Codex's.
local function plainText(s, names)
	if type(s) ~= "string" then return nil end
	local C = codex()
	return (s:gsub("{(%a+):(%d+)}", function(kind, id)
		local n = names and names[kind .. ":" .. id]
		if not n and C and C.Name then
			local ok, v = pcall(C.Name, kind, tonumber(id))
			n = ok and v or nil
		end
		return n or ""
	end))
end

-- One goal: { text, done, have, need, warn } (nil: not something to do).
local function goalOf(g, names)
	local t = g.t
	local K = Polestar and Polestar.Compat
	local function itemCount(id)
		local ok, n = pcall(K and K.GetItemCount or function() return 0 end, id, true)
		return ok and tonumber(n) or 0
	end
	local function itemName(id) return g.itemName or plainText("{item:" .. id .. "}", names) or ("item " .. id) end
	if t == "accept" and g.quest then
		return { text = "Take " .. (g.title or "the quest") .. (g.npcName and (" from " .. g.npcName) or ""),
			done = questDoneById(g.quest) or onQuest(g.quest), quest = g.quest }
	elseif t == "turnin" and g.quest then
		return { text = "Hand in " .. (g.title or "the quest") .. (g.npcName and (" to " .. g.npcName) or ""), done = questDoneById(g.quest), quest = g.quest }
	elseif (t == "collect" or t == "kill") and (g.item or g.quest) then
		local need = g.count or 1
		local what = t == "kill" and ("Kill " .. (g.npcName or g.from or "the target")) or itemName(g.item)
		local e = { text = what, need = need, quest = g.quest, group = g.group and g.group.size or nil, from = g.from }
		if g.quest and questDoneById(g.quest) then e.done = true; return e end
		if g.quest and onQuest(g.quest) and g.oi then
			local ok, objs = pcall(K and K.GetQuestObjectives or function() end, g.quest)
			local o = ok and type(objs) == "table" and objs[g.oi]
			if o then e.have = tonumber(o.numFulfilled or o.have or o.cur) or 0; e.done = o.finished and true or false; return e end
		end
		if g.item then e.have = itemCount(g.item); e.done = e.have >= need end
		-- A quest item drops only while its quest is in your log.
		if g.item and g.quest and not e.done and not onQuest(g.quest) then
			local okB, bind = pcall(K and K.ItemBinding or function() end, g.item)
			if okB and bind == 4 then e.warn = "drops only while " .. (g.title or "its quest") .. " is in your log" end
		end
		return e
	elseif t == "buy" and g.item then
		local have = itemCount(g.item)
		return { text = "Buy " .. itemName(g.item), have = have, need = g.count or 1, done = have >= (g.count or 1) }
	elseif t == "rep" and g.faction then
		local ok, st = pcall(K and K.GetFactionStanding or function() end, g.faction)
		local now = ok and tonumber(st) or 0
		local want = BP.STANDING and BP.STANDING[g.standing] or tostring(g.standing)
		return { text = want .. " with " .. (g.factionName or "the faction"), done = now >= (g.standing or 0) }
	elseif t == "level" and g.level then
		return { text = "Level " .. g.level, done = (UnitLevel and UnitLevel("player") or 0) >= g.level }
	elseif t == "use" and g.quest and not g.optional then
		return { text = "Use " .. (g.itemName or "it"), done = questDoneById(g.quest), quest = g.quest }
	end
	return nil
end

-- { gid, title, steps = { { title, note, zone, goals, state = "done" | "next"
-- | "later", group } }, done, total, started, finished } or nil (no guide).
-- What a summoned boss (Forever.lua's F.SUMMONED) still takes: seconds (0:
-- you're at its step or past it), and the chain's steps done before it and
-- that step's number. The steps before it at about SUMMON_STEP each.
local SUMMON_STEP = 40 * 60
function S.SummonLeft(sm)
	if not sm then return 0 end
	for _, id in ipairs(sm.have or {}) do if S.Have(id) then return 0 end end
	local c = S.Chain and S.Chain()
	local at
	for i, st in ipairs(c and c.steps or {}) do
		local t = (st.title or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if t == sm.step then at = i; break end
	end
	if not at then return sm.guess or 0, nil, nil end
	local left, done = 0, 0
	for i = 1, at - 1 do
		if c.steps[i].finished then done = done + 1 else left = left + 1 end
	end
	return left * SUMMON_STEP, done, at
end

-- You hold every piece of `classFile`'s Tier 0.5 set (Forever.lua's T05,
-- told apart by their names): true, else false (none known: false).
function S.HaveT05Set(classFile)
	local T05 = BP.Forever and BP.Forever.T05
	local C = codex()
	if not (T05 and C and C.Name) then return false end
	local word
	for _, kv in ipairs(T05_CLASS) do if kv[2] == classFile then word = kv[1] end end
	if not word then return false end
	-- One piece of it in each of its slots (a set can come in variants).
	local slots, heldSlot = {}, {}
	for id in pairs(T05) do
		local ok, name = pcall(C.Name, "item", id)
		local it = ok and type(name) == "string" and name:find(word, 1, true) and itemDB(id)
		local g = it and BP.INV_GROUP[it.inv]
		if g then
			slots[g] = true
			if S.Have(id) then heldSlot[g] = true end
		end
	end
	local n = 0
	for g in pairs(slots) do
		n = n + 1
		if not heldSlot[g] then return false end
	end
	return n >= 8
end

function S.Chain(classFile)
	local G, K = Polestar and Polestar.Guides, Polestar and Polestar.Compat
	if not (G and G.Peek and G.Get) then return nil end
	classFile = classFile or select(2, UnitClass("player"))
	if type(classFile) ~= "string" then return nil end
	local gid = "forever/class/" .. classFile:lower() .. "/dungeon-set-2"
	local okD, def = pcall(G.Get, gid)
	if not (okD and def) then return nil end
	local ok, steps, fresh = pcall(G.Peek, gid)
	if not (ok and type(steps) == "table") then return nil end
	local okP, player = pcall(K and K.GetPlayerInfo or function() end)
	local names = rawget(def, "names") or def.names
	local out = { gid = gid, title = plainText(def.title, names) or "Tier 0.5", steps = {}, done = 0 }
	for _, st in ipairs(steps) do
		local mine = not (okP and player and G.Matches) or G.Matches(st.only, player)
		if mine then
			local e = { title = plainText(st.title, names) or "", note = plainText(st.note, names), goals = {} }
			-- A step for while a quest is in your log: past once that quest is done.
			local past = false
			for _, p in ipairs(st.when or {}) do
				if p.k == "onquest" and not p.neg then
					for _, q in ipairs(p.q or {}) do if questDoneById(q) then past = true end end
				end
			end
			local all = true
			for _, g in ipairs(st.goals or {}) do
				if not (okP and player and G.Matches) or G.Matches(g.only, player) then
					local ge = goalOf(g, names)
					if ge then
						if ge.text then ge.text = plainText(ge.text, names) end
						e.goals[#e.goals + 1] = ge
						if not ge.done then all = false end
						if ge.group then e.group = math.max(e.group or 0, ge.group) end
						if g.map and not e.zone and C_Map and C_Map.GetMapInfo then
							local okM, info = pcall(C_Map.GetMapInfo, g.map)
							e.zone = okM and info and info.name or nil
						end
					end
				end
			end
			if #e.goals > 0 then
				e.finished = past or all
				out.steps[#out.steps + 1] = e
			end
		end
	end
	pcall(G.Unpeek, gid, fresh)
	-- The chain runs in order: a step before one that's done is done too
	-- (Mux's Frozen Ectoplasm and Fel Elemental Rod, their items handed in
	-- and gone, read 0/12 though the chain was finished past them).
	local lastDone = 0
	for i, e in ipairs(out.steps) do if e.finished then lastDone = i end end
	-- Every piece of your class's Tier 0.5 set yours (worn, bags, bank): the
	-- chain is done, whatever side steps its guide lists after the last.
	if S.HaveT05Set(classFile) then lastDone = #out.steps + 1 end
	for i = 1, math.min(lastDone - 1, #out.steps) do out.steps[i].finished = true end
	local nextAt
	for i, e in ipairs(out.steps) do
		if e.finished then out.done = out.done + 1; e.state = "done"
		elseif not nextAt then nextAt = i; e.state = "next"
		else e.state = "later" end
	end
	out.total = #out.steps
	out.nextAt = nextAt
	out.started = out.done > 0
	out.finished = out.total > 0 and out.done == out.total
	return out
end
