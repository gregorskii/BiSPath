local _, ns = ...
local BP = ns.BP

-- Raid loot Polestar's data doesn't have: Forever's own raids (Hyjal Summit,
-- the Barrow Deeps, Onyxia's new loot). Forever Leveling BiS knows them, but
-- its API can't list items, only answer for one: so once a session BiS Path
-- asks it (GetSources) about Forever's item range, in the background, and
-- keeps the raid drops it knows. Nothing of FLBiS's is stored: the answers
-- live for the session. Each item's slot and type come from the game.
--
-- Also here: your raid lockouts (the game's raid info), and the share of a
-- raid's drops you can count on (Settings' Raid loot: DKP, a roll, or yours).
local R = {}
BP.RaidLoot = R

R.FROM, R.TO = 220000, 300000 -- Forever's new items (its raid drops: 228162 to 291869 in FLBiS 1.21)
local STEP = 4000 -- ids a step

local items = {} -- id -> { srcs, inst }
local ids = {} -- sorted
local at, done = R.FROM, false
local recs = {} -- id -> rec | false (not gear)
local recN, waiting = 0, {} -- records made; ids asked of the server
local statN = 0 -- stats read after the item arrived

-- An instance from FLBiS's zone name: Polestar's when it has one (Onyxia's
-- Lair: its key and attunement), else one of our own, a raid.
local function slug(name) return (tostring(name):lower():gsub("'", ""):gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")) end
local instCache = {}
local function instanceOf(zone)
	if not zone then return nil end
	if instCache[zone] then return instCache[zone] end
	local key = slug(zone)
	local C = Polestar and Polestar.Codex
	local ok, inst = pcall(C and C.Instance or function() end, key)
	inst = (ok and type(inst) == "table") and inst or { key = key, name = zone, kind = "raid" }
	instCache[zone] = inst
	return inst
end

local function inPolestar(id)
	local DB = Polestar and Polestar.ItemDB
	local ok, rec = pcall(DB and DB.Get or function() end, id)
	return ok and rec ~= nil
end

-- One step of the probe: STEP ids (n), asking FLBiS by link (a bare number
-- it doesn't know makes it ask the server). -> done
function R.Step(n)
	if done then return true end
	local FLB = BP.FLB and BP.FLB()
	if not (FLB and FLB.GetSources) then done = true; return true end
	local stop = math.min(R.TO, at + (n or STEP) - 1)
	for id = at, stop do
		local ok, srcs = pcall(FLB.GetSources, "item:" .. id)
		if ok and type(srcs) == "table" and srcs[1] then
			local keep, inst = {}, nil
			for _, s in ipairs(srcs) do
				if type(s) == "table" and s.raid and (s.type == "drop" or s.type == "vendor") then
					keep[#keep + 1] = s
					if s.type == "drop" and not inst then inst = instanceOf(s.zone) end
				end
			end
			if keep[1] and not inPolestar(id) then
				items[id] = { srcs = keep, inst = inst }
				ids[#ids + 1] = id
			end
		end
	end
	at = stop + 1
	if at > R.TO then done = true end
	return done
end

-- The whole probe now, yielding with `yield` between steps (the optimizer's).
function R.Ensure(yield)
	while not R.Step() do if yield then yield() end end
end

function R.Done() return done end
function R.Has(id) return items[id] ~= nil end
function R.Ids() return ids end
function R.Count() return #ids end
function R.Reset() items, ids, at, done, instCache, recs, recN, waiting, statN = {}, {}, R.FROM, false, {}, {}, 0, {}, 0 end

-- The game's inventory types by equip slot name.
local INVTYPE = { INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CHEST = 5, INVTYPE_ROBE = 20,
	INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_FINGER = 11,
	INVTYPE_TRINKET = 12, INVTYPE_CLOAK = 16, INVTYPE_WEAPON = 13, INVTYPE_SHIELD = 14, INVTYPE_RANGED = 15,
	INVTYPE_2HWEAPON = 17, INVTYPE_WEAPONMAINHAND = 21, INVTYPE_WEAPONOFFHAND = 22, INVTYPE_HOLDABLE = 23,
	INVTYPE_THROWN = 25, INVTYPE_RANGEDRIGHT = 26, INVTYPE_RELIC = 28 }

-- An item record as Polestar's ItemDB has them (inv, class, subclass, req),
-- from the game: enough for slot and armor checks. Stats aren't read: FLBiS
-- scores these items itself. nil when the game doesn't know the item.
function R.Rec(id)
	if recs[id] ~= nil then return recs[id] or nil end
	-- The client's own item data first (no server); a new Forever item may
	-- not be in it until the game has loaded the item: ask for it then, and
	-- answer again once it arrives (GET_ITEM_INFO_RECEIVED).
	local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	local ok, iid, _, _, equipLoc, _, classID, subclassID = pcall(f or function() end, id)
	if not (ok and iid) then
		local g = (C_Item and C_Item.GetItemInfo) or GetItemInfo
		local okG, name, _, _, _, _, _, _, _, loc, _, _, cls, sub = pcall(g or function() end, id)
		if okG and name then
			equipLoc, classID, subclassID = loc, cls, sub
		else
			if not waiting[id] and C_Item and C_Item.RequestLoadItemDataByID then
				waiting[id] = true
				pcall(C_Item.RequestLoadItemDataByID, id)
			end
			return nil -- not known yet (not cached as "not gear")
		end
	end
	local inv = INVTYPE[equipLoc or ""]
	if not inv then recs[id] = false; return nil end
	local rec = { inv = inv, class = classID, subclass = subclassID, req = 60, ilvl = 0, stats = R.Stats(id) or {}, flb = true }
	rec.statsRead = next(rec.stats) ~= nil
	if not rec.statsRead and not waiting[id] and C_Item and C_Item.RequestLoadItemDataByID then
		waiting[id] = true -- (its tooltip: the stats come with the item's data)
		pcall(C_Item.RequestLoadItemDataByID, id)
	end
	recs[id] = rec
	recN = recN + 1
	return rec
end
-- Its stats as Polestar's ItemDB names them, read from the game's tooltip
-- (English lines): for scoring a spec Forever Leveling BiS has no line for
-- (your Shadow while FLBiS is on Holy), by that spec's weights. nil until
-- the game has the item.
local STAT_WORD = { Strength = "str", Agility = "agi", Stamina = "sta", Intellect = "int", Spirit = "spi" }
local SCHOOL_WORD = { Shadow = "spShadow", Fire = "spFire", Frost = "spFrost", Arcane = "spArcane", Nature = "spNature", Holy = "spHoly" }
function R.Stats(id)
	local T = C_TooltipInfo
	if not (T and T.GetItemByID) then return nil end
	local ok, data = pcall(T.GetItemByID, id)
	if not (ok and data and data.lines and data.lines[2]) then return nil end
	local st = {}
	local function add(k, v) v = tonumber(v); if v then st[k] = (st[k] or 0) + v end end
	for _, l in ipairs(data.lines) do
		local t = l.leftText or ""
		local v, word = t:match("^%+(%d+) (%a+)$")
		if v and STAT_WORD[word] then add(STAT_WORD[word], v) end
		add("armor", t:match("^(%d+) Armor$"))
		add("sp", t:match("damage and healing done by magical spells and effects by up to (%d+)"))
		add("sp", t:match("[Ii]ncreases spell power by (%d+)"))
		add("heal", t:match("healing done by spells and effects by up to (%d+)"))
		local school, n = t:match("damage done by (%a+) spells and effects by up to (%d+)")
		if school and SCHOOL_WORD[school] then add(SCHOOL_WORD[school], n) end
		add("mp5", t:match("[Rr]estores (%d+) mana per 5 sec"))
		add("hp5", t:match("[Rr]estores (%d+) health per 5 sec"))
		add("spellCrit", t:match("critical strike with spells by (%d+)%%"))
		add("spellHit", t:match("chance to hit with spells by (%d+)%%"))
		if not t:find("with spells") then
			add("crit", t:match("chance to get a critical strike by (%d+)%%"))
			add("hit", t:match("chance to hit by (%d+)%%"))
		end
		add("ap", t:match("%+(%d+) Attack Power"))
		add("dps", t:match("^%(([%d%.]+) damage per second%)$"))
	end
	return st
end

-- How many records are made: the optimizer's catalogue is read again when it grows.
function R.RecCount() return recN + statN end
-- Every probed item's record asked for now (the game loads them in the background).
function R.Warm()
	for _, id in ipairs(ids) do
		R.Rec(id)
		-- Its name too: the game loads it, and the views draw it when it comes.
		local named = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
		if not named and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
	end
end
function R.Waiting() local n = 0 for _ in pairs(waiting) do n = n + 1 end return n end

-- Another class's piece (a raid set's "Classes: Mage")? From the game's
-- tooltip when it has the item; unknown: allowed.
function R.ClassOK(id)
	local T = C_TooltipInfo
	if not (T and T.GetItemByID) then return true end
	local ok, data = pcall(T.GetItemByID, id)
	if not (ok and data and data.lines) then
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		return true
	end
	local mine = UnitClass("player")
	for _, l in ipairs(data.lines) do
		local list = l.leftText and l.leftText:match("^" .. (ITEM_CLASSES_ALLOWED and ITEM_CLASSES_ALLOWED:gsub("%%s", "(.+)") or "Classes: (.+)") .. "$")
		if list then return mine ~= nil and list:find(mine, 1, true) ~= nil end
	end
	return true
end

local function mapName(zoneId)
	if not (zoneId and C_Map and C_Map.GetMapInfo) then return nil end
	local ok, info = pcall(C_Map.GetMapInfo, zoneId)
	return ok and info and info.name or nil
end

-- Its sources as BiS Path's rows (BP.ItemSources' shape): a raid boss's
-- drop, or a vendor's at a standing the raid earns.
function R.Rows(id)
	local it = items[id]
	if not it then return {} end
	local out = {}
	for _, s in ipairs(it.srcs) do
		if s.type == "drop" then
			local inst = instanceOf(s.zone)
			out[#out + 1] = { type = "drop", label = s.npc or "a raid boss", zone = s.zone, detail = "Drop · " .. tostring(s.zone or "a raid"),
				src = { type = "drop", npc = s.npcId, chance = tonumber(s.pct), raidInst = inst, flb = true },
				available = true, guideable = false, effort = 0 }
		elseif s.type == "vendor" then
			out[#out + 1] = { type = "vendor", label = s.npc or "a vendor", zone = mapName(s.zoneId), map = s.zoneId, x = s.x, y = s.y,
				detail = "Vendor · " .. tostring(mapName(s.zoneId) or "?"),
				src = { type = "vendor", npc = s.npcId, faction = s.repFaction, standing = s.repStanding, raidRep = true,
					upgrade = s.upgrade, flb = true },
				available = true, guideable = s.x ~= nil, effort = 0 }
		end
	end
	return out
end

-- /bpath raids why: what the Raids view sees, for a few drops of `zone`
-- (Hyjal Summit by default): each check, in chat.
function R.Explain(zone, into)
	zone = (zone and zone ~= "") and zone:lower() or "hyjal summit"
	local P = into and function(m) into[#into + 1] = m end or BP.Print
	local FLB = BP.FLB and BP.FLB()
	P(string.format("Raid loot: probe %s, %d raid items from FLBiS, %d records made, %d waiting on the game.",
		done and "done" or ("at " .. at), #ids, recN, R.Waiting()))
	if not (FLB and FLB.GetSources) then P("Forever Leveling BiS has no GetSources here (version?)."); return end
	local shown = 0
	for _, id in ipairs(ids) do
		local it = items[id]
		local s1 = it and it.srcs[1]
		if s1 and tostring(s1.zone or ""):lower() == zone and shown < 8 then
			shown = shown + 1
			local rec = BP.ItemRec(id)
			local okS, sc = pcall(FLB.ScoreItem, id)
			local okG, gn = pcall(FLB.GetGain, id)
			local judge = BP.Moments and BP.Moments.Judge and BP.Moments.Judge(id, 60)
			local jd = BP.Journal and BP.Journal.Drop and BP.Journal.Drop(id, it.srcs[1].npcId)
			local min = BP.Settings().minUpgrade
			local _, classFile = UnitClass("player")
			local pts, pct
			if BP.UpgradeOf then pts, pct = BP.UpgradeOf(id) end
			local nst = 0
			for _ in pairs(rec and rec.stats or {}) do nst = nst + 1 end
			P(string.format("  %d %s: %d stats, slot %s, type %s/%s, wearable %s, class ok %s, score %s, gain %s, upgradeOf %s/%s, min %s, upgrade %s, view %s",
				id, BP.ItemName(id), nst, rec and tostring(rec.inv) or "unknown", rec and tostring(rec.class) or "?", rec and tostring(rec.subclass) or "?",
				rec and tostring(BP.Usable(rec, classFile, 60)) or "?", tostring(R.ClassOK(id)),
				okS and tostring(sc) or "err", okG and tostring(gn) or "err", tostring(pts), tostring(pct), tostring(min),
				judge and "yes" or "no", jd and tostring(jd.fit) or "?"))
		end
	end
	if shown == 0 then P("  No drops found for " .. zone .. ".") end
	-- All of it: how many you can wear, gain, and the closest to an upgrade.
	local n, wear, gains, best = 0, 0, 0, {}
	local _, classFile = UnitClass("player")
	for _, id in ipairs(ids) do
		local s1 = items[id] and items[id].srcs[1]
		if s1 and tostring(s1.zone or ""):lower() == zone then
			n = n + 1
			local rec = BP.ItemRec(id)
			if rec and BP.Usable(rec, classFile, 60) and R.ClassOK(id) then
				wear = wear + 1
				-- As the view judges it: your plan's spec (by its weights when
				-- FLBiS is on another), against what you wear.
				local pts = BP.UpgradeOf and BP.UpgradeOf(id)
				if pts and pts > 0 then
					gains = gains + 1
					best[#best + 1] = { id = id, gn = pts, slot = rec.inv }
				end
			end
		end
	end
	table.sort(best, function(a, b) return a.gn > b.gn end)
	local top = {}
	for i = 1, math.min(6, #best) do top[#top + 1] = string.format("%s (slot %d) %+.1f", BP.ItemName(best[i].id), best[i].slot, best[i].gn) end
	P(string.format("  All of %s: %d drops, %d you can wear, %d upgrades for your plan's spec. Best: %s",
		zone, n, wear, gains, #top > 0 and table.concat(top, ", ") or "none"))
end

---------------------------------------------------------------------------
-- Lockouts
---------------------------------------------------------------------------

local saved = {} -- instance name (lower) -> reset time (time())
local function readSaved()
	wipe(saved)
	if not (GetNumSavedInstances and GetSavedInstanceInfo) then return end
	local now = time and time() or 0
	for i = 1, GetNumSavedInstances() or 0 do
		local ok, name, _, reset, _, locked = pcall(GetSavedInstanceInfo, i)
		if ok and name and locked and (reset or 0) > 0 then saved[name:lower()] = now + reset end
	end
end

-- Seconds until raid `name` resets for you, or nil when you aren't saved.
function R.Saved(name)
	if type(name) ~= "string" then return nil end
	local t = saved[name:lower()]
	local now = time and time() or 0
	if not t or t <= now then return nil end
	return t - now
end
R.ReadSaved = readSaved

---------------------------------------------------------------------------
-- Raid loot share
---------------------------------------------------------------------------

-- Of the drops you want, how many you can count on: 1 in LOOT_SHARE[mode].
R.LOOT_SHARE = { mine = 1, roll = 2, dkp = 3 }
function R.LootShare()
	local m = BP.Settings().raidLoot or "dkp"
	return R.LOOT_SHARE[m] or 3
end

---------------------------------------------------------------------------
-- The probe runs at login in the background; lockouts are read when the
-- game says them.
---------------------------------------------------------------------------

local f = CreateFrame("Frame")
for _, e in ipairs({ "UPDATE_INSTANCE_INFO", "PLAYER_ENTERING_WORLD", "BOSS_KILL" }) do pcall(f.RegisterEvent, f, e) end
pcall(f.RegisterEvent, f, "GET_ITEM_INFO_RECEIVED")
pcall(f.RegisterEvent, f, "PLAYER_LOGOUT")
local refreshPending = false
local function refreshViews()
	if refreshPending or not (C_Timer and C_Timer.After) then return end
	refreshPending = true
	C_Timer.After(1, function()
		refreshPending = false
		local J = BP.Journal
		if J then
			if J.ForgetDrops then J.ForgetDrops() end
			if J.state and (J.state.kind == "raids" or J.state.kind == "sets") and J.Render then pcall(J.Render, true) end
		end
	end)
end
f:SetScript("OnEvent", function(_, event, itemId)
	if event == "PLAYER_LOGOUT" then
		-- What the Raids view sees, kept with your settings as the game saves
		-- them (a /reload too): /bpath raids why says the same in chat.
		local lines = {}
		pcall(R.Explain, nil, lines)
		if type(BiSPathChar) == "table" then BiSPathChar.raidCheck = { at = time and time() or 0, lines = lines } end
		return
	end
	if event == "GET_ITEM_INFO_RECEIVED" then
		itemId = tonumber(itemId)
		if itemId and items[itemId] and not waiting[itemId] then refreshViews() end -- (a name came)
		if itemId and waiting[itemId] then
			waiting[itemId] = nil
			local rec = R.Rec(itemId)
			if rec and not rec.statsRead then
				local st = R.Stats(itemId)
				if st and next(st) then rec.stats, rec.statsRead = st, true; statN = statN + 1 end
			end
			refreshViews()
		end
	elseif event == "UPDATE_INSTANCE_INFO" then readSaved()
	elseif RequestRaidInfo then pcall(RequestRaidInfo) end
end)
BP.On("LOGIN", function()
	if not (C_Timer and C_Timer.NewTicker) then return end
	local t
	t = C_Timer.NewTicker(0.2, function()
		if R.Step() and t then
			t:Cancel()
			R.Warm() -- their slots and types, from the game
			-- The Raids view and the Sets view read them in from now on.
			if BP.Journal and BP.Journal.ForgetRaids then BP.Journal.ForgetRaids() end
			if BP.Sets and BP.Sets.Forget then BP.Sets.Forget() end
			-- What the Raids view sees, kept with your settings (for a bug
			-- report: /bpath raids why says the same in chat).

			-- The Dungeons tab's Raids view, if it's showing, with them in.
			local J = BP.Journal
			if J and J.state and J.state.kind == "raids" and J.Render then pcall(J.Render, true) end
		end
	end)
end)
