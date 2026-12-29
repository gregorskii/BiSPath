-- The Optimize button: for the target level, effort and kinds of content the
-- player picked, the best item per slot.
--
--   1. Candidates: every item in Polestar's Codex (quality green+) that
--      Polestar's ItemDB knows as gear the class wears at the target level.
--      Each is put in its slot's group, and per kind of content it can come
--      from, ranked roughly with Forever Leveling BiS's weights for the
--      target level (GetWeights): only to prune.
--   2. The best few per group are scored exactly by Forever Leveling BiS
--      (ScoreItem: its own score, as its tooltips show) and asked of
--      Polestar's Lookup.Sources for where they come from and how long that
--      takes (its effort estimate, in seconds).
--   3. Per slot: an item on one of the player's FLBiS wish lists or pinned
--      here wins its slot; else the best scoring item with a source the
--      player's content and effort allow. Blacklisted (FLBiS) and skipped
--      items, bosses and dungeons are out.
--
-- BP.Optimize(onProgress(frac, text), onDone(plan)); BP.LastPlan

local _, ns = ...
local BP = ns.BP

local PER_GROUP_CATEGORY = 6 -- rough-ranked items kept per group and content kind
local LIST_N = 5 -- a slot's BiS list as the BiS view fans it out: 1st to 5th
local CHOICE_N = 5 -- the Gear tab's swap list: the best 5 of each source, as FLBiS shows them
local CHOICE_SCAN = 30 -- items past the picks looked up for it, at most, per group
local WIDE_PER_KIND = 40 -- Swap to's wider list: rough-ranked items kept per group and source
local WIDE_N = 10 -- of those, the best shown per source in Swap to
local RAID_NEXT = 3 -- pre-raid plans: a slot's best raid gear, shown as what comes next
local QUEST_MIN_PCT = 2 -- the Quests tab leaves out rewards that gain less than this (% of what you wear)
-- Rep grinds off (Settings' content): a reputation this long to earn, or
-- Revered and up (Rockfury Bracers' Cenarion Circle), left out at any effort.
local GRIND_HOURS = 10
local GRIND_STANDING = 7 -- Revered
local EXACT_PER_GROUP = 10   -- items per group scored exactly and sourced
local BUDGET_MS = 8          -- work per frame
-- ...and per second, whatever the frame rate: Forever's client has a script
-- throttle (luaScriptBucketThrottle: 500 ms a second, a 1 s burst). Whether it
-- binds add-ons isn't known, so Optimize stays under it (8 ms a frame is 960
-- ms a second at 120 fps).
local SECOND_BUDGET_MS = 350

local DUNGEON_RUN, RAID_RUN = 2400, 7200 -- seconds, as Polestar's Lookup
-- A buy at the Auction House: the trip and the search.
BP.AUCTION_SECONDS = 600

---------------------------------------------------------------------------
-- Rough score: Polestar ItemDB stats x Forever Leveling BiS weights
---------------------------------------------------------------------------

local SCHOOL = { spFire = "firsplpwr", spFrost = "frosplpwr", spShadow = "shasplpwr", spArcane = "arcsplpwr", spNature = "natsplpwr", spHoly = "holsplpwr" }

local function rough(rec, w)
	local s = rec.stats or {}
	local t = 0
	for _, k in ipairs({ "str", "agi", "sta", "int", "spi", "armor" }) do t = t + (s[k] or 0) * (w[k] or 0) end
	t = t + (s.ap or 0) * (w.atkpwr or 0) + (s.rap or 0) * (w.rgdatkpwr or 0)
	t = t + (s.sp or 0) * math.max(w.splpwr or 0, w.spldmg or 0)
	t = t + (s.heal or 0) * (w.splheal or 0)
	for tok, key in pairs(SCHOOL) do t = t + (s[tok] or 0) * (w[key] or 0) end
	t = t + math.max(s.crit or 0, s.spellCrit or 0) * (w.critPct or 0)
	t = t + math.max(s.hit or 0, s.spellHit or 0) * (w.hitPct or 0)
	t = t + (s.mp5 or s.mpr or 0) * (w.manargn or 0) + (s.hp5 or s.hpr or 0) * (w.healthrgn or 0)
	t = t + (s.defense or 0) * (w.defrtng or 0) + (s.dodge or 0) * (w.dodgePct or 0) + (s.parry or 0) * (w.parryPct or 0)
	t = t + (s.block or 0) * (w.blockPct or 0) + (s.blockValue or 0) * (w.block or 0)
	if s.dps then
		local ranged = rec.inv == 15 or rec.inv == 26 or rec.inv == 25
		t = t + s.dps * ((ranged and w.rangedDps) or w.dps or 0)
	end
	return t
end
BP.RoughScore = rough -- (Zone.lua: a spec FLBiS hasn't a line for, by its weights)

---------------------------------------------------------------------------
-- Sources: content kind and effort
---------------------------------------------------------------------------

local function codex() return Polestar and Polestar.Codex end

local function instanceKind(key)
	local C = codex()
	local inst = key and C and C.Instance(key)
	if not inst then return nil end
	return inst.kind == "raid" and "raids" or "dungeons", inst
end

-- A boss out in the world (Taerar, Azuregos, Lord Kazzak): a raid's work,
-- not a mob to farm.
local function npcInstance(npcId)
	local C = codex()
	local npc = npcId and C and C.Npc(npcId)
	if npc and npc.instance then return instanceKind(npc.instance) end
	if npc and npc.boss then return "raids" end
end

-- An item you only get in a raid: every source of it a raid drop (the Eye of
-- C'Thun that starts The Savior of Kalimdor).
local function raidOnly(itemId)
	-- An enchanting material comes from disenchanting whatever drops the data
	-- lists (Greater Eternal Essence: Gri'lek's and Maexxna's): never raid-only.
	if itemId and BP.Forever and BP.Forever.DISENCHANT and BP.Forever.DISENCHANT[itemId] then return false end
	local C = codex()
	local it = itemId and C and C.Item(itemId)
	local raid = false
	for _, s in ipairs(it and it.sources or {}) do
		local k = (s.type == "drop") and (s.instance and instanceKind(s.instance) or npcInstance(s.npc)) or nil
		if k ~= "raids" then return false end
		raid = true
	end
	return raid
end
BP.RaidOnly = raidOnly

-- The kind of content a Codex source is, cheaply (no travel): for candidates.
local function sourceKind(src)
	if src.raidInst or src.raidRep then return "raids" end -- (RaidLoot.lua's rows)
	local t = src.type
	if t == "drop" then
		local kind = src.instance and instanceKind(src.instance) or npcInstance(src.npc)
		return kind or "farming"
	elseif t == "quest" then return "quests"
	elseif t == "object" then return "farming"
	elseif t == "craft" then return "crafting"
	elseif t == "vendor" or t == "gift" or t == "rep" then return "vendors"
	elseif t == "pvp" then return "pvp"
	elseif t == "auction" then return "auction"
	end
	return nil -- anything unknown: never offered
end

-- A quest's real kind: a quest whose objectives are inside a dungeon or raid
-- is that, with a run added to its effort; an elite objective marks a group.
local questKind
-- Where a quest is done: the dungeon or raid (Codex instance record) its
-- objectives are inside, else nil. What you already carry enough of doesn't
-- send you anywhere (a Tier 0.5 stage's Dungeon Set piece you have), nor a
-- material that comes from disenchanting; of the places left, the one most
-- objectives are in. The Checklist's quests to have before your runs.
-- tradeable: false leaves out items that can be traded (bind on equip, or
-- not at all, as the game says): the auction house sells them.
function BP.QuestInstance(questId, tradeable)
	local C = codex()
	local q = questId and C and C.Quest(questId)
	if not q then return nil end
	local F = BP.Forever
	local count, best, bestN = {}, nil, 0
	local function at(inst)
		if not inst then return end
		count[inst] = (count[inst] or 0) + 1
		if count[inst] > bestN then best, bestN = inst, count[inst] end
	end
	for _, o in ipairs(q.objectives or {}) do
		if o.type == "kill" and o.id then
			local npc = C.Npc(o.id)
			if npc and npc.instance then local _, inst = instanceKind(npc.instance); at(inst) end
		elseif o.type == "item" and o.id and not (F and F.DISENCHANT and F.DISENCHANT[o.id]) then
			local Count = (C_Item and C_Item.GetItemCount) or GetItemCount
			local okC, n = pcall(Count or function() return 0 end, o.id, true)
			local Bind = tradeable == false and Polestar and Polestar.Compat and Polestar.Compat.ItemBinding
			local okB, bind = pcall(Bind or function() end, o.id)
			local sold = okB and (bind == 0 or bind == 2)
			if not sold and not (okC and type(n) == "number" and n >= (o.count or 1)) then
				local it = (F and F.Patch and F.Patch(o.id)) or C.Item(o.id) -- (raids Forever lacks left out)
				for _, s in ipairs(it and it.sources or {}) do
					if s.type == "drop" then
						local inst
						if s.instance then _, inst = instanceKind(s.instance) else _, inst = npcInstance(s.npc) end
						if inst then at(inst); break end
					end
				end
			end
		end
	end
	return best
end

function questKind(questId)
	local C = codex()
	local q = questId and C and C.Quest(questId)
	if not q then return "quests", 0, false end
	local kind, extra, group, where = "quests", 0, false, nil
	for _, o in ipairs(q.objectives or {}) do
		if o.type == "kill" and o.id then
			local npc = C.Npc(o.id)
			if npc then
				if npc.elite then group = true end
				local k, inst = nil, nil
				if npc.instance then k, inst = instanceKind(npc.instance) end
				if k then kind, where = k, inst end
			end
		elseif o.type == "item" and o.id then
			local it = C.Item(o.id)
			for _, s in ipairs(it and it.sources or {}) do
				if s.type == "drop" then
					local k, inst
					if s.instance then k, inst = instanceKind(s.instance) else k, inst = npcInstance(s.npc) end
					if k then kind, where = k, inst end
					local npc = s.npc and C.Npc(s.npc)
					if npc and npc.elite then group = true end
				end
			end
		end
	end
	if kind == "dungeons" then extra = DUNGEON_RUN elseif kind == "raids" then extra = RAID_RUN end
	if group and kind == "quests" and BP.QuestSolo(questId) then group = false end
	return kind, extra, group, where
end

-- The dungeon a quest of a chain takes you into, or nil: its objectives
-- (BP.QuestInstance, leaving out what the auction house sells), its giver or
-- turn-in standing inside one (Holy Bologna's Lorekeeper, in Dire Maul's
-- library), or the dungeon drop it starts from when that can't be bought
-- (Dire Maul's class books). Raids are the raid checks' business.
local stepCache = {}
local function stepDungeon(q)
	if type(q) == "number" then q = codex() and codex().Quest(q) end
	if type(q) ~= "table" or not q.id then return nil end
	if stepCache[q.id] ~= nil then return stepCache[q.id] or nil end
	local C = codex()
	local inst = BP.QuestInstance(q.id, false)
	local function inside(npcs)
		local where
		for _, id in ipairs(type(npcs) == "table" and npcs or {}) do
			local npc = C.Npc(id)
			local k, i = nil, nil
			if npc and npc.instance then k, i = instanceKind(npc.instance) end
			if k ~= "dungeons" then return nil end -- one outside will do
			where = where or i
		end
		return where
	end
	inst = inst or inside(type(q.start) == "table" and q.start.npc) or inside(type(q["end"]) == "table" and q["end"].npc)
	if not inst then
		local K = Polestar and Polestar.Compat
		for _, id in ipairs(type(q.start) == "table" and type(q.start.item) == "table" and q.start.item or {}) do
			local okB, bind = pcall(K and K.ItemBinding or function() end, id)
			local Count = (C_Item and C_Item.GetItemCount) or GetItemCount
			local okC, n = pcall(Count or function() return 0 end, id, true)
			local held = okC and type(n) == "number" and n > 0
			if not held and not (okB and (bind == 0 or bind == 2)) then
				local it = C.Item(id)
				for _, src in ipairs(it and it.sources or {}) do
					local k, i
					if src.type == "drop" then
						if src.instance then k, i = instanceKind(src.instance) else k, i = npcInstance(src.npc) end
					end
					if k == "dungeons" then inst = i; break end
				end
			end
			if inst then break end
		end
	end
	if inst and inst.kind == "raid" then inst = nil end
	stepCache[q.id] = inst or false
	return inst
end
BP.StepDungeon = stepDungeon

-- A quest done with a group: the game's own tag (Elite or Group, tag 1),
-- else Forever.lua's ELITE_QUESTS. The game answers for quests it has seen
-- (in your log, or cached), so the table covers the rest.
-- Soloed at your level (Forever.lua's F.SOLO_QUESTS): its elite needs no group.
function BP.QuestSolo(questId)
	local F = BP.Forever
	local at = F and F.SOLO_QUESTS and questId and F.SOLO_QUESTS[questId]
	return at ~= nil and (UnitLevel and UnitLevel("player") or 0) >= at
end

function BP.QuestElite(questId)
	local F = BP.Forever
	if F and F.ELITE_QUESTS and F.ELITE_QUESTS[questId] then return true end
	local get = C_QuestLog and C_QuestLog.GetQuestTagInfo
	if get then
		local ok, info = pcall(get, questId)
		if ok and type(info) == "table" and info.tagID == 1 then return true end
	end
	return false
end

-- The whole chain's time, quest by quest, at Polestar's own rates (its
-- Lookup.KillSeconds for kills; a minute an item, half a minute an object, two
-- for anything else). Polestar's estimate for a quest reward counts the reward
-- quest's objectives but only a flat ten minutes for each earlier quest still
-- open: a chain step like "Mountain of Bones" (426 bones) then looked like
-- minutes. Cached per quest for the session.
local QUEST_BASE, QUEST_OBJECT, QUEST_EVENT = 300, 30, 120
local chainCache, chainReps, chainFlags = {}, {}, {}
function BP.ClearChainCache()
	chainCache, chainReps, chainFlags, stepCache = {}, {}, {}, {}
	if BP._onChainClear then BP._onChainClear() end -- (sources judged from them: the session caches below)
end
BP.On("LOGIN", function()
	local f = CreateFrame("Frame")
	pcall(f.RegisterEvent, f, "QUEST_TURNED_IN")
	pcall(f.RegisterEvent, f, "PLAYER_LEVEL_UP")
	pcall(f.RegisterEvent, f, "UPDATE_FACTION")
	f:SetScript("OnEvent", function() BP.ClearChainCache() end)
end)
-- The character's standing with a faction (1 Hated .. 8 Exalted), by Polestar's
-- Compat, else the client.
local function standing(faction)
	local K = Polestar and Polestar.Compat
	if K and K.GetFactionStanding then
		local ok, v = pcall(K.GetFactionStanding, faction)
		if ok and tonumber(v) then return tonumber(v) end
	end
	if GetFactionInfoByID then
		local _, _, st = GetFactionInfoByID(faction)
		if st then return st end
	end
	return 4 -- Neutral, as Polestar assumes
end
BP.Standing = standing

local REP_STANDING = 14400 -- Polestar's own: four hours a standing to climb

-- Travel between a chain's places: Polestar's direct estimate (running in a
-- straight line; another continent, an hour), held to what flights and boats
-- make of it. Not the route planner: a plan judges hundreds of chains.
local LEG_SAME_MAX, LEG_CROSS = 900, 1500
local function legSeconds(from, to)
	if not (from and to) or (from.map == to.map and from.x == to.x and from.y == to.y) then return 0 end
	local L = Polestar and Polestar.Lookup
	local ok, t = false, nil
	if L and L.Travel then ok, t = pcall(L.Travel, from, to, true) end
	if not (ok and type(t) == "number") then
		return from.map == to.map and 0 or LEG_SAME_MAX
	end
	local K = Polestar and Polestar.Compat
	local cross = false
	if K and K.MapToWorld then
		local c1 = K.MapToWorld(from.map, from.x, from.y, from.f)
		local c2 = K.MapToWorld(to.map, to.x, to.y, to.f)
		cross = c1 and c2 and c1 ~= c2 or false
	end
	if cross then return LEG_CROSS end
	return math.min(t, LEG_SAME_MAX)
end

-- The spawn of a list nearest a point: on its map if any, else the first.
local function spawnNear(spawns, at)
	if type(spawns) ~= "table" or not spawns[1] then return nil end
	if at then
		for _, sp in ipairs(spawns) do if sp.map == at.map then return sp end end
	end
	return spawns[1]
end

-- An item objective: kills for its best drop (at its chance), an object's
-- clicks, nothing when the quest hands it over; -> seconds, where, known.
local ITEM_UNKNOWN = 600 -- an item no data places (a snapshot, a found thing)
-- Gear a quest takes that you already have (the Devout Crown, for Saving the
-- Best for Last): no time to get it. Watched, so a loot or a sale redoes the chains.
local heldGear = {} -- id -> { n = how many the quest wants, held = you had them }
local function holdsGear(id, n)
	local IDB = Polestar and Polestar.ItemDB
	local it = IDB and IDB.Get and IDB.Get(id)
	if not (it and BP.INV_GROUP[it.inv] and BP.Holding) then return false end
	local held = BP.Holding(id) >= n
	heldGear[id] = { n = n, held = held }
	return held
end
BP.On("LOGIN", function()
	local f = CreateFrame("Frame")
	pcall(f.RegisterEvent, f, "BAG_UPDATE_DELAYED")
	pcall(f.RegisterEvent, f, "PLAYER_EQUIPMENT_CHANGED")
	f:SetScript("OnEvent", function()
		for id, h in pairs(heldGear) do
			if (BP.Holding(id) >= h.n) ~= h.held then BP.ClearChainCache(); heldGear = {}; return end
		end
	end)
end)

local function itemObjective(C, L, o, q, level, at)
	local n = o.count or 1
	if o.id and holdsGear(o.id, n) then return 0, nil, true end
	local item = o.id and C.Item(o.id)
	local best, where
	for _, src in ipairs(item and item.sources or {}) do
		if src.type == "quest" and src.quest == q.id then return 0, nil, true end
		if src.type == "drop" and src.npc and (src.chance or 0) > 0 then
			local npc = C.Npc(src.npc)
			local per = (L.KillSeconds and L.KillSeconds(npc and npc.level, level, npc and npc.elite)) or 40
			local t = n * per * 100 / math.min(src.chance, 100)
			if not best or t < best then best, where = t, npc and spawnNear(npc.spawns, at) end
		elseif src.type == "object" and src.object then
			local t = n * QUEST_OBJECT * 100 / math.min((src.chance and src.chance > 0) and src.chance or 100, 100)
			local obj = C.Object and C.Object(src.object)
			if not best or t < best then best, where = t, obj and spawnNear(obj.spawns, at) end
		end
	end
	if best then return best, where, true end
	return n * ITEM_UNKNOWN, nil, false
end

-- The whole chain, quest by quest: travel from each giver to its objective and
-- on to its turn-in and the next giver; kills at Polestar's rates; items by
-- their drop chances; the standings it wants (see RepGates). -> seconds,
-- needs, flags { hostile, unverified, rough, quests }.
local function chainSeconds(questId)
	if chainCache[questId] ~= nil then return chainCache[questId], chainReps[questId], chainFlags[questId] end
	local C, L = codex(), Polestar and Polestar.Lookup
	if not (C and L and L.QuestChain) then return 0 end
	local okP, p = pcall(L.PlayerInfo)
	local ok, order = pcall(L.QuestChain, questId, okP and p or nil)
	local level = UnitLevel("player") or 1
	local G = BP.RepGates
	local total, reps, flags = 0, nil, { quests = 0, steps = {} }
	local at -- where the last step left you
	for _, q in ipairs(ok and type(order) == "table" and order or {}) do
		if type(q) == "number" then q = C.Quest(q) end
		if type(q) == "table" then
			local t0 = total
			total = total + QUEST_BASE
			flags.quests = flags.quests + 1
			-- A step that starts from, asks for, or kills something only a raid
			-- has: the chain is raid content, whatever its reward quest asks.
			-- One Forever doesn't have at all (a raid it lacks): the chain can't be done.
			local F = BP.Forever
			for _, id in ipairs(type(q.start) == "table" and type(q.start.item) == "table" and q.start.item or {}) do
				if F and F.ItemGone(id) then flags.gone = true end
				if raidOnly(id) then flags.raid = true end
			end
			for _, o in ipairs(q.objectives or {}) do
				if F and ((o.type == "kill" and F.NpcGone(o.id)) or (o.type == "item" and F.ItemGone(o.id))) then flags.gone = true end
				if (o.type == "kill" and npcInstance(o.id) == "raids") or (o.type == "item" and raidOnly(o.id)) then flags.raid = true end
				-- An elite to kill on the way: a group may be needed.
				if o.type == "kill" and o.id and not flags.elite and not BP.QuestSolo(q.id) then
					local npc = C.Npc(o.id)
					if npc and npc.elite and not npc.instance then flags.elite = q.title or true; flags.eliteId = q.id end
				end
			end
			-- An escort or event to see through (In Dreams): its NPC may be busy
			-- with another group, and there's no rushing it.
			if not flags.escort and q.id then
				for _, o in ipairs(q.objectives or {}) do
					if o.type == "event" then flags.escort = q.title or true; flags.escortId = q.id; break end
				end
			end
			-- Or a quest the game tags Elite, or Forever.lua knows is (Ve'han's Fall).
			if not flags.elite and q.id and BP.QuestElite(q.id) and not BP.QuestSolo(q.id) then flags.elite = q.title or true; flags.eliteId = q.id end
			-- A step done inside a dungeon (Nekrum's Medallion, from Zul'Farrak, on
			-- the way to Saving Sharpbeak): the whole chain needs that run.
			if q.id and not flags.dungeon then
				local inst = stepDungeon(q)
				if inst then flags.dungeon = { key = inst.key, name = inst.name, quest = q.title, id = q.id } end
			end
			-- Standings the chain wants: a stage's own (Brutal Politics: the
			-- Magram), the reward quest's too, and its givers' and turn-ins'
			-- (Ursolan's Blackmaw). One per faction, the highest; counted below
			-- as the reputation still to earn, not Polestar's four hours a standing.
			if G then
				for _, ends in ipairs({ q.start, q["end"] }) do
					for _, id in ipairs(type(ends) == "table" and ends.npc or {}) do G.Watch[id] = true end
				end
				local needs, hostile = G.QuestGates(q)
				for _, n in ipairs(needs) do n.quest, n.questTitle = q.id, q.title end
				if needs[1] then reps = G.Merge(reps or {}, needs) end
				if hostile then flags.hostile = flags.hostile or hostile end
				if G.Unverified(q) then flags.unverified = flags.unverified or q.title end
			end
			-- To its giver (from the last turn-in; the first is the route's).
			if L.QuestEnd then
				local okG, giver = pcall(L.QuestEnd, q.start, at)
				if okG and giver and giver.spawn then
					if at then total = total + legSeconds(at, giver.spawn) end
					at = giver.spawn
				end
			end
			for _, o in ipairs(q.objectives or {}) do
				local n = o.count or 1
				local where
				if o.type == "kill" then
					local npc = o.id and C.Npc(o.id)
					local per = (L.KillSeconds and L.KillSeconds(npc and npc.level, level, npc and npc.elite)) or 40
					total = total + n * per
					where = npc and spawnNear(npc.spawns, at)
				elseif o.type == "item" then
					local t, w, known = itemObjective(C, L, o, q, level, at)
					total, where = total + t, w
					if not known then flags.rough = flags.rough or q.title end
				elseif o.type == "object" then
					total = total + n * QUEST_OBJECT
					local obj = o.id and C.Object and C.Object(o.id)
					where = obj and spawnNear(obj.spawns, at)
				else total = total + QUEST_EVENT end
				if where then
					if at then total = total + legSeconds(at, where) end
					at = where
				end
			end
			if L.QuestEnd then
				local okE, finish = pcall(L.QuestEnd, q["end"], at)
				if okE and finish and finish.spawn then
					if at then total = total + legSeconds(at, finish.spawn) end
					at = finish.spawn
				end
			end
			-- This step's time, so picks sharing a chain count it once.
			if q.id then flags.steps[q.id] = total - t0 end
		end
	end
	for _, n in ipairs(reps or {}) do total = total + (n.seconds or 0) end
	chainCache[questId], chainReps[questId], chainFlags[questId] = total, reps, flags
	return total, reps, flags
end
BP.ChainSeconds = chainSeconds

-- Reputations earned only inside a raid: Zandalar Tribe (Zul'Gurub),
-- Brood of Nozdormu (Ahn'Qiraj), Hydraxian Waterlords (Molten Core).
local RAID_REP = { [270] = true, [910] = true, [749] = true }

-- The faction an item's vendor asks a standing with (Codex: item.repFaction),
-- or the faction of a reputation source.
local function repFaction(row, itemId)
	local src = row.src or {}
	if src.faction then return src.faction end
	local C = codex()
	local item = itemId and C and C.Item(itemId)
	if item and item.repFaction then return item.repFaction end
	local L = Polestar and Polestar.Lookup
	if L and L.PurchaseRep and item then
		local ok, f = pcall(L.PurchaseRep, item, src.npc)
		if ok then return f end
	end
end

-- Luck is not a plan: a drop, chest or container whose chance is below this
-- (in percent) is left out. Random world chests ("Solid Chest") and world-drop
-- BoEs sit far below it; Polestar would also assume 50% for a chest and 10%
-- for a mob when it knows no chance, which makes them look like minutes.
local MIN_CHANCE = 1
local RESPAWN_SECONDS = 300 -- a named mob's respawn, about five minutes
-- A quest out in the world with elites to kill: finding a group, or clearing
-- them solo with care, takes time Polestar's kill formula doesn't count.
local GROUP_SECONDS = 1800
BP.MIN_CHANCE = MIN_CHANCE

local OK_WHY = { level = true, profession = true, reputation = true, skill = true }

-- Crafts. Polestar counts 45 seconds a skill point and ten minutes to take up
-- a profession; with the materials to find, leveling one runs far longer.
-- Ours, rough: two and a half minutes a point (about 12 h from 1 to 300).
-- Skill-ups are a grind like a reputation: earned once for every craft of
-- that profession.
local PS_SKILL_POINT, PS_PROFESSION_LEARN = 45, 600
local SKILL_SECONDS = 150
BP.SKILL_SECONDS = SKILL_SECONDS
-- A craft from a profession you don't have and can't take up: someone who has
-- it makes it (you bring the reagents, or it's on the Auction House). Their
-- pattern hunt and skill-ups aren't yours.
local CRAFTER_SECONDS = 1800

-- The skill-ups a craft wants from where you stand: Polestar's seconds for
-- them, ours, and { key, line, profession, rank, need, seconds } (nil when none).
local function skillPart(src)
	local K = Polestar and Polestar.Compat
	local line, need = src.skillLine, src.skill or 0
	if not (line and K and K.GetSkillRank) then return 0, 0, nil end
	local ok, rank = pcall(K.GetSkillRank, line)
	local ps, have
	if ok and rank then
		if need <= rank then return 0, 0, nil end
		ps, have = (need - rank) * PS_SKILL_POINT, rank
	else
		ps, have = PS_PROFESSION_LEARN + math.max(need, 1) * PS_SKILL_POINT, 0
	end
	local ours = (need - have) * SKILL_SECONDS + (have == 0 and PS_PROFESSION_LEARN or 0)
	return ps, ours, { key = "prof:" .. tostring(line), line = line, rank = have, need = need, seconds = ours }
end
BP.SkillPart = skillPart

-- A Lookup.Sources row -> { kind, seconds, group, label, row } or nil when the
-- character can never use it.
-- Polestar records only the first reason a source is blocked: one blocked
-- for level first never gets its faction, race or class checked. Check them
-- here for every source, whatever Polestar says.
local function player()
	local L = Polestar and Polestar.Lookup
	local ok, p = pcall(L.PlayerInfo)
	return ok and p or nil
end

local function npcSideOK(npcId, p)
	local C = codex()
	local npc = npcId and C and C.Npc(npcId)
	if not npc then return true end
	-- Only ever standing in the other faction's capital: hostile, whatever its
	-- faction flag says (Polestar's data marks some city vendors "AH": Lady
	-- Palanseer, Orgrimmar's officer quartermaster).
	local bad = BP.EnemyCapitals()
	local spawns = type(npc.spawns) == "table" and npc.spawns or {}
	if #spawns > 0 then
		local elsewhere = false
		for _, sp in ipairs(spawns) do
			if not bad[sp.map] then elsewhere = true; break end
		end
		if not elsewhere then return false end
	end
	local code = npc.faction
	if type(code) ~= "string" or code == "AH" or not (p and p.code) then return true end
	return code:find(p.code, 1, true) ~= nil
end

-- The PvP vendors (the rank quartermasters in Stormwind and Orgrimmar, and
-- the battleground mark vendors). Forever's honor gear ("Premier Grand
-- Marshal's ...": honor and battleground marks, no rank) is in the Codex as a
-- plain vendor row with no price, so the vendor is what gives it away.
local PVP_VENDORS = {
	[12777] = true, [12781] = true, [12782] = true, [12783] = true, [12784] = true, [12785] = true, [12805] = true, -- Alliance
	[12792] = true, [12793] = true, [12794] = true, [12795] = true, [12796] = true, [12799] = true, [14581] = true, -- Horde
	[15350] = true, [15351] = true, -- battleground marks
}
BP.PVP_VENDORS = PVP_VENDORS
-- Honor gear's time, rough: its honor and marks are hours of battlegrounds.
-- Climbing a rank earns honor as you go, so gear behind a rank adds only the
-- trip to the vendor on top of the climb.
local HONOR_GEAR_SECONDS = 10 * 3600
BP.HONOR_GEAR_SECONDS = HONOR_GEAR_SECONDS

-- Forever's Premier gear: Honor and battleground marks by slot (Wowhead
-- Forever's vendor data, Captain Dirgehammer and Captain O'Neal, 2026-12-09).
-- inv type -> honor, marks, the mark's item. The rank 14 weapons: two-handers
-- 22,500 and 20 Alterac Valley marks; one-handers and ranged 12,000, shields
-- and off-hands 10,500, both with 10 Darkspear Islands marks.
local MARK = { AV = 20560, AB = 20559, WSG = 20558, DI = 274895 }
local MARK_NAME = { [20560] = "Alterac Valley", [20559] = "Arathi Basin", [20558] = "Warsong Gulch", [274895] = "Darkspear Islands" }
local PREMIER = {
	[1] = { 9000, 15, MARK.AV }, [5] = { 9350, 15, MARK.AB }, [20] = { 9350, 15, MARK.AB }, [7] = { 9000, 15, MARK.WSG },
	[3] = { 6350, 10, MARK.AB }, [6] = { 6000, 10, MARK.AB }, [10] = { 7500, 10, MARK.WSG }, [9] = { 4500, 10, MARK.WSG },
	[8] = { 7500, 10, MARK.DI }, [16] = { 4500, 10, MARK.AB },
}
local PREMIER_WEAPON = {
	[17] = { 22500, 20, MARK.AV },
	[13] = { 12000, 10, MARK.DI }, [21] = { 12000, 10, MARK.DI }, [15] = { 12000, 10, MARK.DI }, [25] = { 12000, 10, MARK.DI }, [26] = { 12000, 10, MARK.DI },
	[14] = { 10500, 10, MARK.DI }, [22] = { 10500, 10, MARK.DI }, [23] = { 10500, 10, MARK.DI },
}
-- Rough rates, a battleground an average twenty minutes: honor an hour, and
-- marks (3 a win, 1 a loss).
BP.HONOR_PER_HOUR, BP.MARKS_PER_HOUR = 2500, 6

local function honorHeld()
	local CI = C_CurrencyInfo
	if not (CI and CI.GetCurrencyInfo) then return 0 end
	local ok, info = pcall(CI.GetCurrencyInfo, 1792)
	return (ok and type(info) == "table" and info.quantity) or 0
end

-- A Premier piece's honor and marks, less what you hold: seconds and a note,
-- or nil when it isn't one (its slot or name unknown).
local function premierCost(itemId, rank14)
	local IDB = Polestar and Polestar.ItemDB
	local it = IDB and IDB.Get and IDB.Get(itemId)
	local c = it and (rank14 and PREMIER_WEAPON or PREMIER)[it.inv]
	if not c then return nil end
	local honor, marks, mark = c[1], c[2], c[3]
	local Count = (C_Item and C_Item.GetItemCount) or GetItemCount
	local okM, haveMarks = pcall(Count or function() return 0 end, mark, true)
	haveMarks = (okM and type(haveMarks) == "number") and haveMarks or 0
	local haveHonor = honorHeld()
	local h = math.max(0, honor - haveHonor) / BP.HONOR_PER_HOUR
	local m = math.max(0, marks - haveMarks) / BP.MARKS_PER_HOUR
	local note = honor .. " Honor and " .. marks .. " " .. MARK_NAME[mark] .. " marks"
		.. ((haveHonor > 0 or haveMarks > 0) and (" (you have " .. haveHonor .. " Honor, " .. haveMarks .. " marks)") or "")
		.. ": about " .. BP.HONOR_PER_HOUR .. " Honor and " .. BP.MARKS_PER_HOUR .. " marks an hour of battlegrounds (rough)"
	return math.floor(math.max(h, m) * 3600) + 300, note
end
BP.PremierCost = premierCost

-- The rank Forever's honor gear asks for: the Premier Grand Marshal's and
-- High Warlord's weapons need rank 14; the blue Premier sets, honor alone.
local function premierRank(itemId)
	local C = codex()
	local ok, name = false, nil
	if C and C.Name then ok, name = pcall(C.Name, "item", itemId) end
	if not (ok and type(name) == "string") then return nil end
	if name:find("^Premier Grand Marshal's") or name:find("^Premier High Warlord's") then return 14 end
	return nil
end
BP.PremierRank = premierRank

-- PvP gear: "rank" for an item the Codex lists with a PvP rank source (its
-- vendor sells it only at that rank, so none of its other sources count),
-- "honor" for one a PvP vendor sells for honor without a rank, or false.
-- Battleground reputations: Arathi Basin's (League of Arathor, Defilers),
-- Alterac Valley's (Stormpike, Frostwolf), Warsong Gulch's (Silverwing,
-- Warsong Outriders). Their rewards are PvP's, earned in battlegrounds.
local BG_FACTIONS = { [509] = true, [510] = true, [729] = true, [730] = true, [889] = true, [890] = true }
local function isPvpItem(itemId)
	local C = codex()
	local rec = itemId and C and C.Item(itemId)
	local honor = false
	for _, src in ipairs(rec and rec.sources or {}) do
		if src.type == "pvp" then return "rank" end
		if src.type == "vendor" and PVP_VENDORS[src.npc] then honor = "honor" end
		if not honor and src.type == "rep" and BG_FACTIONS[src.faction] then honor = "bgrep" end
	end
	return honor
end
BP.IsPvpItem = isPvpItem

-- NPCs who are only there during an event: the Darkmoon Faire (its vendors
-- stand on the Faire grounds of Elwynn Forest and Mulgore in its week only)
-- and the holidays. Polestar's data has no event flag, but their titles say it
-- ("Darkmoon Faire Exotic Goods"): a source behind one is never planned.
local EVENT_TITLES = {
	"darkmoon faire", "lunar festival", "love is in the air", "noblegarden", "children's week",
	"midsummer", "brewfest", "hallow's end", "harvest festival", "pilgrim", "winter veil", "feast of winter veil",
}
-- -> "faire" (a Darkmoon Faire NPC), "holiday", or false.
local function eventNpc(npcId)
	local C = codex()
	local npc = npcId and C and C.Npc(npcId)
	local title = npc and npc.subName
	if type(title) ~= "string" then return false end
	title = title:lower()
	for _, word in ipairs(EVENT_TITLES) do
		if title:find(word, 1, true) then return (word == "darkmoon faire") and "faire" or "holiday" end
	end
	return false
end

-- An event NPC a source may still use: the Faire's, while Faire is switched on.
local function eventAllowed(kind)
	return not kind or (kind == "faire" and BP.Settings().content.faire)
end
BP.EventNpc = eventNpc

local BLOCKS = { faction = true, race = true, class = true }
local function rowFitsCharacter(row, p)
	local src = row.src or {}
	if row.type == "quest" then
		local C, L = codex(), Polestar.Lookup
		local q = src.quest and C and C.Quest(src.quest)
		if q and L.QuestBlock and p then
			local ok, why = pcall(L.QuestBlock, q, p)
			if ok and BLOCKS[why] then return false end
		end
		-- Every giver hostile (and no object starts it): not for you.
		local starts = q and type(q.start) == "table" and q.start or nil
		if starts and type(starts.npc) == "table" and #starts.npc > 0 and not (starts.object and #starts.object > 0) then
			local friendly = false
			for _, id in ipairs(starts.npc) do
				if npcSideOK(id, p) then friendly = true; break end
			end
			if not friendly then return false end
		end
	elseif src.npc and not npcSideOK(src.npc, p) then
		return false
	end
	return true
end

local function judgeRowRaw(row, target, bl, itemId, p)
	-- PvP rank gear comes only through its rank (the "pvp" source), and only
	-- with PvP switched on; its vendor's own row is not a way to get it.
	local pvpItem = isPvpItem(itemId)
	-- Honor gear: PvP, bought with honor and marks, never a plain vendor buy.
	if pvpItem == "honor" and row.type == "vendor" and row.src and PVP_VENDORS[row.src.npc] then
		if not rowFitsCharacter(row, p) then return nil end
		local rank = premierRank(itemId)
		local rankNeed = rank and BP.PvPNeed(rank)
		local secs, note = premierCost(itemId, rank == 14)
		-- Behind a rank, the climb earns the honor as it goes: the climb and the trip.
		local seconds = rankNeed and (rankNeed.seconds + 300) or secs or HONOR_GEAR_SECONDS
		return { kind = "pvp", seconds = seconds, honor = true, honorNote = note,
			rank = rank, rankNeed = rankNeed, row = row }
	end
	-- (a battleground reputation's reward: its quartermaster and standing, judged
	-- as any reputation's, then filed under PvP in judgeRow)
	if pvpItem and pvpItem ~= "bgrep" and row.type ~= "pvp" then return nil end
	if row.type == "pvp" then
		if row.available == false and BLOCKS[row.why] then return nil end
		if not rowFitsCharacter(row, p) then return nil end
		local need = (row.src and row.src.rank) or 0
		-- The rank's points, not Polestar's flat 20 h; shared like a reputation.
		local rankNeed = BP.PvPNeed(need)
		return { kind = "pvp", seconds = rankNeed and (rankNeed.seconds + 300) or 300, rank = need, rankNeed = rankNeed, row = row }
	end
	if row.available == false and not OK_WHY[row.why] then return nil end
	if not rowFitsCharacter(row, p) then return nil end
	if row.src and row.src.npc and not eventAllowed(eventNpc(row.src.npc)) then return nil end
	if row.type == "quest" and row.src and row.src.quest then
		local C = codex()
		local q = C and C.Quest(row.src.quest)
		local starts = q and type(q.start) == "table" and q.start.npc
		if type(starts) == "table" and #starts > 0 then
			local everyday = false
			for _, id in ipairs(starts) do if eventAllowed(eventNpc(id)) then everyday = true; break end end
			if not everyday then return nil end
		end
	end
	if row.why == "level" and target <= (UnitLevel("player") or 1) then return nil end
	local src = row.src or {}
	if src.npc and bl.boss[src.npc] then return nil end
	local kind, extra, group
	extra, group = 0, false
	local bundle -- { key, name, runSec, p, base }: runs shared with other picks
	local repNeeds -- standings a quest chain's stages want first
	local unverified -- a quest of the chain new in Forever, its gates unknown
	local roughStep -- a quest of the chain asks for an item no data places
	local guessChance -- a Forever raid's drop whose chance no data has (counted as 10%)
	local rollLuck -- a random-roll item's drop: only some drops are the roll wanted
	local dropPct -- a raid drop's chance a kill, in % (10 when no data has it: guessChance)
	local chainQuests -- quests in the chain, the reward's included
	local chainSteps -- { [questId] = seconds }: the chain's steps inside this source's time
	local escortStep, escortId -- the chain's first escort or event step (the quest's title, id)
	local dungeonStep, eliteStep, eliteId -- the chain's first step in a dungeon ({ key, name, quest, id }), and its first elite (the quest's title, id)
	local skillNeed -- a craft's skill-ups, shared per profession
	local viaCrafter -- a craft someone else makes for you
	-- Polestar's time for the source; its reputation part is redone below.
	local base = row.effort or 0
	if row.type == "quest" then
		local where
		kind, extra, group, where = questKind(src.quest)
		-- Every quest of the chain counted, not ten minutes for each earlier one.
		local chain, reps, flags = 0, nil, nil
		-- A quest through content Forever lacks (an Ahn'Qiraj ring's upgrade): not a way.
		if src.quest and BP.Forever and BP.Forever.QuestGone(src.quest) then return nil end
		if src.quest then chain, reps, flags = chainSeconds(src.quest) end
		-- An NPC of the chain you found hostile, standing unknown: not a plan;
		-- nor a chain through content Forever doesn't have.
		if flags and (flags.hostile or flags.gone) then return nil end
		-- A step only a raid gives, or a standing only a raid earns: a raid's.
		local raidRep = false
		for _, n in ipairs(reps or {}) do if RAID_REP[n.faction] then raidRep = true end end
		if kind ~= "raids" and ((flags and flags.raid) or raidRep) then kind, extra, where = "raids", RAID_RUN, nil end
		-- An earlier step in a dungeon makes the chain a dungeon's; an elite on
		-- the way, a group's.
		if kind == "quests" and flags and flags.dungeon then kind, extra, where = "dungeons", DUNGEON_RUN, flags.dungeon end
		if flags and flags.elite and kind == "quests" then group = true end
		dungeonStep = flags and flags.dungeon and BP.DataCopy(flags.dungeon) or nil
		eliteStep = flags and flags.elite or nil
		eliteId = flags and flags.eliteId or nil
		escortStep = flags and flags.escort or nil
		escortId = flags and flags.escortId or nil
		-- Polestar's own four hours a standing for the reward quest's gate: the
		-- chain counts the real reputation to earn instead.
		local q = src.quest and codex() and codex().Quest(src.quest)
		if row.why == "reputation" and q and q.repFaction and q.repStanding then
			local have = standing(q.repFaction)
			if have < q.repStanding then base = math.max(0, base - (q.repStanding - have) * REP_STANDING) end
		end
		local runSec = extra
		local errands = chain > base and (chain - base) or 0
		extra = extra + errands
		repNeeds = reps
		unverified = flags and flags.unverified
		roughStep = flags and flags.rough
		chainQuests = flags and flags.quests
		if errands > 0 and flags and flags.steps and next(flags.steps) then chainSteps = flags.steps end
		if where and runSec > 0 then
			-- The quest's dungeon run is shared; its own errands (the chain) are not.
			bundle = { key = "i:" .. tostring(where.key), name = where.name, runSec = runSec, p = 1, base = base + errands }
		end
	elseif row.type == "drop" then
		local k, inst
		if src.raidInst then k, inst = "raids", src.raidInst -- a Forever raid's (RaidLoot.lua)
		elseif row.instance then k, inst = instanceKind(row.instance) else k, inst = npcInstance(src.npc) end
		if inst and inst.name and bl.dungeon[inst.name] then return nil end
		-- Out in the world, a drop with no known chance gets Polestar's 10%
		-- guess: a BoE world drop at a fraction of a percent would look like
		-- minutes of farming. Leave those out.
		-- Out in the world the chance must be known; anywhere, it must not be luck.
		if not inst and (src.chance or 0) <= 0 then return nil end
		if src.chance and src.chance > 0 and src.chance < MIN_CHANCE then return nil end
		kind = k or "farming"
		local chance = (src.chance and src.chance > 0) and math.min(src.chance, 100) or 10
		-- A random-roll item (Tearfall Bracers "of Shadow Wrath"): the plan counts
		-- its best roll, so only that share of its drops counts.
		local rec = BP.ItemRec and BP.ItemRec(itemId)
		if rec and not rec.flb and BP.RollFree(rec) then -- (Forever's raid loot: no rolls)
			chance = chance * BP.ROLL_SHARE
			rollLuck = true
		end
		if inst then
			-- A raid's drop is shared with the raid: of those you want, you can
			-- count on 1 in LootShare (DKP, a roll; Settings' Raid loot).
			local share = (inst.kind == "raid" and BP.RaidLoot) and BP.RaidLoot.LootShare() or 1
			bundle = { key = "i:" .. tostring(inst.key), name = inst.name, runSec = (inst.kind == "raid") and RAID_RUN or DUNGEON_RUN, p = chance / 100 / share, base = 0 }
			if inst.kind == "raid" then dropPct = chance end
			if not (src.chance and src.chance > 0) and src.flb then guessChance = true end
		elseif src.npc then
			local perKill = (row.effort or 0) * chance / 100
			local C = codex()
			local npc = C and C.Npc(src.npc)
			-- A mob with one or two spawn points (Ongeku): every kill waits for it to
			-- come back. Polestar counts a respawn only for rares.
			local spawns = npc and type(npc.spawns) == "table" and #npc.spawns or 0
			if spawns > 0 and spawns <= 2 and perKill < RESPAWN_SECONDS then
				extra = extra + (100 / chance) * (RESPAWN_SECONDS - perKill)
				perKill = RESPAWN_SECONDS
			end
			bundle = { key = "n:" .. src.npc, name = npc and npc.name or row.label, runSec = perKill, p = chance / 100, base = 0, kills = true }
		end
	elseif src.raidRep then
		-- A Forever raid's vendor (RaidLoot.lua): its standing, earned in the
		-- raid, and the raid's runs for it.
		kind, extra = "raids", RAID_RUN
		local G = BP.RepGates
		local n = (src.faction and src.standing and G and G.Need) and G.Need(src.faction, src.standing) or nil
		if n then repNeeds = { n }; base = base + n.seconds end
	elseif (row.type == "vendor" or row.type == "rep") and RAID_REP[repFaction(row, itemId)] then
		kind = "raids" -- reputation earned only in a raid
	elseif row.why == "reputation" and (row.type == "vendor" or row.type == "rep") then
		-- Bought at a standing you don't have: the reputation to earn, not
		-- Polestar's four hours a standing.
		kind = sourceKind(row)
		local faction, need = src.faction, src.standing
		local L = Polestar and Polestar.Lookup
		if not (faction and need) and L and L.PurchaseRep then
			local C = codex()
			local item = itemId and C and C.Item(itemId)
			if item then
				local ok, f, st = pcall(L.PurchaseRep, item, src.npc, true)
				if ok then faction, need = f, st end
			end
		end
		local G = BP.RepGates
		if faction and need and G then
			local have = standing(faction)
			if have < need then base = math.max(0, base - (need - have) * REP_STANDING) end
			local n = G.Need(faction, need)
			if n then repNeeds = { n }; base = base + n.seconds end
		end
	elseif row.type == "craft" then
		kind = "crafting"
		if row.why == "profession" then
			base = CRAFTER_SECONDS
			viaCrafter = true
		else
			-- The skill-ups at our rate, shared per profession (see skillPart).
			local ps, ours, need = skillPart(src)
			base = math.max(0, base - ps) + ours
			skillNeed = need
			-- A pattern to find first: judged as a source of its own (a luck
			-- drop, or a raid's with raids off, makes the craft no plan), not
			-- Polestar's time for its best row whatever that is.
			local rr = row.recipeRow
			if type(rr) == "table" and row.recipe then
				base = math.max(0, base - (rr.effort or 0))
				if rr.available == false and not OK_WHY[rr.why] then return nil end
				local rj = judgeRowRaw(rr, target, bl, row.recipe, p)
				if not rj then return nil end
				local content = BP.Settings().content or {}
				if rj.kind and rj.kind ~= "crafting" and content[rj.kind] == false then return nil end
				base = base + (rj.seconds or 0)
				repNeeds = rj.repNeeds
				if rj.bundle then
					bundle = rj.bundle
					bundle.base = (bundle.base or 0) + (base - (rj.seconds or 0))
				end
			end
		end
	elseif row.type == "object" or row.type == "container" then
		-- A chest or other object, or a container you open: only with a known,
		-- not-luck chance (Polestar assumes 50% for a chest with none).
		local chance = row.chance or src.chance
		if not chance or chance < MIN_CHANCE then return nil end
		kind = sourceKind(row)
	else
		kind = sourceKind(row)
	end
	if not kind then return nil end
	return { kind = kind, seconds = base + extra, group = group, row = row, bundle = bundle, repNeeds = repNeeds, skillNeed = skillNeed, viaCrafter = viaCrafter, unverified = unverified,
		rough = roughStep, guessChance = guessChance, rollLuck = rollLuck, dropPct = dropPct, chainQuests = chainQuests, chainSteps = chainSteps, dungeonStep = dungeonStep, eliteStep = eliteStep, eliteId = eliteId,
		escortStep = escortStep, escortId = escortId,
		-- A raid drop: raids lock for the week, so its runs are weeks.
		weeks = (kind == "raids" and bundle and bundle.p and bundle.p > 0) and math.ceil(1 / bundle.p) or nil,
		noGuide = (row.guideable == false) or nil }
end

-- Gold a source costs, in copper: a vendor's price (the Codex's), a craft's
-- reagents at Polestar's Auction House prices. A Darkmoon Faire prize with no
-- gold price is bought with tickets: their turn-ins are counted as time.
local FAIRE_TICKETS_SECONDS = 2 * 3600 -- rough: the turn-ins for one prize
-- The Faire's ticket prizes (Gelvas Grimegate, "Ticket Redemption", takes
-- tickets only, whatever gold price the data gives): tickets each. The
-- guides' prices; a prize not listed counts FAIRE_TICKETS_SECONDS.
local TICKETS = { [19426] = 1200, [19491] = 1200, [19291] = 50 } -- Orb, Amulet of the Darkmoon; Darkmoon Storage Box
BP.FAIRE_TICKETS = TICKETS
-- The top turn-ins: 20 tickets for so many of an item you can buy.
local TURN_INS = { { item = 12644, n = 8, name = "Dense Grinding Stones" }, { item = 15994, n = 6, name = "Thorium Widgets" },
	{ item = 15564, n = 8, name = "Rugged Armor Kits" } }
local TURN_IN_SECONDS = 15 * 60 -- making or gathering one turn-in's items, with no price to buy them at
local function ticketVendor(npcId)
	local C = codex()
	local ok, n = pcall(function() return npcId and C and C.Npc(npcId) end)
	local sub = ok and n and n.subName
	return npcId == 14828 or (type(sub) == "string" and sub:find("Ticket", 1, true) ~= nil)
end
BP.TicketVendor = ticketVendor
-- A ticket prize: gold (buying the cheapest turn-in's items), seconds, a note.
-- `tickets`: the count, when known (a vendor's window read), else the table's.
local function ticketCost(itemId, tickets)
	tickets = tickets or TICKETS[itemId]
	if not tickets then return 0, FAIRE_TICKETS_SECONDS, "Darkmoon Faire tickets (estimate)" end
	local turnIns = math.ceil(tickets / 20)
	local M = Polestar and Polestar.Materials
	local best
	for _, t in ipairs(TURN_INS) do
		local ok, price = false, nil
		if M and M.Price then ok, price = pcall(M.Price, t.item, t.n * turnIns) end
		if ok and type(price) == "number" and price > 0 and (not best or price < best.price) then best = { price = price, t = t } end
	end
	local what = tickets .. " Darkmoon Faire tickets: " .. turnIns .. " turn-ins of 20 (they stop at a Darkmoon Faire reputation cutoff: check yours)"
	if best then
		return best.price, turnIns * 60 + 1800, what .. " (" .. (best.t.n * turnIns) .. " " .. best.t.name .. " at the Auction House)"
	end
	return 0, turnIns * TURN_IN_SECONDS, what .. " (no Auction House prices for their items: the time to make or gather them, rough)"
end
BP.TicketCost = ticketCost

-- What vendors really charge. The data's vendor price is the item's own
-- gold value, also for a vendor that wants something else (Gelvas Grimegate's
-- tickets, Pix Xizzix's Tarnished Undermine Reals). A merchant window you
-- open is read (BP.ReadMerchant) and kept, account-wide:
-- BiSPathDB.merchants[npc][item] = { gold (copper), cur = { { id, n, name } } }.
local CURRENCY = {
	[19182] = { tickets = true }, -- Darkmoon Faire Prize Ticket
	[226404] = { secs = 600, name = "Tarnished Undermine Reals", how = "from the bosses of level 52+ dungeons, once per boss a day (last bosses 3)" },
	[263439] = { secs = 60, name = "Deadwood Tribal Beads", how = "from Deadwood furbolgs in Felwood, about every other kill" },
}
BP.CURRENCY = CURRENCY
-- Vendors known to want a currency, before their window is read: npc -> currency item.
local CURRENCY_VENDORS = { [227853] = 226404, [256629] = 263439 } -- Pix Xizzix (Reals), Dala Fairmaw (Beads)
local REALS_GUESS = 100 -- a piece, unread and not in PRICES (guides: 100 to 125 for Pix's best)
-- Their prices (Wowhead Forever's vendor data, 2026-12-09), until a window is read.
local PRICES = {
	-- Pix Xizzix, Reals: trinkets 125; belts 100; rings and cloaks 75; idols, totems, librams 50; the old relics 15.
	[272437] = 125, [272438] = 125, [272439] = 125, [272440] = 125,
	[272393] = 100, [272394] = 100, [272395] = 100, [272396] = 100, [272397] = 100, [272398] = 100, [272399] = 100,
	[272401] = 100, [272402] = 100, [272403] = 100, [272404] = 100, [272405] = 100, [272410] = 100,
	[272406] = 75, [272407] = 75, [272408] = 75, [272409] = 75, [272411] = 75, [272413] = 75, [272414] = 75, [272415] = 75,
	[272427] = 50, [272428] = 50, [272429] = 50, [272430] = 50, [272431] = 50, [272432] = 50, [272433] = 50,
	[272434] = 50, [272435] = 50, [272436] = 50, [228175] = 15, [228176] = 15,
	-- Dala Fairmaw, Deadwood Tribal Beads (and Barkskin Burrow standing: Forever.lua's gates).
	[274417] = 10, [274418] = 10, [274419] = 20, [274420] = 20, [268873] = 25,
}
BP.CURRENCY_PRICES = PRICES
-- Crafted gear whose pattern costs Merchant's Favor (the supply camps:
-- Azeroth Commerce Authority, Durotar Supply and Logistics), Favor each.
-- Favor comes from filled supply crates, 5 to 40 a crate.
local FAVOR_PATTERNS = { [250573] = 90, [254067] = 60, [250596] = 120, [250619] = 120 } -- Warder's Waistguard, Netherpearl Cuffs, Enriched Thorium Leggings, Legionite Glaive
local FAVOR_SECONDS = 30
BP.FAVOR_PATTERNS = FAVOR_PATTERNS
function BP.MerchantPrice(npc, item)
	local m = BP.Account().merchants
	return m and m[npc] and m[npc][item] or nil
end

-- A currency of the Currency tab by its name (Forever may keep Reals there,
-- not in your bags): how many you have, or nil.
local function currencyByName(name)
	local CI = C_CurrencyInfo
	if not (name and CI and CI.GetCurrencyListSize and CI.GetCurrencyListInfo) then return nil end
	local okN, size = pcall(CI.GetCurrencyListSize)
	for i = 1, (okN and size) or 0 do
		local ok, info = pcall(CI.GetCurrencyListInfo, i)
		if ok and type(info) == "table" and not info.isHeader and type(info.name) == "string"
			and (info.name == name or info.name .. "s" == name or info.name == name .. "s") then
			return info.quantity or 0
		end
	end
	return nil
end

-- How many of a currency you hold: the item in your bags and bank (as the
-- game last saw it), or the Currency tab's count of that name.
local function holding(id, name)
	if not id and not name then return 0 end
	local n = 0
	if id then
		local Count = (C_Item and C_Item.GetItemCount) or GetItemCount
		local ok, c = pcall(Count or function() return 0 end, id, true)
		n = (ok and type(c) == "number") and c or 0
	end
	if n == 0 then
		local kind = id and CURRENCY[id]
		n = currencyByName(name or (kind and kind.name)) or 0
	end
	return n
end
BP.Holding = holding

-- Gold, seconds and a note for a recorded price: what you hold of its
-- currency counts against it (Reals or tickets already in your bags).
local function recordedCost(rec, itemId, from)
	local copper, extra, notes = rec.gold or 0, 0, {}
	for _, c in ipairs(rec.cur or {}) do
		local kind = CURRENCY[c.id]
		if not kind and c.name then
			for cid, k in pairs(CURRENCY) do
				if k.name and (k.name == c.name or k.name == c.name .. "s") then kind, c.id = k, cid end
			end
		end
		local have = (kind and holding(c.id, c.name)) or 0
		local need = math.max(0, c.n - have)
		local haveText = have > 0 and (", you have " .. have) or ""
		if kind and need == 0 then
			notes[#notes + 1] = c.n .. " " .. (kind.name or "Darkmoon Faire tickets") .. " (you have " .. have .. ": enough)"
		elseif kind and kind.tickets then
			local g, sec, note = ticketCost(itemId, need)
			copper, extra = copper + g, extra + sec
			notes[#notes + 1] = note .. (have > 0 and (" (" .. need .. " more: you have " .. have .. ")") or "")
		elseif kind then
			extra = extra + need * kind.secs
			notes[#notes + 1] = c.n .. " " .. kind.name .. haveText .. (have > 0 and (", " .. need .. " to go") or "") .. " (" .. kind.how .. ")"
		else
			-- Another item as payment: its Auction House price, else ten minutes each.
			local M = Polestar and Polestar.Materials
			local ok, price = false, nil
			if c.id and M and M.Price then ok, price = pcall(M.Price, c.id, c.n) end
			if ok and type(price) == "number" then copper = copper + price else extra = extra + c.n * 600 end
			notes[#notes + 1] = c.n .. " " .. (c.name or ("item " .. tostring(c.id)))
		end
	end
	return copper, extra, (#notes > 0) and ("Costs " .. table.concat(notes, " and ") .. " (" .. (from or "read from the vendor") .. ")") or nil
end
BP.RecordedCost = recordedCost

-- What a vendor pick costs in a currency (not tickets): currency item id,
-- how many, and true when that's a guess (his window not read, no known
-- price). -> nil for a pick paid in gold.
function BP.CurrencyNeed(row, itemId)
	local src = row and row.src or {}
	if not (row and row.type == "vendor" and src.npc) then return nil end
	local rec = BP.MerchantPrice(src.npc, itemId)
	if rec then
		for _, c in ipairs(rec.cur or {}) do
			local id, kind = c.id, CURRENCY[c.id]
			if not kind and c.name then
				for cid, k in pairs(CURRENCY) do
					if k.name and (k.name == c.name or k.name == c.name .. "s") then id, kind = cid, k end
				end
			end
			if kind and not kind.tickets then return id, c.n, false end
		end
		return nil
	end
	local curId = CURRENCY_VENDORS[src.npc]
	if not curId then return nil end
	if PRICES[itemId] then return curId, PRICES[itemId], false end
	return curId, REALS_GUESS, true
end

local function goldCost(row, itemId)
	local src = row.src or {}
	local copper, extra, note = 0, 0, nil
	if row.type == "vendor" and src.npc then
		local rec = BP.MerchantPrice(src.npc, itemId)
		if rec then return recordedCost(rec, itemId) end
		if ticketVendor(src.npc) then return ticketCost(itemId) end
		local curId = CURRENCY_VENDORS[src.npc]
		local cur = curId and CURRENCY[curId]
		if cur then
			local known = PRICES[itemId]
			if known then return recordedCost({ gold = 0, cur = { { id = curId, n = known } } }, itemId, "Wowhead's price: opening the vendor's window reads the real one") end
			local have = holding(curId)
			local need = math.max(0, REALS_GUESS - have)
			return 0, need * cur.secs, "Costs " .. cur.name .. ", " .. cur.how
				.. ". How many: open his window once and BiS Path reads it (until then about " .. REALS_GUESS .. ", a guess"
				.. (have > 0 and ("; you have " .. have) or "") .. ")"
		end
	end
	if row.type == "vendor" or row.type == "rep" or row.type == "gift" or row.type == "pvp" then
		copper = row.price or src.cost or 0
		if copper == 0 and row.type == "pvp" then
			local C = codex()
			local rec = C and C.Item(itemId)
			for _, s in ipairs(rec and rec.sources or {}) do
				if s.type == "vendor" and s.cost then copper = s.cost; break end
			end
		end
		if copper == 0 and src.npc and eventNpc(src.npc) == "faire" then
			extra, note = FAIRE_TICKETS_SECONDS, "Darkmoon Faire tickets (estimate)"
		end
	elseif row.type == "auction" then
		-- Polestar's latest price (it reads the Auction House as you browse).
		local M = Polestar and Polestar.Materials
		local ok, price = false, nil
		if M and M.Price then ok, price = pcall(M.Price, itemId, 1) end
		price = (ok and type(price) == "number" and price > 0) and price or row.price
		copper = price or 0
		if not price then note = "No Auction House price yet: search it once at the Auction House" end
	elseif row.type == "craft" and FAVOR_PATTERNS[itemId] then
		-- The pattern, bought with Merchant's Favor first; then the reagents (below).
		local n = FAVOR_PATTERNS[itemId]
		local have = holding(nil, "Merchant's Favor")
		extra = math.max(0, n - have) * FAVOR_SECONDS
		note = "Pattern: " .. n .. " Merchant's Favor" .. (have > 0 and (", you have " .. have) or "")
			.. ", from filling supply crates at a supply camp (Three Corners, or west of the Crossroads)"
		if BP.Reagents then
			local M = Polestar and Polestar.Materials
			for _, r in ipairs(BP.Reagents(itemId, src.spell) or {}) do
				local ok, price = false, nil
				if M and M.Price then ok, price = pcall(M.Price, r.item, r.count or 1) end
				if ok and price then copper = copper + price end
			end
		end
	elseif row.type == "craft" and BP.Reagents then
		local M = Polestar and Polestar.Materials
		for _, r in ipairs(BP.Reagents(itemId, src.spell) or {}) do
			local ok, price = false, nil
			if M and M.Price then ok, price = pcall(M.Price, r.item, r.count or 1) end
			if ok and price then copper = copper + price end
		end
	end
	return copper, extra, note
end

-- Every source as the plan sees it: its time, the gold it costs (kept apart:
-- gold spent, not time), and Faire sources under their own switch. A Faire
-- prize bought with tickets adds the turn-ins' time.
-- Another class's gear: a source Polestar marks "Mage only" (why = "class")
-- means the item is that class's, whatever its other rows say (Naxxramas's
-- Frostfire pieces: a Mage quest, and a row for its Argent Dawn standing).
local function classLocked(rows)
	for _, row in ipairs(rows) do
		if row.why == "class" then return true end
	end
	return false
end
BP.ClassLocked = classLocked

-- A bare reputation row (no vendor) beside a quest is that quest's standing,
-- not a way to get the item: on its own it read as "earn Honored, have it".
local function gateOnly(row, rows)
	if row.type ~= "rep" or (row.src and row.src.npc) then return false end
	for _, other in ipairs(rows) do
		if other ~= row and other.type == "quest" then return true end
	end
	return false
end
BP.GateOnly = gateOnly

-- What getting a lock's key takes: the rest of its quest chain (done steps
-- left out), else a run of the place it drops in.
function BP.KeySeconds(lock)
	local side = (UnitFactionGroup and UnitFactionGroup("player")) == "Horde" and "H" or "A"
	local q = lock.quest and lock.quest[side]
	if q then
		local ok, secs = pcall(chainSeconds, q)
		return (ok and secs and secs > 0) and secs or 3600
	end
	return DUNGEON_RUN
end

local function judgeRow(row, target, bl, itemId, p)
	local j = judgeRowRaw(row, target, bl, itemId, p)
	if not j then return nil end
	if row.src and row.src.npc and eventNpc(row.src.npc) == "faire" then j.kind = "faire" end
	if isPvpItem(itemId) == "bgrep" then j.kind = "pvp" end
	local copper, extra, note = goldCost(row, itemId)
	j.gold, j.goldNote = copper, note
	if j.honorNote then j.goldNote = j.honorNote end
	-- Forever's Tier 1, crafted too: Malleable Essence comes only from raid loot.
	if BP.Forever and BP.Forever.RAID_ITEMS[itemId] and j.kind ~= "raids" then
		j.kind = "raids"
		j.goldNote = (j.goldNote and (j.goldNote .. "; ") or "") .. "Tier 1: takes Malleable Essence of Nature, from disenchanting Hyjal Summit or Barrow Deeps loot"
	end
	j.seconds = j.seconds + extra
	if j.bundle then j.bundle.base = (j.bundle.base or 0) + extra end
	if j.group and j.kind == "quests" then
		j.groupSeconds = GROUP_SECONDS
		j.seconds = j.seconds + GROUP_SECONDS
		if j.bundle then j.bundle.base = (j.bundle.base or 0) + GROUP_SECONDS end
	end
	-- Behind a key or attunement you don't have (Forever.lua's F.KEYS): the
	-- rest of its chain first, or a run for a key that drops. A grind: earned
	-- once, however many picks it opens (grindsOf, TogetherSeconds).
	local lock = BP.LockFor and BP.LockFor({ row = row, bundle = j.bundle })
	if lock and not BP.Sets.HasKey(lock) then
		local secs = BP.KeySeconds(lock)
		if secs > 0 then
			j.keyNeed = { key = "key:" .. lock.key, inst = lock.key, name = lock.name, seconds = secs, sure = lock.sure }
			j.seconds = j.seconds + secs
			if j.bundle then j.bundle.base = (j.bundle.base or 0) + secs end
		end
	end
	-- A boss you summon (Lord Valthalak): the chain to the summon first,
	-- earned once like a key, and a fight for a full group.
	local sm = row.type == "drop" and BP.Forever and BP.Forever.SUMMONED and BP.Forever.SUMMONED[row.label or ""]
	if sm then
		j.group = true
		local secs, done, at = 0, nil, nil
		if BP.Sets and BP.Sets.SummonLeft then secs, done, at = BP.Sets.SummonLeft(sm) end
		j.summonNeed = { key = "key:" .. sm.key, inst = sm.key, name = sm.name, seconds = secs, done = done, at = at, why = sm.why }
		if secs > 0 then
			j.seconds = j.seconds + secs
			if j.bundle then j.bundle.base = (j.bundle.base or 0) + secs end
		end
	end
	-- Your pace for this kind of content, learned from picks you finished.
	local f, n = 1, 0
	if BP.Pace then f, n = BP.Pace(BP.PaceKey(j)) end
	if f ~= 1 then
		j.seconds = j.seconds * f
		if j.bundle then
			j.bundle.runSec = (j.bundle.runSec or 0) * f
			j.bundle.base = (j.bundle.base or 0) * f
		end
		j.pace, j.paceN = f, n
	end
	return j
end

BP.JudgeSource = judgeRow -- (for the tests)

-- The Quests tab's list from one run's catalogue (run passes its own scan,
-- caches and judging): quest rewards you'd gain from, grouped per quest.
-- Each: { quest, title, items = { { id, slot, gain, gainPct } best first },
-- kind, seconds, gold, group, chainQuests, dungeonStep, eliteStep, repNeeds,
-- keyNeed, row }. Raids and PvP only when the plan has them on.
local QUESTS_PER_GROUP = 6 -- the scan's rough-best quest rewards per slot group
function BP.QuestUpgradesFrom(a)
	local slotOf = {}
	for _, slot in ipairs(BP.SLOTS) do
		for _, g in ipairs(a.slotGroups[slot.key] or {}) do slotOf[g] = slotOf[g] or slot end
	end
	local done = function(q)
		if not (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) then return false end
		local ok, v = pcall(C_QuestLog.IsQuestFlaggedCompleted, q)
		return ok and v == true
	end
	local byQuest, out, seen = {}, {}, {}
	for g in pairs(a.need) do
		local list = a.groups[g] and a.groups[g].quests or {}
		for i, e in ipairs(list) do
			if i > QUESTS_PER_GROUP then break end
			if not seen[e.id] and not a.skip(e.id) and not (BP.Sets and BP.Sets.Have(e.id)) then
				seen[e.id] = true
				local slot = slotOf[g]
				local gt = a.gain(e.id, slot)
				local value = gt.value or 0
				-- Under QUEST_MIN_PCT of what you wear: a quest's trip for nothing
				-- you'd feel (+0.5 on a main hand of 88), whatever Smallest upgrade says.
				local tiny = gt.gainPct ~= nil and not gt.newSlot and gt.gainPct < QUEST_MIN_PCT
				if value > 0 and not gt.have and not gt.small and not tiny then
					for _, row in ipairs(a.rows(e.id)) do
						local q = row.type == "quest" and row.src and row.src.quest
						if q and not done(q) then
							local j = a.judge(row, e.id)
							if j and (j.kind ~= "raids" or a.raids) and (j.kind ~= "pvp" or a.pvp) then
								local en = byQuest[q]
								if not en then
									en = { quest = q, items = {} }
									byQuest[q] = en
									out[#out + 1] = en
								end
								-- (judged once per reward: the same quest, so the same chain)
								if not en.seconds then
									en.title = row.label or (row.src and row.src.name)
									en.kind, en.seconds, en.gold, en.goldNote, en.group = j.kind, j.seconds, j.gold, j.goldNote, j.group
									en.chainQuests, en.eliteStep, en.eliteId = j.chainQuests, j.eliteStep, j.eliteId
									en.escortStep, en.escortId = j.escortStep, j.escortId
									en.rough = j.rough -- a step asks for an item no data places (the Armaments' insignia)
									en.dungeonStep, en.repNeeds, en.keyNeed = BP.DataCopy(j.dungeonStep), BP.DataCopy(j.repNeeds), BP.DataCopy(j.keyNeed)
									en.row = BP.DataCopy(row)
								end
								local have = false
								for _, it in ipairs(en.items) do if it.id == e.id then have = true end end
								if not have then
									en.items[#en.items + 1] = { id = e.id, slot = slot and slot.label, gain = value, gainPct = gt.gainPct, newSlot = gt.newSlot }
								end
							end
						end
					end
				end
			end
			if a.tick then a.tick() end
		end
	end
	for _, en in ipairs(out) do
		table.sort(en.items, function(x, y) if x.gain ~= y.gain then return x.gain > y.gain end return x.id < y.id end)
		en.gain = en.items[1] and en.items[1].gain or 0
	end
	-- Quests that give the very same rewards (Superior Armaments of Battle at
	-- Friendly, Honored, Revered and Exalted): only the quickest.
	local function sig(en)
		local ids = {}
		for _, it in ipairs(en.items) do ids[#ids + 1] = it.id end
		table.sort(ids)
		return table.concat(ids, ",")
	end
	local best = {}
	for _, en in ipairs(out) do
		local k = sig(en)
		if not best[k] or (en.seconds or 0) < (best[k].seconds or 0) then best[k] = en end
	end
	local kept = {}
	for _, en in ipairs(out) do if best[sig(en)] == en then kept[#kept + 1] = en end end
	out = kept
	table.sort(out, function(x, y) if x.gain ~= y.gain then return x.gain > y.gain end return x.quest < y.quest end)
	return out
end


---------------------------------------------------------------------------
-- Bundles: picks that share runs (one dungeon, one raid, one mob to farm)
---------------------------------------------------------------------------

-- Expected runs until every one of the drops (chances p[i] per run) is in:
-- the expected maximum of geometric waits, sum over t of P(not all in by t).
local function runsForAll(ps)
	if #ps == 0 then return 0 end
	if #ps == 1 then return 1 / ps[1] end
	local total, t = 0, 0
	while t < 5000 do
		local all = 1
		for _, p in ipairs(ps) do all = all * (1 - (1 - p) ^ t) end
		local term = 1 - all
		total = total + term
		if term < 1e-4 then break end
		t = t + 1
	end
	return total
end
BP.RunsForAll = runsForAll

-- The grinds inside a source's time: each reputation it wants first and the
-- PvP rank it needs, as { key, seconds } (at your pace for it). A grind is
-- earned once however many picks want it.
local function grindsOf(j)
	local out, f = {}, j.pace or 1
	for _, n in ipairs(j.repNeeds or {}) do
		if (n.seconds or 0) > 0 then out[#out + 1] = { key = "rep:" .. tostring(n.faction or n.name), seconds = n.seconds * f } end
	end
	if j.rankNeed and (j.rankNeed.seconds or 0) > 0 then out[#out + 1] = { key = "pvp", seconds = j.rankNeed.seconds * f } end
	if j.skillNeed and (j.skillNeed.seconds or 0) > 0 then out[#out + 1] = { key = j.skillNeed.key, seconds = j.skillNeed.seconds * f } end
	if j.keyNeed and (j.keyNeed.seconds or 0) > 0 then out[#out + 1] = { key = j.keyNeed.key, seconds = j.keyNeed.seconds * f } end
	if j.summonNeed and (j.summonNeed.seconds or 0) > 0 then out[#out + 1] = { key = j.summonNeed.key, seconds = j.summonNeed.seconds * f } end
	return out
end
BP.GrindsOf = grindsOf

-- Seconds a set of sources takes together: each bundle's runs once (enough
-- for all of its drops), each reputation and the PvP rank once (to the
-- highest any of them wants), each quest of a shared chain once (Tier 0.5's
-- Crown and Sandals walk the same first steps), plus every source's own time
-- outside those.
function BP.TogetherSeconds(srcs)
	local total, groups, grind, steps = 0, {}, {}, {}
	for _, j in ipairs(srcs) do
		local b = j.bundle
		local own
		if b and b.runSec and b.runSec > 0 then
			local g = groups[b.key]
			if not g then g = { runSec = 0, ps = {} }; groups[b.key] = g end
			if b.runSec > g.runSec then g.runSec = b.runSec end
			g.ps[#g.ps + 1] = b.p
			own = b.base or 0
		else
			own = j.seconds or 0
		end
		local inside = 0
		for _, g in ipairs(grindsOf(j)) do
			inside = inside + g.seconds
			if g.seconds > (grind[g.key] or 0) then grind[g.key] = g.seconds end
		end
		own = math.max(0, own - inside)
		if type(j.chainSteps) == "table" then
			local f, sum = j.pace or 1, 0
			for _, secs in pairs(j.chainSteps) do sum = sum + secs * f end
			-- Never take out more than the source's own time holds.
			local scale = (sum > own and sum > 0) and (own / sum) or 1
			for qid, secs in pairs(j.chainSteps) do
				local v = secs * f * scale
				if v > (steps[qid] or 0) then steps[qid] = v end
			end
			own = own - sum * scale
		end
		total = total + own
	end
	for _, g in pairs(groups) do total = total + g.runSec * runsForAll(g.ps) end
	for _, secs in pairs(grind) do total = total + secs end
	for _, secs in pairs(steps) do total = total + secs end
	return total
end

-- Under a pick's time, what it may leave out: an item no data places, a
-- quest new in Forever whose NPCs' gates nobody has listed.
-- Each effort's plan in brief, for comparing before choosing: every slot's
-- best at that effort (entry.tiers), with "custom" for the plan as it is
-- (slots set by hand). { [effort] = { count, seconds, value, gold, avgPct } }:
-- picks to get (not what you have, not under Upgrade at least), the time
-- with shared runs counted once, FLBiS's summed gain, gold, and the mean
-- upgrade in percent over what you wear.
function BP.TierTotals(plan)
	if not plan then return nil end
	local out = {}
	local function total(get)
		local srcs, t = {}, { count = 0, seconds = 0, value = 0, gold = 0 }
		local pctSum, pctN = 0, 0
		for _, en in ipairs(plan.slots or {}) do
			local o = get(en)
			if o and o.src and not o.have and not o.small then
				srcs[#srcs + 1] = o.src
				t.count = t.count + 1
				t.value = t.value + (o.value or 0)
				t.gold = t.gold + (o.src.gold or 0)
				if o.gainPct then pctSum, pctN = pctSum + o.gainPct, pctN + 1 end
			end
		end
		t.seconds = BP.TogetherSeconds(srcs)
		t.avgPct = pctN > 0 and pctSum / pctN or nil
		return t
	end
	for _, t in ipairs(BP.EFFORTS) do
		out[t] = total(function(en) return en.tiers and en.tiers[t] end)
	end
	out.custom = total(function(en) return en.pick and en.src and en end)
	out.custom.seconds = plan.seconds or out.custom.seconds
	return out
end

-- Sets slot `key`'s effort (low | medium | high), or back to the window's
-- with nil. A slot set by hand keeps its effort when the window's changes;
-- a pin on the slot gives way to it.
function BP.SetSlotEffort(key, effort)
	local s = BP.Settings()
	s.slotEffort = s.slotEffort or {}
	if effort == s.effort then effort = nil end
	s.slotEffort[key] = effort
	s.pins[key] = nil
end

-- A slot back in the plan though you have its pick: it looks past what you
-- own for the best upgrade your content allows, at any effort. A pin on the
-- slot gives way to it.
function BP.SetChase(key, on)
	local s = BP.Settings()
	s.chase = s.chase or {}
	s.chase[key] = on or nil
	if on then s.pins[key] = nil end
end

function BP.ClearSlotEfforts()
	local s = BP.Settings()
	s.slotEffort = {}
end

-- A plan's effort in words: "Medium effort", or "Medium effort, 3 slots
-- set by hand" when some slots have their own.
function BP.PlanEffortText(plan)
	local text = (BP.EFFORT_LABEL[plan and plan.effort] or tostring(plan and plan.effort or "?")) .. " effort"
	local n = 0
	for _ in pairs(plan and plan.slotEffort or {}) do n = n + 1 end
	if n > 0 then text = text .. ", " .. n .. (n == 1 and " slot" or " slots") .. " set by hand" end
	return text
end

-- How many slots have an effort of their own.
function BP.CustomSlotCount()
	local n = 0
	for _ in pairs(BP.Settings().slotEffort or {}) do n = n + 1 end
	return n
end

function BP.AddEstimateNotes(tt, src)
	if not (tt and src) then return end
	if src.rough then
		tt:AddLine("Rough estimate: " .. src.rough .. " asks for something no data places (counted as ten minutes each).", BP.Color("warning"))
	end
	if src.guessChance then
		tt:AddLine("Rough estimate: no data has this raid drop's chance, so it's counted as 10% a kill.", BP.Color("warning"))
	end
	if src.rollLuck then
		tt:AddLine("Rough estimate: this item drops with a random roll, and the plan counts the one on your FLBiS wish list, so only about 1 drop in " .. math.floor(1 / BP.ROLL_SHARE + 0.5) .. " counts.", BP.Color("warning"))
	end
	if src.unverified then
		tt:AddLine("Rough estimate: " .. src.unverified .. " is new in WoW: Forever, and what its NPCs ask of you (a standing, a quest first) isn't in any data yet.", BP.Color("warning"))
	end
end

function BP.EffortTier(seconds)
	local h = (seconds or 0) / 3600
	if h <= BP.EFFORT_HOURS.low then return "low" elseif h <= BP.EFFORT_HOURS.medium then return "medium" end
	return "high"
end

function BP.EffortText(seconds)
	local m = math.floor((seconds or 0) / 60 + 0.5)
	if m < 60 then return string.format("~%d min", math.max(m, 5)) end
	local h = m / 60
	if h < 10 then return string.format("~%.1f h", h) end
	return string.format("~%d h", math.floor(h + 0.5))
end

---------------------------------------------------------------------------
-- Exact score from Forever Leveling BiS (waits for item data)
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Session caches (cleared when FLBiS's answers or the level change)
---------------------------------------------------------------------------

-- judged: each item's sources as judgeRow saw them (for a target level and
-- blacklist), so a re-run (an effort swapped) judges nothing again; gains:
-- FLBiS's gain and score per item and spec line over the gear you wear;
-- travel: Polestar's travel seconds between two points.
local cache = { scores = {}, rows = {}, scan = nil, ids = nil, estimates = {}, judged = {}, gains = {}, travel = {} }
BP._onChainClear = function() cache.judged = {} end
-- Estimated scores stand for one run only.
local function dropEstimates()
	for k in pairs(cache.estimates) do cache.scores[k] = nil end
	cache.estimates = {}
end
local function clearAnswers() cache.scores = {}; cache.rows = {}; cache.scan = nil; cache.judged = {}; cache.gains = {} end
BP.On("LOGIN", function()
	local FLB = BP.FLB()
	if FLB and FLB.OnChanged then FLB.OnChanged(function() cache.scores = {}; cache.scan = nil; cache.gains = {} end) end
	local f = CreateFrame("Frame")
	f:RegisterEvent("PLAYER_LEVEL_UP")
	pcall(f.RegisterEvent, f, "PLAYER_EQUIPMENT_CHANGED")
	pcall(f.RegisterEvent, f, "AUCTION_HOUSE_CLOSED")
	f:SetScript("OnEvent", function(_, ev)
		if ev == "PLAYER_EQUIPMENT_CHANGED" then cache.gains = {}
		elseif ev == "AUCTION_HOUSE_CLOSED" then cache.judged = {}; cache.rows = {} -- (prices, and BoEs now seen there)
		else clearAnswers() end
	end)
	-- Your pace is in every judged time: learned anew, judged anew.
	for _, name in ipairs({ "RecordPace", "ForgetPace" }) do
		local orig = BP[name]
		if orig then BP[name] = function(...) cache.judged = {}; return orig(...) end end
	end
end)
function BP.ClearCache() clearAnswers(); cache.ids = nil; cache.travel = {}; if BP.ClearLongevity then BP.ClearLongevity() end; if BP.Zone and BP.Zone.ClearIndex then BP.Zone.ClearIndex() end; if BP.Journal and BP.Journal.ForgetTrash then BP.Journal.ForgetTrash() end end

---------------------------------------------------------------------------
-- The log: where a run spent its time (/bis log)
---------------------------------------------------------------------------

local log
local function logStart()
	log = { at = date and date("%H:%M:%S") or "", t0 = debugprofilestop(), phases = {}, counts = {}, slow = {} }
end
local function phase(name)
	local now = debugprofilestop()
	if log.cur then log.phases[#log.phases + 1] = { name = log.cur, ms = now - log.curAt } end
	log.cur, log.curAt = name, now
end
local function count(k, n) log.counts[k] = (log.counts[k] or 0) + (n or 1) end
BP._forgetLog = function() log = nil end -- (tests: a session with no run yet)
local function logEnd(err)
	phase(nil)
	log.totalMs = debugprofilestop() - log.t0
	log.err = err
	table.sort(log.slow, function(a, b) return a.ms > b.ms end)
	while #log.slow > 8 do log.slow[#log.slow] = nil end
	BP.LastLog = log
	BP.Account().lastLog = log
end

function BP.PrintLog()
	local l = BP.LastLog or BP.Account().lastLog
	if not l then BP.Print("No run yet.") return end
	BP.Print(string.format("Last run %s: %.1f s%s", l.at or "", (l.totalMs or 0) / 1000, l.err and (" (" .. l.err .. ")") or ""))
	for _, p in ipairs(l.phases or {}) do
		BP.Print(string.format("  %-26s %6.0f ms", p.name, p.ms))
	end
	local keys = {}
	for k in pairs(l.counts or {}) do keys[#keys + 1] = k end
	table.sort(keys)
	for _, k in ipairs(keys) do BP.Print(string.format("  %-26s %d", k, l.counts[k])) end
	if l.slow and #l.slow > 0 then
		BP.Print("  slowest source lookups:")
		for _, x in ipairs(l.slow) do BP.Print(string.format("    item %d  %.0f ms", x.id, x.ms)) end
	end
end

---------------------------------------------------------------------------
-- The run
---------------------------------------------------------------------------

local function insertTop(list, entry, n)
	local i = #list + 1
	while i > 1 and list[i - 1].rough < entry.rough do i = i - 1 end
	if i <= n then
		table.insert(list, i, entry)
		if #list > n then list[#list] = nil end
	end
end

-- Swap to's wider list for a slot: each source's best WIDE_N, scored now
-- from the last plan's catalogue (WIDE_PER_KIND per source, rough-ranked),
-- so you can pin more than the few the plan itself looked at. FLBiS's own
-- score where it can give one, as the plan does. nil before a plan has run
-- this session (Swap to then shows the plan's own list).
-- { { id, score, kind } }, best first within a source.
function BP.SwapWide(slotKey)
	local scan = cache.scan
	if not (scan and scan.wide and scan.lines and scan.slotGroups) then return nil end
	local totals = {} -- per source: how many it has that score (shown "top 10 of 23")
	-- (Several spec lines score as shares of each line's best: the plan's own list then.)
	if #scan.lines ~= 1 then return nil end
	local FLBi = BP.FLB()
	local s = BP.Settings()
	local line = scan.lines[1]
	local out = {}
	for _, g in ipairs(scan.slotGroups[slotKey] or {}) do
		local off = g == "woh"
		for k, list in pairs(scan.wide[g] or {}) do
			if k == "raids" or not (s.content and s.content[k] == false) then
				local scored = {}
				for _, e in ipairs(list) do
					if not s.skips[e.id] then
						local sc
						if scan.exact and not line.weightsOnly and FLBi and FLBi.ScoreItem then
							local link = BP.ScoreLink(e.id)
							local ck = tostring(link) .. (off and "o" or "") .. ":" .. tostring(line.index or 1)
							sc = cache.scores[ck]
							if sc == nil then
								local ok, v, loading = pcall(FLBi.ScoreItem, link, off, line.index)
								sc = (ok and type(v) == "number") and v or false
								if ok and not loading then cache.scores[ck] = sc end
							end
						else
							sc = e.rough
						end
						if type(sc) == "number" and sc > 0 then scored[#scored + 1] = { id = e.id, score = sc, kind = k } end
					end
				end
				table.sort(scored, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end)
				for i = 1, math.min(WIDE_N, #scored) do out[#out + 1] = scored[i] end
				totals[k] = (totals[k] or 0) + #scored
			end
		end
	end
	return out, totals
end

-- Yields when this frame's budget is spent.
local budgetAt = 0
local function tick()
	if debugprofilestop() - budgetAt > BUDGET_MS then
		coroutine.yield()
		budgetAt = debugprofilestop()
	end
end

-- A spec's weapon setup when looking up another class: what Forever's BiS
-- lists use (timesaver.gg, conquestcapped.com, method.gg, 2026-12-09):
-- casters and healers a one-hander and an off-hand item or shield ("held"
-- takes both), not FLBiS's first setup (a two-hander for every caster).
local DEFAULT_SETUP = {
	WARRIOR = { arms = "twohand", fury = "dualwield", protection = "shield" },
	PALADIN = { holy = "held", protection = "shield", retribution = "twohand" },
	HUNTER = "twohand", ROGUE = "dualwield",
	SHAMAN = { elemental = "held", restoration = "held", enhancement = "twohand" },
	PRIEST = "held", MAGE = "held", WARLOCK = "held",
	DRUID = { balance = "held", restoration = "held", feral = "twohand", bear = "twohand" },
}
function BP.DefaultSetup(classFile, spec)
	local d = DEFAULT_SETUP[classFile]
	if type(d) == "table" then return d[tostring(spec):lower()] or "twohand" end
	return d or "twohand"
end

-- Another class's look at the sources Polestar judged for you: a row it
-- blocked as your class's (Proof of Life is a paladin's) is open when that
-- class may take the quest, and the other way round.
local lookupRowCache = {}
local function lookupRows(rows, id, me)
	local key = tostring(me and me.class) .. ":" .. id
	if lookupRowCache[key] then return lookupRowCache[key] end
	local C, L = codex(), Polestar.Lookup
	local out = {}
	for i, row in ipairs(rows) do
		local r = row
		local q = row.type == "quest" and row.src and row.src.quest and C and C.Quest(row.src.quest)
		if q and L.QuestBlock and me then
			local ok, why = pcall(L.QuestBlock, q, me)
			local blocked = ok and why == "class"
			if row.why == "class" and not blocked then
				r = {}
				for k, v in pairs(row) do r[k] = v end
				r.why, r.available = nil, true
			elseif blocked and row.why ~= "class" then
				r = {}
				for k, v in pairs(row) do r[k] = v end
				r.why, r.available = "class", false
			end
		end
		out[i] = r
	end
	lookupRowCache[key] = out
	return out
end

-- opts (BP.Optimize's): classFile and spec to look up another class's lists
-- by FLBiS's weights; nil for your own plan.
local function run(progress, opts)
	opts = opts or {}
	dropEstimates()
	-- The set pieces you hold may have changed since the last run.
	if BP.Sets and BP.Sets.ForgetHeld then BP.Sets.ForgetHeld() end
	if BP.ForgetOwned then BP.ForgetOwned() end
	local s = BP.Settings()
	local FLB = BP.FLB()
	local PS = Polestar
	if not FLB then return nil, "Forever Leveling BiS's API is not there (version 4 or later needed)." end
	if not (PS and PS.Codex and PS.ItemDB and PS.Lookup) then return nil, "Polestar is not loaded." end
	phase("load Polestar data")
	if not PS.Codex.Load() then return nil, "Polestar's Codex (Polestar_Codex) could not be loaded." end
	PS.ItemDB.Load()
	if not PS.ItemDB.IsLoaded() then return nil, "Polestar's item database (Polestar_ItemDB) could not be loaded." end

	local _, classFile = UnitClass("player")
	local spec, setup = FLB.GetSpec()
	local lookup = opts.classFile and opts.classFile ~= classFile and opts.classFile or nil
	if lookup then
		classFile = lookup
		spec = opts.spec or (FLB.GetSpecs and FLB.GetSpecs(lookup) or {})[1]
		setup = BP.DefaultSetup(lookup, spec)
	end
	local target = BP.TargetLevel()
	local bl = BP.Blacklist()
	-- (Read either way: a wished item's roll is what it's scored as.)
	local wishAll = BP.WishItems()
	local wish = s.useWishLists and wishAll or {}
	-- Each slot's effort cap: its own (BP.SetSlotEffort) else the window's.
	local function capOf(effort) return (BP.EFFORT_HOURS[effort] or BP.EFFORT_HOURS.medium) * 3600 end
	local lowCap = capOf("low")
	local function slotEffort(key) return (s.slotEffort and s.slotEffort[key]) or s.effort end
	local noGold = (s.goldBudget == 0) -- "None": only sources that cost no gold
	local pinned = {}
	for _, id in pairs(s.pins) do pinned[id] = true end
	local me = player()
	if lookup and me then
		local p = {}
		for k, v in pairs(me) do p[k] = v end
		p.class = lookup
		me = p
	end

	-- The spec lines scored, from the player's FLBiS spec lines (main first):
	--   "main"      the main spec
	--   "line:N"    one spec line alone (shadow only, say), with its own weapon setup
	--   "both"      every line: Hybrid, items good for all of them
	local lines = { { index = nil, spec = spec, setup = setup } }
	local specLines = {}
	if FLB.GetSpecLines then
		local ok, got = pcall(FLB.GetSpecLines)
		if ok and type(got) == "table" then specLines = got end
	end
	local mode = BP.EffectiveSpecMode()
	local one = tonumber(mode:match("^line:(%d+)$"))
	local wspec = mode:match("^spec:(.+)$")
	if lookup then
		-- Another class: its spec by FLBiS's weights alone.
		lines = { { spec = spec, setup = setup, weightsOnly = true } }
		mode = "spec:" .. tostring(spec)
	elseif opts.spec then
		-- One of your own specs, asked for by name (the BiS tab's spec switch).
		local found
		for i, l in ipairs(specLines) do
			if tostring(l.spec):lower() == tostring(opts.spec):lower() then found = i; break end
		end
		if found then
			lines = { { index = (found == 1) and nil or found, spec = specLines[found].spec, setup = specLines[found].setup or setup } }
			setup = lines[1].setup
		else
			lines = { { spec = opts.spec, setup = BP.DefaultSetup(classFile, opts.spec), weightsOnly = true } }
			setup = lines[1].setup
		end
	elseif wspec then
		-- A spec not set up in FLBiS: scored by its weights alone (no FLBiS
		-- line to score or compare with). Its gains are over what you wear.
		lines = { { spec = wspec, setup = setup, weightsOnly = true } }
	elseif mode == "both" and #specLines > 1 then
		lines = {}
		for i, l in ipairs(specLines) do
			if i > 3 then break end
			lines[#lines + 1] = { index = (i == 1) and nil or i, spec = l.spec, setup = l.setup }
		end
	elseif one and specLines[one] then
		lines = { { index = (one == 1) and nil or one, spec = specLines[one].spec, setup = specLines[one].setup or setup } }
		setup = lines[1].setup -- that spec's weapons fill the hands
	end
	-- Your Weapons choice over FLBiS's, where the line's spec can use it.
	if not lookup then
		for _, l in ipairs(lines) do l.setup = BP.WeaponSetup(classFile, l.spec or spec, l.setup) end
		setup = BP.WeaponSetup(classFile, lines[1].spec or spec, setup)
	end
	for _, l in ipairs(lines) do
		l.weights = FLB.GetWeights(classFile, l.spec, target, l.setup) or {}
		l.label = l.spec and (l.spec:gsub("^%l", string.upper)) or "?"
		l.key = l.weightsOnly and ("w:" .. tostring(l.spec)) or tostring(l.index or 1)
	end

	-- The scan groups the slots use with this weapon setup, and how many picks each feeds.
	local slotGroups = {}
	for _, slot in ipairs(BP.SLOTS) do slotGroups[slot.key] = { slot.group or slot.key } end
	local sg = BP.SETUP_GROUPS[setup] or BP.SETUP_GROUPS.twohand
	slotGroups.mainhand = sg.mainhand or {}
	slotGroups.offhand = sg.offhand or {}
	local need = {}
	for _, list in pairs(slotGroups) do
		for _, g in ipairs(list) do need[g] = (need[g] or 0) + 1 end
	end

	-- FLBiS scores exactly only at the character's own level; for another
	-- target the score is its weights for that level over the item's stats.
	local exact = (target == (UnitLevel("player") or target)) and not lookup

	-- 1. Candidates (cached per class, spec lines and target level).
	-- Forever's raid loot Polestar lacks (RaidLoot.lua): FLBiS asked once a
	-- session, here if the background probe hasn't finished.
	local RL = BP.RaidLoot
	if RL and not RL.Done() then
		progress(0, "Asking Forever Leveling BiS about Forever's raid loot…")
		RL.Ensure(function() coroutine.yield() end)
	end
	local keyParts = { classFile, target, opts.anyArmor and "any" or "own", RL and RL.Count() or 0, RL and RL.RecCount() or 0 }
	for _, l in ipairs(lines) do keyParts[#keyParts + 1] = tostring(l.spec) .. "/" .. tostring(l.setup) .. (l.weightsOnly and "/w" or "") end
	local key = table.concat(keyParts, "|")
	local scan = cache.scan
	if not (scan and scan.key == key) then
		phase("read item catalogue")
		progress(0, "Reading Polestar's item catalogue…")
		if not cache.ids then
			cache.ids = {}
			PS.Codex.Each("item", function(id, _, quality, status)
				if (quality or 0) >= 2 and status == nil then cache.ids[#cache.ids + 1] = id end
			end)
		end
		local ids = cache.ids
		phase("rank gear (rough)")
		scan = { key = key, groups = {}, byId = {}, wide = {} }
		budgetAt = debugprofilestop()
		for i, id in ipairs(ids) do
			local rec = PS.ItemDB.Get(id)
			local group = rec and BP.INV_GROUP[rec.inv]
			if group and need[group] and (rec.req or 0) <= target and BP.Usable(rec, classFile, target, opts.anyArmor) then
				-- Its sources with Forever's truth in (F.Patch: content Forever lacks
				-- out), and quest rewards only from quests this class can do that
				-- Forever has: else Naxxramas's Tier 3 quests and other classes'
				-- rewards fill the few places each kind keeps, and pieces that can
				-- be had (the Virtuous Cowl) never get looked at.
				local F = BP.Forever
				local item = (F and F.Patch and F.Patch(id)) or PS.Codex.Item(id)
				local kinds = {}
				for _, src in ipairs(item and item.sources or {}) do
					local k = sourceKind(src)
					if k == "quests" and src.quest then
						if F and F.QuestGone and F.QuestGone(src.quest) then
							k = nil
						else
							local q = PS.Codex.Quest(src.quest)
							if q and q.classes and not BP.ClassAllowed(q.classes, classFile) then k = nil end
						end
					end
					if k then kinds[k] = true end
				end
				if next(kinds) then
					-- A random-roll item: Polestar has no stats to rank it by, so
					-- FLBiS's score, as the roll on your wish list (BP.ScoreLink;
					-- not wished, FLBiS scores only its armor).
					local rolls = BP.RollFree(rec)
					local function roughOf(line)
						if not rolls then return rough(rec, line.weights) end
						if line.weightsOnly or not FLB.ScoreItem then return 0 end
						local okS, v = pcall(FLB.ScoreItem, BP.ScoreLink(id), nil, line.index)
						return (okS and type(v) == "number") and v or 0
					end
					local entry = { id = id, group = group, rough = roughOf(lines[1]), req = rec.req or 0, unique = rec.unique, rec = rec, rolls = rolls or nil }
					scan.byId[id] = entry
					local gk = scan.groups[group] or {}
					scan.groups[group] = gk
					local wk = scan.wide[group] or {}
					scan.wide[group] = wk
					for k in pairs(kinds) do
						gk[k] = gk[k] or {}
						insertTop(gk[k], entry, PER_GROUP_CATEGORY)
						wk[k] = wk[k] or {}
						insertTop(wk[k], entry, WIDE_PER_KIND)
					end
					gk.any = gk.any or {}
					insertTop(gk.any, entry, PER_GROUP_CATEGORY)
					-- The off specs' own best, so an item only they want is not pruned.
					for li = 2, #lines do
						local name = "line" .. li
						gk[name] = gk[name] or {}
						insertTop(gk[name], { id = id, group = group, rough = roughOf(lines[li]), req = entry.req, unique = entry.unique, rec = rec, rolls = entry.rolls }, PER_GROUP_CATEGORY)
					end
				end
			end
			if debugprofilestop() - budgetAt > BUDGET_MS then
				progress(0.4 * i / #ids, "Ranking gear for level " .. target .. "…")
				coroutine.yield()
				budgetAt = debugprofilestop()
			end
		end
		-- Forever's raid loot (RaidLoot.lua): a raid's, scored by FLBiS (no
		-- stats from Polestar to rank it roughly by).
		local added = 0
		for _, id in ipairs(RL and RL.Ids() or {}) do
			local rec = RL.Rec(id)
			local group = rec and BP.INV_GROUP[rec.inv]
			if group and need[group] and target >= 60 and BP.Usable(rec, classFile, target, opts.anyArmor) and RL.ClassOK(id) then
				-- (A spec FLBiS has no line for: by its weights, over the stats the game's tooltip gave.)
				local function lineScore(line)
					if line.weightsOnly then return rough(rec, line.weights) end
					local okS, v = pcall(FLB.ScoreItem, id, nil, line.index)
					return (okS and type(v) == "number") and v or 0
				end
				local sc = lineScore(lines[1])
				if sc > 0 then
					local entry = { id = id, group = group, rough = sc, req = rec.req, rec = rec }
					scan.byId[id] = entry
					local gk = scan.groups[group] or {}
					scan.groups[group] = gk
					gk.raids = gk.raids or {}
					insertTop(gk.raids, entry, PER_GROUP_CATEGORY)
					local wk = scan.wide[group] or {}
					scan.wide[group] = wk
					wk.raids = wk.raids or {}
					insertTop(wk.raids, entry, WIDE_PER_KIND)
					gk.any = gk.any or {}
					insertTop(gk.any, entry, PER_GROUP_CATEGORY)
					for li = 2, #lines do
						local name = "line" .. li
						gk[name] = gk[name] or {}
						insertTop(gk[name], { id = id, group = group, rough = lineScore(lines[li]), req = rec.req, rec = rec }, PER_GROUP_CATEGORY)
					end
					added = added + 1
				end
			end
		end
		count("Forever raid items (FLBiS)", added)
		cache.scan = scan
		count("items in catalogue", #ids)
	else
		count("catalogue scan (cached)")
	end
	-- What Swap to's wider list scores by (BP.SwapWide), as this run planned.
	scan.lines, scan.exact, scan.slotGroups = lines, exact, slotGroups

	-- 2a. Pools: the rough best per group and content kind, plus wished and pinned items.
	phase("load item data")
	local pools, all = {}, {}
	for g in pairs(need) do
		local seen, pool = {}, {}
		local function add(e)
			-- (A pin beats a skip: pinning it again is asking for it.)
			if e and not seen[e.id] and not bl.item[e.id] and (pinned[e.id] or not s.skips[e.id]) then
				seen[e.id] = true; pool[#pool + 1] = e; all[#all + 1] = { e = e, off = (g == "woh") }
			end
		end
		for _, list in pairs(scan.groups[g] or {}) do
			for i, e in ipairs(list) do if i <= EXACT_PER_GROUP then add(e) end end
		end
		for id in pairs(wish) do local e = scan.byId[id]; if e and e.group == g then add(e) end end
		for id in pairs(pinned) do local e = scan.byId[id]; if e and e.group == g then add(e) end end
		pools[g] = pool
	end
	count("candidates scored", #all)

	-- 2b. Scores per spec line: FLBiS's own (ScoreItem, per spec line) at the
	-- character's level, else its weights for the target level.
	local scoreBase
	-- A set piece's share of the bonus it helps complete (Sets.lua), on top
	-- of its own stats: FLBiS's score has the piece alone.
	local bonusCache = {}
	-- Raid BiS (or a look-up, which isn't your gear): sets on equal terms.
	local raidBis = (lookup and true) or BP.TargetMode() == "bis"
	local function setBonus(id, line)
		local k = id .. ":" .. tostring(line.key or line.index or 1)
		local v = bonusCache[k]
		if v == nil then
			local SB = BP.Sets and BP.Sets.BonusCredit
			-- Raid BiS: the end state, every set on equal terms (not what you wear).
			local ok, c = pcall(SB or function() return 0 end, id, line.weights, raidBis)
			v = (ok and type(c) == "number") and c or 0
			bonusCache[k] = v
		end
		return v
	end
	BP._setBonus = setBonus
	local function scoreOf(e, off, line)
		local sc, loading = scoreBase(e, off, line)
		if type(sc) == "number" and sc > 0 then sc = sc + setBonus(e.id, line) end
		return sc, loading
	end
	function scoreBase(e, off, line)
		if not exact or line.weightsOnly then
			local rec = e.rec or (scan.byId[e.id] and scan.byId[e.id].rec)
			return rec and rough(rec, line.weights) or false
		end
		-- (A wished random-roll item: as that roll, BP.ScoreLink.)
		local link = BP.ScoreLink(e.id)
		local k = tostring(link) .. (off and "o" or "") .. ":" .. tostring(line.index or 1)
		local v = cache.scores[k]
		if v ~= nil then return v end
		local sc, loading = FLB.ScoreItem(link, off, line.index)
		if loading then return nil, true end
		cache.scores[k] = sc or false
		return sc or false
	end
	if exact then
		local waiting = {}
		for _, x in ipairs(all) do
			local _, loading = scoreOf(x.e, x.off, lines[1])
			if loading then
				waiting[#waiting + 1] = x
				if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(x.e.id) end
			end
		end
		local deadline = GetTime() + 3
		while #waiting > 0 and GetTime() < deadline do
			progress(0.45, "Loading item data… (" .. #waiting .. " left)")
			coroutine.yield()
			local left = {}
			for _, x in ipairs(waiting) do
				local _, loading = scoreOf(x.e, x.off, lines[1])
				if loading then left[#left + 1] = x end
			end
			waiting = left
		end
		-- Items the client still has not loaded: estimated from their stats with
		-- the same weights, scaled to FLBiS's scale by the loaded ones (so no item
		-- drops out of a plan just because its data was slow that login).
		if #waiting > 0 then
			local ratios = {}
			for _, x in ipairs(all) do
				local sc = cache.scores[x.e.id .. (x.off and "o" or "") .. ":" .. tostring(lines[1].index or 1)]
				local rec = x.e.rec or (scan.byId[x.e.id] and scan.byId[x.e.id].rec)
				local r = rec and rough(rec, lines[1].weights)
				if sc and sc > 0 and r and r > 0 then ratios[#ratios + 1] = sc / r end
			end
			table.sort(ratios)
			local k = ratios[math.max(1, math.floor(#ratios / 2 + 0.5))] or 1
			for _, x in ipairs(waiting) do
				for _, line in ipairs(lines) do
					local rec = x.e.rec or (scan.byId[x.e.id] and scan.byId[x.e.id].rec)
					local sk = x.e.id .. (x.off and "o" or "") .. ":" .. tostring(line.index or 1)
					cache.scores[sk] = rec and (rough(rec, line.weights) * k) or false
					cache.estimates[sk] = true -- asked again next run, once the item has loaded
				end
				x.e.estimated = true
			end
		end
		count("items estimated (data still loading after 3 s)", #waiting)
	else
		count("scored with level " .. target .. " weights (approximate)", #all)
	end

	-- What judged sources depend on besides the item: the target level and
	-- FLBiS's boss and dungeon blacklists (cache.judged). Standing and learned
	-- gates clear it (BP.ClearChainCache), your pace too, and Auction House
	-- prices (a craft's reagents) when you leave the Auction House.
	local judgeKey
	do
		local n = {}
		for _, k in ipairs({ "boss", "dungeon" }) do
			local ids = {}
			for id in pairs(bl[k] or {}) do ids[#ids + 1] = tostring(id) end
			table.sort(ids)
			n[#n + 1] = table.concat(ids, ",")
		end
		-- (and the Faire switch, which lets its vendors through, and your PvP rank, which times rank gear)
		local rank = BP.PvPRank and BP.PvPRank() or 0
		judgeKey = classFile .. "|" .. target .. "|" .. table.concat(n, ";") .. "|" .. (s.content.faire and "F" or "") .. tostring(rank) .. "|"
	end

	-- 2c. Sources, best score first, until each group has its picks and alternatives.
	phase("ask Polestar for sources")
	local scored = {}
	-- BiS as the lists count it, per group (the slots' `top`): the best by
	-- score with any source Polestar knows, even one the plan can't use (a
	-- craft whose pattern is luck: Truefaith Vestments), raids and PvP only
	-- when on, never another class's gear. { { id, score } ... }, best first.
	local listTop = {}
	-- A row's kind for BiS: a quest reward whose chain only a raid opens
	-- (the Head of Onyxia's rings and necks) is a raid's, as the plan judges it.
	local function listKind(row)
		local src = row.src or row
		local k = sourceKind(src)
		if k == "quests" and src.quest then
			if BP.Forever and BP.Forever.QuestGone(src.quest) then return nil end
			local okC, _, reps, flags = pcall(chainSeconds, src.quest)
			if okC and flags and flags.gone then return nil end
			if okC and flags and flags.raid then return "raids" end
			for _, n in ipairs(okC and reps or {}) do if RAID_REP[n.faction] then return "raids" end end
		end
		return k
	end
	-- The kinds of source a list counts for an item: rows that fit you (the
	-- other faction's, a race's or class's don't; a level, standing or skill
	-- to earn does), with raids, PvP and the Auction House only when on.
	local function rowKinds(rows, anyRaid)
		local out = {}
		for _, row in ipairs(rows or {}) do
			local fits = not (row.available == false and not OK_WHY[row.why]) and rowFitsCharacter(row, me)
			local k = fits and listKind(row)
			if k and (k ~= "raids" or s.content.raids or anyRaid) and (k ~= "pvp" or s.content.pvp) and (k ~= "auction" or s.content.auction)
				and not gateOnly(row, rows) then out[k] = true end
		end
		return out
	end
	local function listable(rows, itemId)
		if classLocked(rows) then return false end
		-- Forever's Tier 1 (crafted too): raid content.
		if BP.Forever and BP.Forever.RAID_ITEMS[itemId] and not s.content.raids then return false end
		-- PvP rank and honor gear (a vendor's, behind its rank): PvP's, all its rows.
		if not s.content.pvp then
			if isPvpItem(itemId) then return false end
			for _, row in ipairs(rows) do if row.type == "pvp" then return false end end
		end
		-- Yours already (worn, bags, bank): on the list however you got it,
		-- a quest you have done or a drop gone since (Fordring's Seal).
		if not lookup and BP.Sets and BP.Sets.Have(itemId) then return true end
		return next(rowKinds(rows)) ~= nil
	end
	-- A source behind a long reputation grind, with Rep grinds off: its need, or nil.
	local function longGrind(j)
		if s.content.grinds then return nil end
		for _, n in ipairs(j and j.repNeeds or {}) do
			if (n.standing or 0) >= GRIND_STANDING or (n.seconds or 0) > GRIND_HOURS * 3600 then return n end
		end
		return nil
	end
	BP._longGrind = longGrind
	-- Yours (worn, bags, bank, or your spec's gear set): picked at no cost.
	local function ownedAny(id)
		if lookup then return false end
		if BP.Sets and BP.Sets.Have(id) then return true end
		local rec = PS.ItemDB.Get(id)
		local grp = rec and BP.INV_GROUP[rec.inv]
		local own = grp and BP.OwnedItems and BP.OwnedItems()[grp]
		return own and own[id] and true or false
	end
	-- The swap list (the Gear tab's "Swap to"): per group, per source kind,
	-- the best CHOICE_N by score, as FLBiS lists each source's top items.
	local choiceTop = {}
	-- Raids off (pre-raid): each group's best raid gear, RAID_NEXT of it, as
	-- what comes next once a slot's pre-raid best is yours. It's never a pick.
	-- { { id, score, where } }, best first.
	local raidTop = {}
	local function addRaidNext(g, id, score, rows, j)
		if s.content.raids or lookup then return end
		if classLocked(rows) or listable(rows, id) then return end -- (listed already: not raid-only)
		local isRaid = (BP.Forever and BP.Forever.RAID_ITEMS[id]) or rowKinds(rows, true).raids
		if not isRaid then return end
		local l = raidTop[g] or {}
		raidTop[g] = l
		if #l >= RAID_NEXT then return end
		local where = j and ((j.bundle and j.bundle.name) or (j.row and j.row.zone)) or nil
		l[#l + 1] = { id = id, score = score, where = where }
		-- In Swap to too, as its Raids column: a pin plans it.
		local byKind = choiceTop[g] or {}
		choiceTop[g] = byKind
		byKind.raids = byKind.raids or {}
		if #byKind.raids < CHOICE_N then table.insert(byKind.raids, { id = id, score = score, kind = "raids" }) end
	end
	local function addChoice(g, id, score, rows)
		if not listable(rows, id) then return end
		local byKind = choiceTop[g] or {}
		choiceTop[g] = byKind
		local kinds = rowKinds(rows)
		if not next(kinds) then kinds = { owned = true } end -- yours, however you got it
		for k in pairs(kinds) do
			local l = byKind[k] or {}
			byKind[k] = l
			if #l < CHOICE_N then l[#l + 1] = { id = id, score = score, kind = k } end
		end
	end
	local function choicesFull(g)
		local byKind = choiceTop[g]
		if not byKind or not next(byKind) then return false end
		for _, l in pairs(byKind) do if #l < CHOICE_N then return false end end
		return true
	end
	local gi, groupCount = 0, 0
	for _ in pairs(pools) do groupCount = groupCount + 1 end
	budgetAt = debugprofilestop()
	for g, pool in pairs(pools) do
		gi = gi + 1
		progress(0.5 + 0.5 * gi / groupCount, "Asking Polestar where they come from… (" .. g .. ")")
		-- Each line's score, then (with several lines) the average share of
		-- each line's best in the group: an item good for both specs wins.
		local list, best = {}, {}
		for _, e in ipairs(pool) do
			local per, any = {}, false
			for li, line in ipairs(lines) do
				local sc = scoreOf(e, g == "woh", line) or 0
				per[li] = sc
				if sc > 0 then any = true end
				if sc > (best[li] or 0) then best[li] = sc end
			end
			if any then list[#list + 1] = { e = e, per = per } end
		end
		for _, x in ipairs(list) do
			if #lines == 1 then
				x.score = x.per[1]
			else
				local sum = 0
				x.linePct = {}
				for li in ipairs(lines) do
					local pct = (best[li] or 0) > 0 and x.per[li] / best[li] or 0
					x.linePct[li] = pct
					sum = sum + pct
				end
				x.score = sum / #lines
			end
		end
		table.sort(list, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.e.id < b.e.id end)
		-- Sourced until even Low effort has its picks and alternatives: any
		-- slot can be set to any effort (BP.SetSlotEffort), and what fits Low
		-- fits Medium and High too.
		local out, allowed, past = {}, 0, 0
		local want = (need[g] or 1) + 4
		for _, x in ipairs(list) do
			local e = x.e
			local mine = ownedAny(e.id)
			local must = wish[e.id] or pinned[e.id] or mine
			-- Past the picks and the list: only looked up for the swap list
			-- (CHOICE_N per source, as FLBiS lists them), CHOICE_SCAN more at most.
			local browse = false
			if allowed >= want and #out > 0 and not must and #(listTop[g] or {}) >= LIST_N then
				if past >= CHOICE_SCAN or choicesFull(g) then break end
				past, browse = past + 1, true
			end
			local rows = cache.rows[e.id]
			if rows then
				count("source lookups (cached)")
			else
				local t = debugprofilestop()
				rows = BP.ItemSources(e.id, true)
				local ms = debugprofilestop() - t
				cache.rows[e.id] = rows
				count("source lookups")
				if ms > 15 then log.slow[#log.slow + 1] = { id = e.id, ms = ms } end
			end
			if lookup then rows = lookupRows(rows, e.id, me) end
			if browse then
				addChoice(g, e.id, x.score, rows)
			else
			-- open: the quickest source your content and gold allow, however long;
			-- openBundle: the quickest of those that shares runs (bundling pass).
			-- Each slot's effort then takes them or not (viewFor).
			local open, openBundle, bestAny
			local jk = judgeKey .. e.id
			local judged = cache.judged[jk]
			if judged then
				count("sources judged (cached)")
			else
				judged = {}
				if not classLocked(rows) then
					for _, row in ipairs(rows) do
						if not gateOnly(row, rows) then
							local j = judgeRow(row, target, bl, e.id, me)
							if j then judged[#judged + 1] = j end
						end
					end
				end
				cache.judged[jk] = judged
			end
			local grindOnly = #judged > 0 and not mine and not must
			for _, j in ipairs(judged) do
				if not bestAny or j.seconds < bestAny.seconds then bestAny = j end
				if not longGrind(j) then grindOnly = false end
				if s.content[j.kind] and not (noGold and (j.gold or 0) > 0) and (must or not longGrind(j)) then
					if not open or j.seconds < open.seconds then open = j end
					if j.bundle and (not openBundle or j.seconds < openBundle.seconds) then openBundle = j end
				end
			end
			local lt = listTop[g] or {}
			listTop[g] = lt
			if #lt < LIST_N and not grindOnly and listable(rows, e.id) then lt[#lt + 1] = { id = e.id, score = x.score } end
			if not grindOnly then addChoice(g, e.id, x.score, rows) end
			local rj
			for _, jj in ipairs(judged) do if jj.kind == "raids" and (not rj or jj.seconds < rj.seconds) then rj = jj end end
			addRaidNext(g, e.id, x.score, rows, rj or bestAny)
			-- Yours already (worn, bags, bank, your spec's gear set): nothing to
			-- go and get, so it fits any effort, and needs no source to be picked.
			-- Pinned, but no source judged usable (a pattern Forever can't teach,
			-- a drop BiS Path leaves out): a pin is planned anyway, from where
			-- the game says it comes from, unguided.
			if not bestAny and pinned[e.id] and not mine then
				local row = rows and rows[1]
				local src = row and (row.src or row) or {}
				bestAny = { kind = sourceKind(src) or "vendors", seconds = 0, gold = 0, row = row, noGuide = true, pinOnly = true }
				open = bestAny
			end
			if mine then
				local base = open or bestAny
				local o = {}
				for k, v in pairs(base or { kind = "owned", gold = 0 }) do o[k] = v end
				o.seconds, o.gold, o.owned = 0, 0, true
				open, bestAny = o, bestAny or o
			end
			if bestAny then
				local rec = e.rec or (scan.byId[e.id] and scan.byId[e.id].rec)
				out[#out + 1] = { id = e.id, group = g, score = x.score, linePct = x.linePct, req = e.req, unique = e.unique, ilvl = rec and rec.ilvl or 0,
					open = open, openBundle = openBundle, anySrc = bestAny, wish = wish[e.id], pinned = pinned[e.id], grind = grindOnly or nil }
				if open and open.seconds <= lowCap then allowed = allowed + 1 end
			end
			end
			tick()
		end
		scored[g] = out
	end

	-- 3. Picks per slot.
	phase("pick per slot")
	local plan = { target = target, targetMode = BP.TargetMode(), effort = s.effort, spec = lines[1].spec or spec, setup = setup, weaponPref = s.weaponSetup or false, classFile = classFile, slots = {}, lines = lines, exact = exact, specMode = mode,
		specPin = (not opts.spec and not lookup and BP.PinnedSpec) and BP.PinnedSpec() or nil }
	-- The best you own for the slot (Zone.lua's BP.OwnedCompare: worn, bags,
	-- and the gear set of the spec you plan for; weapons as your hands, rings
	-- and trinkets against the weaker of your best two). -> item's total, the
	-- yardstick's total, or nil.
	local function ownedRef(id, line)
		if lookup or not BP.OwnedCompare then return nil end
		return BP.OwnedCompare(id, function(oid)
			if line.weightsOnly or not FLB.ScoreItem then
				local rec = PS.ItemDB.Get(oid)
				return rec and rough(rec, line.weights)
			end
			local okS, v = pcall(FLB.ScoreItem, oid, nil, line.index)
			return okS and v or nil
		end)
	end
	-- An item you own but don't wear: in your bags or bank, or in the gear
	-- set of the spec you plan for.
	local function ownsIt(id)
		if lookup or not BP.OwnedItems then return false end
		local rec = PS.ItemDB.Get(id)
		local g = rec and BP.INV_GROUP[rec.inv]
		local own = g and BP.OwnedItems()[g]
		local banked = BP.Have and (tonumber(BP.Have(id)) or 0) > 0
		if not ((own and own[id]) or banked) then return false end
		for inv = 1, 18 do -- worn (a ring in your other ring slot too): not in your bags
			if GetInventoryItemID and GetInventoryItemID("player", inv) == id then return false end
		end
		return true
	end
	-- FLBiS's gain over what is worn, per line; "have" only when no line gains.
	-- When something you hold beats what you wear (Redemption in your bags),
	-- the gain is over that instead.
	local function gains(en, id)
		en.gains, en.value = {}, 0
		if lookup then return end -- another class: nothing worn to gain over
		local known, up = false, false
		for li, line in ipairs(lines) do
			local gk = tostring(BP.ScoreLink(id)) .. ":" .. line.key
			local gc = cache.gains[gk]
			if not gc and line.weightsOnly then
				-- By its weights: the item over what you wear in the slot.
				local rec = PS.ItemDB.Get(id)
				local mine = rec and rough(rec, line.weights)
				local worn = 0
				local inv = en.slot and en.slot.inv
				local link = inv and GetInventoryItemLink and GetInventoryItemLink("player", inv)
				local wid = link and tonumber(link:match("item:(%d+)"))
				local wrec = wid and PS.ItemDB.Get(wid)
				if wrec then worn = rough(wrec, line.weights) end
				gc = { gn = mine and (mine - worn) or nil, sc = mine }
				cache.gains[gk] = gc
			end
			if not gc then
				local link = BP.ScoreLink(id)
				local gn = FLB.GetGain(link, line.index)
				if gn == nil then gn = FLB.GetGain(link, line.index, { later = true }) end
				local sc
				if FLB.ScoreItem then
					local okS, v = pcall(FLB.ScoreItem, link, nil, line.index)
					if okS and type(v) == "number" then sc = v end
				end
				gc = { gn = gn, sc = sc }
				-- (an answer FLBiS hasn't got yet is asked again next run)
				if gn ~= nil then cache.gains[gk] = gc end
			end
			local gn = gc.gn
			if gn ~= nil and type(gc.sc) == "number" then
				local cand, ref = ownedRef(id, line)
				if ref and ref > (gc.sc - gn) + 0.05 then gn = cand - ref end
			end
			-- Raid BiS (the end state): the pick's score against the worn piece's,
			-- set bonuses on equal terms, not FLBiS's gain for one swap (which
			-- counts breaking your worn set, so a worn Tier 0.5 piece always won).
			local wornSc
			if raidBis and type(gc.sc) == "number" then
				local inv = en.slot and en.slot.inv
				local wid = inv and GetInventoryItemID and GetInventoryItemID("player", inv)
				if wid and wid ~= id then
					local okW, w = pcall(FLB.ScoreItem, BP.ScoreLink(wid), nil, line.index)
					if okW and type(w) == "number" then wornSc = w end
				elseif wid == id then
					wornSc = gc.sc
				end
			end
			if wornSc then
				local inv = en.slot and en.slot.inv
				local wid = inv and GetInventoryItemID and GetInventoryItemID("player", inv)
				gn = (gc.sc + setBonus(id, line)) - (wornSc + (wid and setBonus(wid, line) or 0))
			elseif gn ~= nil then
				-- The set bonuses each side carries (FLBiS's gain has none for a
				-- set you'd only complete): this piece's share less the worn one's.
				local inv = en.slot and en.slot.inv
				local wid = inv and GetInventoryItemID and GetInventoryItemID("player", inv)
				gn = gn + setBonus(id, line) - (wid and wid ~= id and setBonus(wid, line) or 0)
			end
			en.gains[li] = gn
			if gn ~= nil then
				known = true
				if gn > 0 then up = true; en.value = en.value + gn end
			end
		end
		en.gain = en.gains[1]
		en.have = known and not up
		-- Yours already, in your bags or your spec's gear set (Holy gear while
		-- you wear Shadow): nothing to go and get. Equip it.
		local inBags = not en.have and ownsIt(id)
		if inBags then en.have, en.inBags = true, true end
		-- Worn already (in the pair's other slot too): nothing to get either.
		if not en.have and not lookup and BP.Sets and BP.Sets.Have(id) then en.have = true end
		if not known then en.value = 0.5 end -- unknown gain: a small default, never zero
		-- How much better than what you wear, in percent (as Polestar shows it:
		-- the gain's share of the worn piece's score). An empty slot has none.
		local sum, n, empty = 0, 0, false
		for li, line in ipairs(lines) do
			local gn = en.gains[li]
			local gc = cache.gains[tostring(BP.ScoreLink(id)) .. ":" .. line.key]
			local sc = gc and gc.sc
			if not gc and gn and gn > 0 and FLB.ScoreItem and not line.weightsOnly then
				local okS, v = pcall(FLB.ScoreItem, BP.ScoreLink(id), nil, line.index)
				if okS and type(v) == "number" then sc = v end
			end
			if gn and gn > 0 then
				if type(sc) == "number" then
					local old = sc - gn
					if old > 0 then sum, n = sum + gn / old * 100, n + 1 else empty = true end
				end
			end
		end
		en.newSlot = empty or nil
		en.gainPct = (not empty and n > 0) and (sum / n) or nil
		-- Under your threshold: not worth the trip (a starred or pinned item still is).
		local min = s.minUpgrade
		en.small = (min and min > 0 and en.gainPct and en.gainPct < min and not en.have
			and en.why ~= "wish" and en.why ~= "pinned" and not en.chase) or nil
	end
	BP._gains = gains
	-- A candidate as a slot with cap `cap` sees it: src, its quickest source
	-- if that fits the cap; over, a source past it that shares runs (for the
	-- bundling pass). A copy: the ring and weapon groups feed two slots, each
	-- with its own effort.
	local function viewFor(c, cap)
		local v = {}
		for k, val in pairs(c) do v[k] = val end
		v.src = (c.open and c.open.seconds <= cap) and c.open or nil
		v.over = (not v.src and c.openBundle) or nil
		return v
	end
	-- What a pick gains (FLBiS), without touching a slot's entry.
	local function gainOf(id, slot)
		local t = { slot = slot }
		gains(t, id)
		return t
	end
	local taken = {}
	local takenTier = {}
	for _, t in ipairs(BP.EFFORTS) do takenTier[t] = {} end
	plan.slotEffort = {}
	for _, slot in ipairs(BP.SLOTS) do
		local effort = slotEffort(slot.key)
		local chase = (s.chase and s.chase[slot.key]) and true or nil
		local cap = chase and math.huge or capOf(effort)
		local pool, ref = {}, 0
		for _, g in ipairs(slotGroups[slot.key]) do
			for _, c in ipairs(scored[g] or {}) do
				pool[#pool + 1] = viewFor(c, cap)
				-- (Gear behind a pre-raid's grind isn't the yardstick for the others,
				-- nor raid gear while Raids is off: it's "next", not on the list.)
				local raidOff = not s.content.raids and c.anySrc and c.anySrc.kind == "raids" and not c.open
				if c.score > ref and not c.grind and not raidOff then ref = c.score end
			end
		end
		-- Equal scores: the higher item level, then the item id (never by chance).
		table.sort(pool, function(a, b)
			if a.score ~= b.score then return a.score > b.score end
			if (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) > (b.ilvl or 0) end
			return a.id < b.id
		end)
		-- The slot's best by score, 1st to 5th (LIST_N): what BiS and 2nd mean in a
		-- dungeon (Moments.PlanRank), apart from what the plan picked. As BiS
		-- lists count them: any source, crafted and over your effort too, but
		-- raids and PvP only when the plan has them on (pre-raid BiS with
		-- raids off).
		local cands = {}
		for _, g in ipairs(slotGroups[slot.key]) do
			for _, c in ipairs(listTop[g] or {}) do cands[#cands + 1] = c end
		end
		table.sort(cands, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end)
		local top, topScore, seenTop = {}, {}, {}
		for _, c in ipairs(cands) do
			if #top >= LIST_N then break end
			if not seenTop[c.id] then seenTop[c.id] = true; top[#top + 1] = c.id; topScore[#topScore + 1] = c.score end
		end
		-- The swap list: each source's best CHOICE_N, best first within a source.
		local choices, byKind = {}, {}
		for _, g in ipairs(slotGroups[slot.key]) do
			for k, l in pairs(choiceTop[g] or {}) do
				byKind[k] = byKind[k] or {}
				for _, c in ipairs(l) do table.insert(byKind[k], c) end
			end
		end
		for k, l in pairs(byKind) do
			table.sort(l, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end)
			for i = 1, math.min(CHOICE_N, #l) do choices[#choices + 1] = { id = l[i].id, score = l[i].score, kind = k } end
		end
		-- Raid gear to go for next (pre-raid plans): the groups' best, merged.
		local raidNext, seenR = {}, {}
		for _, g in ipairs(slotGroups[slot.key]) do
			for _, c in ipairs(raidTop[g] or {}) do
				if not seenR[c.id] then seenR[c.id] = true; raidNext[#raidNext + 1] = c end
			end
		end
		table.sort(raidNext, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.id < b.id end)
		for i = #raidNext, RAID_NEXT + 1, -1 do raidNext[i] = nil end
		local function free(c) return not (taken[c.id] and (c.unique or c.group == "finger" or c.group == "trinket" or c.group == "w1h")) end
		local pick, why
		-- Looking for an upgrade: what you have (or no better) is out.
		local owned = {}
		local function upgrade(c)
			if not chase then return true end
			if owned[c.id] == nil then owned[c.id] = gainOf(c.id, slot).have or false end
			return not owned[c.id]
		end
		local pinId = s.pins[slot.key]
		for _, c in ipairs(pool) do
			if pinId and c.id == pinId and free(c) then pick, why = c, "pinned"; break end
		end
		if not pick then
			for _, c in ipairs(pool) do
				if c.wish and free(c) and upgrade(c) then pick, why = c, "wish"; break end
			end
		end
		if not pick then
			for _, c in ipairs(pool) do
				if c.src and free(c) and upgrade(c) then pick, why = c, "best"; break end
			end
			-- Prefer higher item level (an option): among picks within 2% of the
			-- best score, the one with the highest item level.
			if pick and s.preferIlvl then
				local floor = pick.score * 0.98
				for _, c in ipairs(pool) do
					if c ~= pick and c.src and free(c) and upgrade(c) and c.score >= floor and (c.ilvl or 0) > (pick.ilvl or 0) then
						pick, why = c, "ilvl"
					end
				end
			end
		end
		local entry = { slot = slot, ref = ref, top = top, topScore = topScore, empty = (#slotGroups[slot.key] == 0), effort = effort,
			custom = (s.slotEffort and s.slotEffort[slot.key]) and true or nil, cap = cap, chase = chase, choices = choices, raidNext = (#raidNext > 0) and raidNext or nil }
		if entry.custom then plan.slotEffort[slot.key] = effort end
		-- The slot's best at each effort, to compare before choosing (BP.TierTotals):
		-- the best-scoring item whose quickest source fits that effort.
		entry.tiers = {}
		for _, t in ipairs(BP.EFFORTS) do
			local tcap = capOf(t)
			for _, c in ipairs(pool) do
				local tk = takenTier[t]
				local freeT = not (tk[c.id] and (c.unique or c.group == "finger" or c.group == "trinket" or c.group == "w1h"))
				if c.open and c.open.seconds <= tcap and freeT then
					tk[c.id] = true
					local gt = gainOf(c.id)
					entry.tiers[t] = { id = c.id, score = c.score, pct = ref > 0 and c.score / ref or 1, src = c.open,
						gain = gt.gain, gainPct = gt.gainPct, newSlot = gt.newSlot, value = gt.value, have = gt.have, small = gt.small }
					break
				end
			end
		end
		if pick then
			taken[pick.id] = true
			entry.pick, entry.why = pick, why
			entry.pct = ref > 0 and pick.score / ref or 1
			entry.src = pick.src or pick.anySrc
			gains(entry, pick.id)
			-- A set piece worn here, given up for the pick: the bonus it costs.
			if not lookup and slot.inv and BP.Sets and BP.Sets.LossOf then
				local wornId = GetInventoryItemID and GetInventoryItemID("player", slot.inv)
				local okL, loss = pcall(BP.Sets.LossOf, pick.id, wornId)
				if okL and loss and wornId ~= pick.id then entry.setLoss = loss end
			end
			-- Nothing here beats what you have: the row shows yours (worn, or the
			-- better one you own), never the plan's lesser pick.
			-- Pinned and not yours: it's what you chose to go and get, shown as
			-- that, never swapped back for what you wear.
			if why == "pinned" and entry.have and not entry.inBags and not (BP.Sets and BP.Sets.Have(pick.id)) then
				entry.have = false
				if (entry.value or 0) <= 0 then entry.value = 0.5 end
			end
			if entry.have and not entry.inBags then
				local inv = slot.inv
				local worn = inv and GetInventoryItemID and GetInventoryItemID("player", inv)
				local _, best, bestId = ownedRef(pick.id, lines[1])
				local wornSc = worn and ownedRef(worn, lines[1])
				local keep = (bestId and best and (not wornSc or best > wornSc)) and bestId or worn
				if keep and keep ~= pick.id then
					entry.keep = keep
					entry.moreBase = (keep == bestId and best) or wornSc or nil
				end
			end
			entry.alts = {}
			for _, c in ipairs(pool) do
				if c ~= pick and c.src and free(c) then entry.alts[#entry.alts + 1] = c end
				if #entry.alts >= 4 then break end
			end
			-- Everything better than the pick, whatever it takes (a raid drop
			-- weeks away too): the right-click menu's options, each one pinned
			-- when chosen (a pin wins whatever the effort).
			-- Better than what the row shows: the item you keep when that's
			-- yours (the pick itself too, when it beats it: your other
			-- trinket moved over), else the pick.
			local base = entry.moreBase or pick.score
			entry.moreBase = base
			entry.more = {}
			for _, c in ipairs(pool) do
				if c.score <= base then break end
				if c.id ~= entry.keep and (c == pick and entry.keep or (c ~= pick and (c.src or c.anySrc) and free(c) and upgrade(c))) then
					entry.more[#entry.more + 1] = c
				end
				if #entry.more >= 8 then break end
			end
		end
		entry.pool = pool
		plan.slots[#plan.slots + 1] = entry
	end

	-- Quests with items you need (the Quests tab): every quest reward that is
	-- an upgrade, whatever your effort, with how its chain rates (time, gold,
	-- a dungeon or an elite on the way). One entry per quest: its rewards that
	-- you'd gain from, best first (you take one).
	if not lookup and not opts.spec then
		phase("quest upgrades")
		plan.quests = BP.QuestUpgradesFrom({
			groups = scan.groups, byId = scan.byId, need = need, slotGroups = slotGroups,
			skip = function(id) return bl.item[id] or (s.skips[id] and not pinned[id]) end,
			rows = function(id)
				local rows = cache.rows[id]
				if not rows then rows = BP.ItemSources(id, true); cache.rows[id] = rows end
				return rows
			end,
			judge = function(row, id) return judgeRow(row, target, bl, id, me) end,
			gain = function(id, slot) local t = { slot = slot }; gains(t, id); return t end,
			raids = s.content.raids, pvp = s.content.pvp, tick = tick,
		})
	end

	-- Bundling pass: a better item whose own source is over the effort cap
	-- may cost little on top of runs the plan already makes (another drop in
	-- a dungeon you run anyway). Take it when what it adds fits the cap.
	phase("bundle runs")
	local function chosen(except)
		local list = {}
		for _, en in ipairs(plan.slots) do
			if en ~= except and en.pick and en.src and not en.have and not en.small then list[#list + 1] = en.src end
		end
		return list
	end
	for _, en in ipairs(plan.slots) do
		if (en.pick and en.why == "best") or (not en.pick and en.pool) then
			local others = chosen(en)
			local base = BP.TogetherSeconds(others)
			local floor = en.pick and en.pick.score or 0
			for _, c in ipairs(en.pool or {}) do
				if c.score <= floor then break end
				if c.over and not taken[c.id] then
					local list = { c.over }
					for _, o in ipairs(others) do list[#list + 1] = o end
					local added = BP.TogetherSeconds(list) - base
					if added <= en.cap then
						if en.pick then taken[en.pick.id] = nil end
						taken[c.id] = true
						en.pick, en.src, en.why = c, c.over, "bundled"
						en.added = added
						en.pct = (en.ref or 0) > 0 and c.score / en.ref or 1
						en.alts = en.alts or {}
						gains(en, c.id)
						count("upgrades found by bundling")
						break
					end
				end
			end
		end
	end

	-- Opposed factions: you can only climb with one of the Desolace centaur
	-- clans (each one's quests and kills cost you the other), and the Bloodsail
	-- Buccaneers against the goblin towns. A plan whose picks want both keeps
	-- the side you already stand better with (else the picks worth more) and
	-- swaps the other side's picks for their next choice.
	phase("faction conflicts")
	local function sideOf(name)
		name = (name or ""):lower()
		if name:find("gelkis", 1, true) then return "centaur", "gelkis" end
		if name:find("magram", 1, true) then return "centaur", "magram" end
		if name:find("bloodsail", 1, true) then return "pirates", "bloodsail" end
		if name:find("booty bay", 1, true) or name:find("ratchet", 1, true) or name:find("gadgetzan", 1, true)
			or name:find("everlook", 1, true) then return "pirates", "goblins" end
	end
	local function sidesOf(src)
		local out = {}
		for _, r in ipairs(src and src.repNeeds or {}) do
			local war, side = sideOf(r.name)
			if war then out[war] = { side = side, faction = r.faction } end
		end
		return out
	end
	local wars = {} -- war -> side -> { value, standing, entries }
	for _, en in ipairs(plan.slots) do
		if en.pick and en.src and not en.have and not en.small then
			for war, info in pairs(sidesOf(en.src)) do
				wars[war] = wars[war] or {}
				local w = wars[war][info.side] or { value = 0, standing = standing(info.faction), entries = {} }
				wars[war][info.side] = w
				w.value = w.value + (en.value or 0)
				table.insert(w.entries, en)
			end
		end
	end
	plan.conflicts = {}
	for war, sides in pairs(wars) do
		local keep, drop
		local names = {}
		for side in pairs(sides) do names[#names + 1] = side end
		table.sort(names) -- a fixed order: the same plan every time on a full tie
		for _, side in ipairs(names) do
			local w = sides[side]
			if not keep or w.standing > sides[keep].standing or (w.standing == sides[keep].standing and w.value > sides[keep].value) then keep = side end
		end
		for side, w in pairs(sides) do
			if side ~= keep then
				drop = side
				for _, en in ipairs(w.entries) do
					local swapped
					for _, alt in ipairs(en.alts or {}) do
						local altSides = sidesOf(alt.src)
						if not (altSides[war] and altSides[war].side ~= keep) and not taken[alt.id] then
							taken[en.pick.id] = nil
							taken[alt.id] = true
							en.pick, en.src, en.why, en.added = alt, alt.src, "best", nil
							en.pct = (en.ref or 0) > 0 and alt.score / en.ref or 1
							gains(en, alt.id)
							swapped = true
							break
						end
					end
					if not swapped then
						taken[en.pick.id] = nil
						en.pick, en.src, en.gain, en.gains, en.value, en.added = nil, nil, nil, nil, nil, nil
					end
					en.conflict = drop .. " vs " .. keep
					count("picks swapped for a faction conflict")
				end
			end
		end
		if drop then plan.conflicts[#plan.conflicts + 1] = { war = war, keep = keep, drop = drop } end
	end

	-- Bundles in the final plan, for the rows and the totals.
	local byKey = {}
	for _, en in ipairs(plan.slots) do
		local b = en.pick and en.src and en.src.bundle
		if b and not en.have and not en.small then
			byKey[b.key] = byKey[b.key] or { key = b.key, name = b.name, kills = b.kills, members = {}, srcs = {} }
			table.insert(byKey[b.key].members, en)
			table.insert(byKey[b.key].srcs, en.src)
		end
	end
	plan.bundles = {}
	for _, bd in pairs(byKey) do
		if #bd.members > 1 then
			bd.seconds = BP.TogetherSeconds(bd.srcs)
			bd.alone = 0
			local ps = {}
			bd.runsAlone = 0
			for _, j in ipairs(bd.srcs) do
				bd.alone = bd.alone + (j.seconds or 0)
				ps[#ps + 1] = j.bundle.p
				bd.runsAlone = bd.runsAlone + 1 / j.bundle.p
			end
			bd.runs = runsForAll(ps)
			for _, en in ipairs(bd.members) do en.bundle = bd end
			plan.bundles[#plan.bundles + 1] = bd
		end
	end
	local planned, alone = chosen(nil), 0
	for _, j in ipairs(planned) do alone = alone + (j.seconds or 0) end
	plan.seconds, plan.alone = BP.TogetherSeconds(planned), alone
	-- Why the slot's best (its `top[1]`) isn't the pick, in a line for the
	-- Gear tab: a pin or wish first, then the best's own quickest way as the
	-- plan saw it (none it can use, content off, gold with None, over the
	-- slot's effort), else the other ring or trinket slot has it.
	local CONTENT = { quests = "Quests", dungeons = "Dungeons", raids = "Raids", farming = "Farming", crafting = "Crafted gear",
		vendors = "Vendors", pvp = "PvP", faire = "the Darkmoon Faire", auction = "the Auction House" }
	local function hours(sec)
		if sec < 3600 then return math.max(1, math.floor(sec / 60 + 0.5)) .. " min" end
		local h = sec / 3600
		return (h < 10 and string.format("%.1f", h):gsub("%.0$", "") or tostring(math.floor(h + 0.5))) .. " h"
	end
	for _, en in ipairs(plan.slots) do
		local best = en.top and en.top[1]
		if best and not (en.pick and en.pick.id == best) and not (BP.Sets and BP.Sets.Have and BP.Sets.Have(best)) then
			local c
			for _, x in ipairs(en.pool or {}) do if x.id == best then c = x; break end end
			local why
			if en.why == "pinned" and en.pick then why = "You pinned " .. BP.ItemName(en.pick.id) .. " to this slot."
			elseif en.why == "wish" then why = "Your wish list's item goes first."
			elseif not c then why = "No way to get it that the plan can use (a pattern or drop left to luck, or behind content you have off)."
			elseif not c.open and BP._longGrind(c.anySrc) then
				local n = BP._longGrind(c.anySrc)
				local G = BP.RepGates
				why = "Behind a long reputation grind (" .. ((G and G.NeedText) and G.NeedText(n) or "reputation")
					.. "). Turn on Rep grinds in Settings to plan it."
			elseif not c.open then
				local j = c.anySrc or {}
				if noGold and (j.gold or 0) > 0 and s.content[j.kind] then
					why = "It costs gold (" .. BP.Money(j.gold) .. ") and your gold is set to None."
				else
					why = (CONTENT[j.kind] or tostring(j.kind)) .. " are off in Settings."
				end
			elseif c.open.seconds > (en.cap or math.huge) then
				why = "About " .. hours(c.open.seconds) .. " to get, over this slot's " .. (BP.EFFORT_LABEL[en.effort] or "") .. " effort."
				if en.why == "bundled" then why = why .. " The pick shares runs with your other picks." end
			elseif en.why == "ilvl" then why = "Prefer higher item level is on: the pick is within 2% and a higher level."
			elseif taken[best] then why = "Your other " .. ((c.group == "trinket") and "trinket" or (c.group == "finger") and "ring" or "weapon") .. " slot takes it."
			end
			en.bestWhy = why
		end
	end
	-- (The pools go; the top of each stays for /bpath why: score, set bonus share, source.)
	for _, en in ipairs(plan.slots) do
		local top = {}
		for i, c in ipairs(en.pool or {}) do
			if i > 8 then break end
			local src = c.src or c.anySrc
			top[i] = { id = c.id, score = c.score, bonus = setBonus(c.id, lines[1]), kind = src and src.kind, over = not c.src or nil }
		end
		en.whyTop = top
		en.pool = nil
	end

	-- Value order: greedily the pick with the most gain per hour it adds
	-- (bundled runs counted once), within the session's time when one is set.
	phase("order by gain per hour")
	local budget = s.session and s.session * 3600 or nil
	local goldBudget = (s.goldBudget and s.goldBudget > 0) and s.goldBudget * 10000 or nil
	local spent = 0
	local left, picked, srcs, used, value = {}, 0, {}, 0, 0
	for _, en in ipairs(plan.slots) do
		if en.pick and en.src and not en.have and not en.small then left[#left + 1] = en end
	end
	-- Getting there counts: from where you are now, then from each pick's place
	-- to the next's (Polestar's travel estimate). Picks near you, or on your way,
	-- come first; one across the world waits until you're nearby.
	local pos
	if Polestar and Polestar.PlayerPoint then
		local okP, pp = pcall(Polestar.PlayerPoint)
		if okP and type(pp) == "table" and pp.map then pos = pp end
	end
	local function placeOf(en)
		local r = en.src and en.src.row
		if r and r.map and r.x and r.y then return { map = r.map, x = r.x, y = r.y } end
	end
	while #left > 0 do
		local bestI, bestRatio, bestAdded, bestTrip
		local base = BP.TogetherSeconds(srcs)
		for i, en in ipairs(left) do
			local list = { en.src }
			for _, o in ipairs(srcs) do list[#list + 1] = o end
			local trip = 0
			local to = pos and placeOf(en)
			if BP.Travel and to then
				local tk = string.format("%s:%.3f:%.3f>%s:%.3f:%.3f", tostring(pos.map), pos.x or 0, pos.y or 0, tostring(to.map), to.x, to.y)
				trip = cache.travel[tk]
				if not trip then trip = BP.Travel(pos, to) or 0; cache.travel[tk] = trip end
			end
			trip = trip * (en.src.pace or 1) -- your pace covers getting there too
			local added = math.max(300, BP.TogetherSeconds(list) - base + trip)
			local fits = (not budget or used + added <= budget) and (not goldBudget or spent + (en.src.gold or 0) <= goldBudget)
				-- A raid drop of several weeks never fits one evening.
				and not (budget and en.src.weeks and en.src.weeks > 1)
			-- The order you chose: most gain per hour, the quickest first, or the
			-- biggest gain first (ties: the quicker).
			local ratio
			if s.order == "fastest" then ratio = -added + (en.value or 0) * 1e-6
			elseif s.order == "impact" then ratio = (en.value or 0) - added * 1e-9
			else ratio = (en.value or 0) / added end
			if fits and (not bestRatio or ratio > bestRatio) then bestI, bestRatio, bestAdded, bestTrip = i, ratio, added, trip end
		end
		if not bestI then break end
		local en = table.remove(left, bestI)
		picked = picked + 1
		en.order, en.marginal, en.perHour, en.trip = picked, bestAdded, (en.value or 0) / (bestAdded / 3600), bestTrip
		en.inSession = true
		pos = placeOf(en) or pos
		srcs[#srcs + 1] = en.src
		used, value = used + bestAdded, value + (en.value or 0)
		spent = spent + (en.src.gold or 0)
	end
	for _, en in ipairs(left) do
		en.inSession = false -- did not fit tonight, or the gold
		if goldBudget and spent + (en.src.gold or 0) > goldBudget then en.overGold = true end
	end
	plan.session, plan.sessionSeconds, plan.sessionValue, plan.sessionCount = s.session, used, value, picked
	plan.goldBudget, plan.goldSpent, plan.noGold = goldBudget, spent, noGold
	plan.order = s.order or "value"
	plan.minUpgrade = s.minUpgrade
	plan.limited = (budget ~= nil) or (goldBudget ~= nil)
	-- What every planned pick costs, for the footer (all of them, not only tonight's).
	plan.goldAll = 0
	for _, en in ipairs(plan.slots) do
		if en.pick and en.src and not en.have and not en.small then plan.goldAll = plan.goldAll + (en.src.gold or 0) end
	end
	return plan
end

---------------------------------------------------------------------------
-- The plan through reloads: saved as plain data after every run and put back
-- as it was at login, so a /reload shows the same plan (Optimize to refresh).
---------------------------------------------------------------------------

local function rowData(row)
	if type(row) ~= "table" then return nil end
	return BP.DataCopy(row) -- with its trainer place, recipe source and the rest, for the route
end

-- A raid drop is luck, shared with the raid: say so, not a count of weeks.
-- "raid drop · 12% a kill" or "raid drop · chance unknown"; nil for anything else.
function BP.LuckText(src)
	if not (src and src.weeks) then return nil end
	if src.guessChance or not src.dropPct then return "raid drop · chance unknown" end
	return string.format("raid drop · %s%% a kill", (src.dropPct >= 10 or src.dropPct == math.floor(src.dropPct)) and string.format("%d", math.floor(src.dropPct + 0.5)) or string.format("%.1f", src.dropPct))
end
local LOOT_WORDS = { mine = "yours whenever it drops", roll = "a roll: about 1 in 2 of those you want", dkp = "DKP: about 1 in 3 of those you want" }
-- The tooltip's lines for a raid drop: its luck, the raid's share, the average.
function BP.LuckLines(src)
	if not (src and src.weeks) then return nil end
	local mode = BP.Settings().raidLoot or "dkp"
	local chance = (src.guessChance or not src.dropPct) and "No drop chance is known (counted as 10% a kill)."
		or string.format("%s a kill.", (BP.LuckText(src):match("· (.+) a kill") or "?") .. "%")
	return {
		"Luck: " .. chance .. " Others in the raid may want it too (Raid loot: " .. (LOOT_WORDS[mode] or mode) .. ").",
		"It could drop your first run; on average it takes about " .. src.weeks .. " weekly runs.",
	}
end

local function srcData(j)
	if not j then return nil end
	return { kind = j.kind, seconds = j.seconds, gold = j.gold, goldNote = j.goldNote, group = j.group, rank = j.rank, honor = j.honor, rankNeed = BP.DataCopy(j.rankNeed), skillNeed = BP.DataCopy(j.skillNeed), keyNeed = BP.DataCopy(j.keyNeed), summonNeed = BP.DataCopy(j.summonNeed), viaCrafter = j.viaCrafter, noGuide = j.noGuide,
		groupSeconds = j.groupSeconds, pace = j.pace, paceN = j.paceN,
		bundle = j.bundle and BP.DataCopy(j.bundle) or nil, row = rowData(j.row), repNeeds = BP.DataCopy(j.repNeeds),
		unverified = j.unverified, rough = j.rough, guessChance = j.guessChance, rollLuck = j.rollLuck, dropPct = j.dropPct, chainQuests = j.chainQuests, chainSteps = BP.DataCopy(j.chainSteps), weeks = j.weeks }
end

local function candData(c)
	if not c then return nil end
	return { id = c.id, score = c.score, linePct = BP.DataCopy(c.linePct), req = c.req, unique = c.unique, group = c.group,
		wish = c.wish, pinned = c.pinned, allowed = c.src ~= nil, src = srcData(c.src or c.anySrc) }
end

local function tierData(tiers)
	if not tiers then return nil end
	local out = {}
	for t, o in pairs(tiers) do
		out[t] = { id = o.id, score = o.score, pct = o.pct, src = srcData(o.src), gain = o.gain, gainPct = o.gainPct,
			newSlot = o.newSlot, value = o.value, have = o.have, small = o.small }
	end
	return out
end

local PLAN_FIELDS = { "target", "targetMode", "effort", "spec", "setup", "classFile", "exact", "specMode", "specPin", "session", "sessionSeconds", "sessionValue",
	"sessionCount", "goldBudget", "goldSpent", "noGold", "limited", "goldAll", "seconds", "alone", "order", "minUpgrade", "savedName" }

-- A plan as saved data (BP.SavePlan, and each of Two sets' plans).
local function planData(plan)
	local out = { at = time and time() or nil, slots = {}, lines = {}, bundles = {} }
	for _, k in ipairs(PLAN_FIELDS) do out[k] = plan[k] end
	for _, l in ipairs(plan.lines or {}) do out.lines[#out.lines + 1] = { index = l.index, spec = l.spec, setup = l.setup, label = l.label } end
	for _, e in ipairs(plan.slots) do
		local alts = {}
		for _, a in ipairs(e.alts or {}) do alts[#alts + 1] = candData(a) end
		local more = {}
		for _, a in ipairs(e.more or {}) do more[#more + 1] = candData(a) end
		out.slots[#out.slots + 1] = {
			slot = e.slot.key, ref = e.ref, top = BP.DataCopy(e.top), topScore = BP.DataCopy(e.topScore), empty = e.empty, why = e.why, pct = e.pct, gain = e.gain, gains = BP.DataCopy(e.gains),
			value = e.value, have = e.have, inBags = e.inBags, keep = e.keep, moreBase = e.moreBase, setLoss = BP.DataCopy(e.setLoss), order = e.order, marginal = e.marginal, perHour = e.perHour, inSession = e.inSession,
			overGold = e.overGold, added = e.added, conflict = e.conflict, trip = e.trip,
			gainPct = e.gainPct, newSlot = e.newSlot, small = e.small, passedBy = e.passedBy, bestWhy = e.bestWhy, pick = candData(e.pick), src = srcData(e.src), alts = alts, more = more,
			bundle = e.bundle and e.bundle.key or nil,
			effort = e.effort, custom = e.custom, chase = e.chase, tiers = tierData(e.tiers), choices = BP.DataCopy(e.choices), raidNext = BP.DataCopy(e.raidNext),
		}
	end
	out.slotEffort = BP.DataCopy(plan.slotEffort)
	for _, b in ipairs(plan.bundles or {}) do
		local members = {}
		for _, m in ipairs(b.members) do members[#members + 1] = m.slot.key end
		out.bundles[#out.bundles + 1] = { key = b.key, name = b.name, kills = b.kills, seconds = b.seconds, alone = b.alone,
			runs = b.runs, runsAlone = b.runsAlone, members = members }
	end
	out.conflicts = BP.DataCopy(plan.conflicts)
	out.quests = BP.DataCopy(plan.quests)
	return out
end

function BP.SavePlan(plan)
	if not plan then BP.Settings().plan = nil return end
	BP.Settings().plan = planData(plan)
end

-- Saved plans: a plan kept under a name with the pins it was made with
-- ("Raid BiS"), shown again with no Optimize: raid gear doesn't change as
-- you level. { name, at, target, data (planData), pins }, newest first.
function BP.SavedPlans()
	local s = BP.Settings()
	if type(s.savedPlans) ~= "table" then s.savedPlans = {} end
	return s.savedPlans
end

-- `plan` (the one shown) kept as `name`, in place of one of that name.
function BP.SavePlanAs(name, plan)
	if not (plan and type(name) == "string" and name:match("%S")) then return false end
	name = name:gsub("^%s+", ""):gsub("%s+$", "")
	local list = BP.SavedPlans()
	for i = #list, 1, -1 do if list[i].name == name then table.remove(list, i) end end
	table.insert(list, 1, { name = name, at = time and time() or 0, target = plan.target,
		data = planData(plan), pins = BP.DataCopy(BP.Settings().pins) })
	return true
end

function BP.DeleteSavedPlan(name)
	local list = BP.SavedPlans()
	for i = #list, 1, -1 do if list[i].name == name then table.remove(list, i) end end
end

-- A saved plan as a plan, its pins put back; nil when there's none of that name.
function BP.RestoreSaved(name)
	for _, sp in ipairs(BP.SavedPlans()) do
		if sp.name == name then
			local ok, p = pcall(BP.RestorePlan, sp.data)
			if not (ok and p) then return nil end
			local pins = BP.Settings().pins
			wipe(pins)
			for k, v in pairs(sp.pins or {}) do pins[k] = v end
			p.savedName = name
			return p
		end
	end
end

-- Two sets: both sets' plans, kept so switching between them needs no Optimize.
function BP.SaveSetPlans(plans)
	local s = BP.Settings()
	if not plans then s.setPlans = nil return end
	s.setPlans = {}
	for i = 1, 2 do if plans[i] then s.setPlans[i] = planData(plans[i]) end end
end

function BP.RestoreSetPlans()
	local saved = BP.Settings().setPlans
	if type(saved) ~= "table" then return nil end
	local out = {}
	for i = 1, 2 do
		local ok, p = pcall(BP.RestorePlan, saved[i])
		if ok and p then out[i] = p end
	end
	return (out[1] or out[2]) and out or nil
end

function BP.RestorePlan(saved)
	saved = saved or BP.Settings().plan
	if type(saved) ~= "table" or type(saved.slots) ~= "table" then return nil end
	local slotByKey = {}
	for _, sl in ipairs(BP.SLOTS) do slotByKey[sl.key] = sl end
	local plan = { slots = {}, lines = saved.lines or {}, bundles = {}, restored = true, savedAt = saved.at,
		conflicts = BP.DataCopy(saved.conflicts), slotEffort = BP.DataCopy(saved.slotEffort), quests = BP.DataCopy(saved.quests) }
	for _, k in ipairs(PLAN_FIELDS) do plan[k] = saved[k] end
	local bySlot = {}
	for _, d in ipairs(saved.slots) do
		local slot = slotByKey[d.slot]
		if slot then
			local e = {}
			for k, v in pairs(BP.DataCopy(d)) do e[k] = v end
			e.slot = slot
			if e.pick then
				local src = e.pick.src
				e.pick.anySrc = src
				e.pick.src = e.pick.allowed and src or nil
			end
			for _, a in ipairs(e.alts or {}) do a.src = a.allowed and a.src or nil end
			e.bundle = nil
			plan.slots[#plan.slots + 1] = e
			bySlot[d.slot] = e
		end
	end
	for _, b in ipairs(saved.bundles or {}) do
		local bd = { key = b.key, name = b.name, kills = b.kills, seconds = b.seconds, alone = b.alone, runs = b.runs, runsAlone = b.runsAlone, members = {}, srcs = {} }
		for _, key in ipairs(b.members or {}) do
			local e = bySlot[key]
			if e then e.bundle = bd; bd.members[#bd.members + 1] = e; bd.srcs[#bd.srcs + 1] = e.src end
		end
		plan.bundles[#plan.bundles + 1] = bd
	end
	return plan
end

BP.On("LOADED", function()
	local ok, plan = pcall(BP.RestorePlan)
	if ok and plan then BP.LastPlan = plan end
	if BP.Settings().specMode == "sets" then
		local okS, plans = pcall(BP.RestoreSetPlans)
		if okS and plans then BP.SetPlans = plans end
	end
end)

local worker, workerQuiet
local queue = {} -- runs asked for while one works: started in turn
-- opts: { quiet = a look-up (the BiS tab's stages and classes): your plan,
-- its save and the PLAN event are left alone; settings = values over your
-- settings for this run only (target, effort, content...); classFile, spec:
-- see run }.
function BP.Optimize(onProgress, onDone, opts)
	opts = opts or {}
	if worker then
		-- Your own plan waits for nothing but another of its own: a look-up
		-- running, it goes next. A second look-up waits its turn.
		if workerQuiet or opts.quiet then queue[#queue + 1] = { onProgress, onDone, opts } end
		return
	end
	-- Never in combat: the first run reads a large catalogue.
	if InCombatLockdown and InCombatLockdown() then
		onDone(nil, "Not in combat: try again once you are out of it.")
		return
	end
	-- Every run keeps a log while it works; only your plan's is saved
	-- (/bpath log). A look-up before any Optimize this session had none.
	logStart()
	local co = coroutine.create(function()
		return run(function(f, text) onProgress(f, text) end, opts)
	end)
	-- The run's settings: yours, with opts.settings over them, seen only by
	-- the run (set while it works, a slice at a time, and put back after).
	local over
	if opts.settings then
		over = setmetatable({}, { __index = BP.Settings() })
		for k, v in pairs(opts.settings) do over[k] = v end
	end
	worker, workerQuiet = CreateFrame("Frame"), opts.quiet and true or nil
	local function finish()
		worker, workerQuiet = nil, nil
		local nxt = table.remove(queue, 1)
		if nxt then BP.Optimize(nxt[1], nxt[2], nxt[3]) end
	end
	local winStart, winUsed = GetTime(), 0
	worker:SetScript("OnUpdate", function(self)
		local now = GetTime()
		if now - winStart >= 1 then winStart, winUsed = now, 0 end
		if winUsed >= SECOND_BUDGET_MS then return end -- this second's share is spent: wait
		local t0 = debugprofilestop()
		BP._settingsOver = over
		local ok, plan, err = coroutine.resume(co)
		BP._settingsOver = nil
		winUsed = winUsed + (debugprofilestop() - t0)
		if not ok then
			self:SetScript("OnUpdate", nil)
			if not opts.quiet then logEnd(tostring(plan)) end
			geterrorhandler()(plan)
			finish()
			onDone(nil, tostring(plan))
		elseif coroutine.status(co) == "dead" then
			self:SetScript("OnUpdate", nil)
			if opts.quiet then
				finish()
				onDone(plan, err)
				return
			end
			logEnd(err)
			-- A run that failed keeps the plan you had.
			if plan then
				if BP.ClearGuideDefs then BP.ClearGuideDefs() end
				if BP.ClearChecklist then BP.ClearChecklist() end
				BP.LastPlan = plan
				pcall(BP.SavePlan, plan)
			end
			finish()
			onDone(plan, err)
			if plan then BP.Fire("PLAN") end
		end
	end)
end

-- Your plan's run working (a look-up's doesn't count: yours queues behind it).
function BP.IsOptimizing() return worker ~= nil and not workerQuiet end
function BP.IsLookingUp() return worker ~= nil and workerQuiet or false end

---------------------------------------------------------------------------
-- How long an item stays good: the level at which something you can
-- reasonably get (quests, dungeons, crafts, vendors; no raids, PvP or world
-- drops) is clearly better (10%), by Forever Leveling BiS's weights for each
-- level. "Lasts to 55" in the zone list: worth getting while you're there.
---------------------------------------------------------------------------

local LASTING_KINDS = { quests = true, dungeons = true, crafting = true, vendors = true }
local REPLACE = 1.10
local long -- { groups = { [group] = { { id, req, rec }, ... } }, n, done }
local longWorker
local lastsCache, weightCache = {}, {}

local function longBuild(budgetMs)
	local PS = Polestar
	if not (PS and PS.Codex and PS.Codex.Load and PS.Codex.Load() and PS.ItemDB and PS.ItemDB.Get) then return false end
	if PS.ItemDB.IsLoaded and not PS.ItemDB.IsLoaded() then return false end
	local _, classFile = UnitClass("player")
	if not cache.ids then
		cache.ids = {}
		PS.Codex.Each("item", function(id, _, quality, status)
			if (quality or 0) >= 2 and status == nil then cache.ids[#cache.ids + 1] = id end
		end)
	end
	local fac = UnitFactionGroup and UnitFactionGroup("player")
	local side = { code = (fac == "Alliance" and "A") or (fac == "Horde" and "H") or nil }
	local ids, t0 = cache.ids, debugprofilestop()
	while long.n < #ids do
		long.n = long.n + 1
		local id = ids[long.n]
		local rec = PS.ItemDB.Get(id)
		local group = rec and BP.INV_GROUP[rec.inv]
		-- PvP rank gear and the other faction's sources are not "reasonably" yours.
		if group and BP.Usable(rec, classFile, math.max(rec.req or 1, 1)) and not isPvpItem(id) then
			local item = PS.Codex.Item(id)
			for _, src in ipairs(item and item.sources or {}) do
				local k = sourceKind(src)
				if k and LASTING_KINDS[k] and (not src.npc or npcSideOK(src.npc, side)) then
					local g = long.groups[group] or {}
					long.groups[group] = g
					g[#g + 1] = { id = id, req = rec.req or 0, rec = rec }
					break
				end
			end
		end
		if budgetMs and debugprofilestop() - t0 > budgetMs then return true end
	end
	long.done = true
	return true
end

local function ensureLong()
	if long and long.done then return true end
	long = long or { groups = {}, n = 0 }
	if longWorker then return false end
	longWorker = CreateFrame("Frame")
	longWorker:SetScript("OnUpdate", function(self)
		local ok, more = pcall(longBuild, 6)
		if not ok or not more or long.done then
			self:SetScript("OnUpdate", nil)
			longWorker = nil
			lastsCache = {}
			BP.Fire("LONGEVITY")
		end
	end)
	return false
end

function BP.ClearLongevity()
	long, lastsCache = nil, {}
	if longWorker then longWorker:SetScript("OnUpdate", nil); longWorker = nil end
end

-- For tests: read the whole catalogue now.
function BP.BuildLongevityNow()
	long = long or { groups = {}, n = 0 }
	while not long.done do if not longBuild(nil) then break end end
	if longWorker then longWorker:SetScript("OnUpdate", nil); longWorker = nil end
	lastsCache = {}
	return long.done
end

-- The last level item `id` stays good for your main spec (60: nothing you can
-- reasonably get beats it), or nil while the catalogue is still being read.
function BP.LastsTo(id)
	if not ensureLong() then return nil end
	local FLB = BP.FLB()
	local PS = Polestar
	if not (FLB and FLB.GetWeights and FLB.GetSpec and PS and PS.ItemDB) then return nil end
	local level = UnitLevel("player") or 1
	local _, classFile = UnitClass("player")
	-- The specs the plan is for (Spec: main, one line, or Hybrid: all of
	-- them, where the item must stay good for every one).
	local mainSpec, mainSetup = FLB.GetSpec()
	mainSetup = BP.WeaponSetup(classFile, mainSpec, mainSetup)
	local specs = { { spec = mainSpec, setup = mainSetup } }
	local mode = BP.EffectiveSpecMode()
	local wspec = mode:match("^spec:(.+)$")
	if wspec then
		specs = { { spec = wspec, setup = mainSetup } }
	elseif mode ~= "main" and FLB.GetSpecLines then
		local ok, got = pcall(FLB.GetSpecLines)
		if ok and type(got) == "table" and #got > 0 then
			local one = tonumber(mode:match("^line:(%d+)$"))
			if one and got[one] then
				specs = { { spec = got[one].spec, setup = got[one].setup or mainSetup } }
			elseif mode == "both" then
				specs = {}
				for i, l in ipairs(got) do
					if i > 3 then break end
					specs[#specs + 1] = { spec = l.spec, setup = l.setup or mainSetup }
				end
			end
		end
	end
	local keyParts = { id, level }
	for _, sp in ipairs(specs) do sp.setup = BP.WeaponSetup(classFile, sp.spec, sp.setup) end
	for _, sp in ipairs(specs) do keyParts[#keyParts + 1] = tostring(sp.spec) .. "/" .. tostring(sp.setup) end
	local key = table.concat(keyParts, "|")
	if lastsCache[key] ~= nil then return lastsCache[key] end
	local rec = PS.ItemDB.Get(id)
	local group = rec and BP.INV_GROUP[rec.inv]
	if not group then return nil end
	local list = long.groups[group] or {}
	local result = 60
	for _, sp in ipairs(specs) do
		for L = math.max(level, rec.req or 0) + 1, result do
			local wk = classFile .. "|" .. tostring(sp.spec) .. "|" .. tostring(sp.setup) .. "|" .. L
			local w = weightCache[wk]
			if not w then w = FLB.GetWeights(classFile, sp.spec, L, sp.setup) or {}; weightCache[wk] = w end
			local mine = rough(rec, w)
			local beaten = false
			if mine > 0 then
				for _, o in ipairs(list) do
					if o.id ~= id and o.req <= L and rough(o.rec, w) > mine * REPLACE then beaten = true; break end
				end
			end
			if beaten then result = L - 1; break end
		end
	end
	lastsCache[key] = result
	return result
end

---------------------------------------------------------------------------
-- Vendor prices, as the merchant window shows them (BP.MerchantPrice)
---------------------------------------------------------------------------

local function merchantNpc()
	local guid = BP.Known(UnitGUID and UnitGUID("npc"))
	if type(guid) ~= "string" then return nil end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind ~= "Creature" then return nil end
	return tonumber(id)
end

-- Every item the open merchant sells: its gold price and anything else it
-- costs (tickets, Reals, another item), kept by vendor and item. Returns how
-- many prices changed.
function BP.ReadMerchant()
	local npc = merchantNpc()
	if not (npc and GetMerchantNumItems) then return 0 end
	local db = BP.Account()
	db.merchants = db.merchants or {}
	local shop = db.merchants[npc] or {}
	local changed = 0
	for i = 1, GetMerchantNumItems() or 0 do
		local id = GetMerchantItemID and GetMerchantItemID(i)
		local price, extended
		if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
			local ok, info = pcall(C_MerchantFrame.GetItemInfo, i)
			if ok and type(info) == "table" then price, extended = info.price, info.hasExtendedCost end
		elseif GetMerchantItemInfo then
			local _, _, p, _, _, _, _, ext = GetMerchantItemInfo(i)
			price, extended = p, ext
		end
		if id and type(price) == "number" then
			local rec = { gold = price }
			if extended and GetMerchantItemCostItem then
				rec.cur = {}
				for j = 1, (GetMerchantItemCostInfo and GetMerchantItemCostInfo(i)) or 3 do
					local _, value, link, currencyName = GetMerchantItemCostItem(i, j)
					if type(value) == "number" and value > 0 then
						local cid = link and tonumber(link:match("item:(%d+)"))
						rec.cur[#rec.cur + 1] = { id = cid, n = value, name = currencyName or (link and link:match("%[(.-)%]")) }
					end
				end
				if #rec.cur == 0 then rec.cur = nil end
			end
			local old = shop[id]
			local same = old and old.gold == rec.gold and #(old.cur or {}) == #(rec.cur or {})
			if same then
				for k, c in ipairs(rec.cur or {}) do
					if old.cur[k].id ~= c.id or old.cur[k].n ~= c.n then same = false end
				end
			end
			if not same then changed = changed + 1 end
			shop[id] = rec
		end
	end
	db.merchants[npc] = shop
	return changed
end

-- A vendor with one of your picks: its real price read; if it changed, the
-- plan's sources are judged again (Optimize to see it).
BP.On("LOGIN", function()
	local f = CreateFrame("Frame")
	pcall(f.RegisterEvent, f, "MERCHANT_SHOW")
	pcall(f.RegisterEvent, f, "MERCHANT_UPDATE")
	pcall(f.RegisterEvent, f, "BAG_UPDATE_DELAYED")
	local held = {}
	f:SetScript("OnEvent", function(_, ev)
		-- Reals or tickets gained or spent: prices judged again at the next Optimize.
		if ev == "BAG_UPDATE_DELAYED" then
			for id in pairs(CURRENCY) do
				local n = holding(id)
				if held[id] ~= nil and held[id] ~= n then cache.judged = {} end
				held[id] = n
			end
			return
		end
		local ok, changed = pcall(BP.ReadMerchant)
		if not (ok and changed and changed > 0) then return end
		cache.judged = {}
		local picks = BP.LastPlan and BP.LastPlan.slots or {}
		local npc = merchantNpc()
		for _, e in ipairs(picks) do
			local src = e.src and e.src.row and e.src.row.src
			if e.pick and src and src.npc == npc and BP.MerchantPrice(npc, e.pick.id) then
				BP.Note("Read this vendor's real prices: Optimize to price " .. ((BP.UIKit and BP.UIKit.itemName(e.pick.id)) or "your pick") .. " with them.", true)
				break
			end
		end
	end)
end)
