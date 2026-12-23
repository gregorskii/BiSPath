-- BiS Path: upgrades on the Auction House, from what is listed now.
--
-- A window beside the Auction House (the game's, or DaylightUI's). Find
-- upgrades asks the Auction House for the gear you can use (weapons and armor
-- at your level, and optionally the next five levels), scores every listing
-- with Forever Leveling BiS by its own link (so "of the Eagle" scores as the
-- Eagle), and lists the upgrades, one row an item at its cheapest: sorted by
-- price (the default), by upgrade, or by upgrade per gold, and filtered by
-- name, kind (armor, weapons, jewelry), slot, stat, price and upgrade. A
-- click searches the item in the Auction House window, to buy there.
--
-- The game's own Auction House API (C_AuctionHouse): a browse query and its
-- pages. Nothing is bought here. Its queries go out only when the server's
-- throttle says it is ready. A browse here replaces the Auction House's own
-- browse list: whatever window shows it shows this search too.
local _, ns = ...
local BP = ns.BP

local AH = {}
BP.AH = AH

local K
local frame
local LEVELS_AHEAD = 5
local ROW_H, ROWS, WIDTH = 40, 9, 560
local TOP = 222 -- the results start under the search bar, the filter card and the status
local NO_ANSWER = 10 -- seconds without an answer before a search moves on

local state = {
	open = false,
	scanning = false, -- a browse in progress
	phase = nil,      -- the query being read: 1 now, 2 ahead
	queries = nil,
	found = {},       -- key -> listing
	results = {},     -- upgrades, sorted
	status = nil,
	sort = "value",   -- value (upgrade per gold, the default) | pct | price (low first) | priceHigh
	kind = nil,       -- armor | weapons | jewelry, or nil for all
	slot = nil,       -- one slot group, or nil for all
	maxPrice = nil,   -- copper, "afford" (what you have), or nil
	stat = nil,       -- a stat the item must have (AH.STATS), or nil
	minPct = nil,     -- the least upgrade shown, in percent, or nil
	query = nil,      -- words in the name or slot, lowercased, or nil
	idle = 0,         -- seconds since the Auction House last answered
	missed = nil,     -- the range that went unanswered, in words
	pending = nil,    -- a send waiting for the throttle
	loading = 0,      -- listings whose item data isn't in yet
	rolls = {},       -- item id -> the best real listing of an item with random rolls, once searched (AH.ReadRolls)
}
AH.state = state

local function api() return C_AuctionHouse end

-- What the last searches did, for /bpath ahlog: sends, answers, what was kept.
AH.trace = {}
local function trace(line)
	local t = AH.trace
	t[#t + 1] = string.format("%.1f  %s", GetTime and GetTime() or 0, line)
	while #t > 200 do table.remove(t, 1) end
end
function AH.PrintLog()
	if #AH.trace == 0 then BP.Print("No Auction House searches yet.") return end
	for _, line in ipairs(AH.trace) do BP.Print(line) end
end

local function db()
	local a = BP.Account()
	a.ahPanel = a.ahPanel or {}
	return a.ahPanel
end
-- Gear for the next five levels too: only once you choose it (your level by
-- default). A new key, so the old default (on, saved as nothing) is off.
local function aheadOn() return db().nextLevels == true end

---------------------------------------------------------------------------
-- Talking to the Auction House
---------------------------------------------------------------------------

-- Send when the server takes it: now, or on its "ready".
local function send(fn)
	local A = api()
	if A and A.IsThrottledMessageSystemReady and A.IsThrottledMessageSystemReady() ~= true then
		state.pending = fn
		return
	end
	state.pending = nil
	fn()
end

local function itemKeyString(k)
	return tostring(k.itemID) .. ":" .. tostring(k.itemSuffix or 0) .. ":" .. tostring(k.itemLevel or 0)
end

-- A link for an item key: the Auction House's sample, else built (the random
-- suffix is the link's suffix field).
local function keyLink(k)
	local A = api()
	if A and A.GetItemKeySampleLink then
		local ok, link = pcall(A.GetItemKeySampleLink, k)
		if ok and type(link) == "string" and link ~= "" then return link end
	end
	local suffix = k.itemSuffix or 0
	if suffix ~= 0 then return "item:" .. k.itemID .. "::::::" .. suffix end
	return "item:" .. k.itemID
end

local function itemRecord(id)
	local IDB = Polestar and Polestar.ItemDB
	return IDB and IDB.Get and IDB.Get(id) or nil
end

-- Can't you use it? The game colors what you can't meet red in the item's
-- tooltip: a level, a profession, a reputation, "Classes: Mage" on the left,
-- an armor or weapon type you can't wear (or haven't trained) on the right.
-- Polestar's record doesn't hold most of these, so the tooltip is read.
-- Gear for the next levels (ahead) passes a red "Requires Level" and a red
-- type, which a level can bring (plate at 40). Returns true (unmet) and the
-- red text, false (usable), or nil (the game hasn't the item yet).
local unmet, unmetWhy = {}, {}
local function isRed(c)
	return type(c) == "table" and (c.r or 0) > 0.9 and (c.g or 1) < 0.2 and (c.b or 1) < 0.2
end
function AH.Unmet(id, ahead)
	local k = tostring(id) .. (ahead and "+" or "")
	if unmet[k] ~= nil then return unmet[k], unmetWhy[k] end
	local T = C_TooltipInfo
	if not (T and T.GetItemByID) then return false end
	local ok, data = pcall(T.GetItemByID, id)
	if not (ok and data and data.lines and data.lines[2]) then
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		return nil
	end
	local levelLine = "^" .. (ITEM_MIN_LEVEL or "Requires Level %d"):gsub("%%d", "%%d+") .. "$"
	local out, why = false, nil
	for i = 2, #data.lines do
		local l = data.lines[i]
		if isRed(l.leftColor) and not (ahead and (l.leftText or ""):match(levelLine)) then
			out, why = true, l.leftText
		elseif not ahead and isRed(l.rightColor) then
			out, why = true, l.rightText
		end
		if out then break end
	end
	unmet[k], unmetWhy[k] = out, why
	return out, why
end
function AH.ForgetUnmet() unmet, unmetWhy = {}, {} end

-- An item with random rolls ("of the Hierophant", "of Healing") whose
-- listing doesn't say which: the Auction House lists every roll under one
-- name, and Forever Leveling BiS scores an item asked about without its roll
-- as its best roll. So the gain shown is the best roll's, not what's for sale.
-- Known by Polestar having no stats for it (a roll's stats are all it has)
-- and the listing's name being the bare item's.
local ROLL_FREE = { armor = true, dps = true, speed = true, min = true, max = true }
function AH.RollsVary(l)
	local rec = l and itemRecord(l.id)
	if not rec then return false end
	for k, v in pairs(rec.stats or {}) do
		if not ROLL_FREE[k] and type(v) == "number" and v ~= 0 then return false end
	end
	local base = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(l.id)
	if base and l.name and l.name ~= base then return false end -- the listing names its roll
	return true
end

local function groupLabel(group) return (BP.GROUP_LABEL and BP.GROUP_LABEL[group]) or group end

-- The upgrade a link is for you: points, pct (nil: an empty slot), loading.
-- For the spec you plan for (the Plan tab's), as the tracker judges it.
local function judge(link, later)
	if not BP.UpgradeOf then return nil end
	local ok, gain, pct, loading = pcall(BP.UpgradeOf, link, later)
	if not ok then return nil end
	if gain == nil then return nil, nil, loading == true end
	return gain, pct
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

-- Each order: the field and which way. A column heading's click sorts by it
-- (its natural way first: biggest upgrade, cheapest), a second click turns it.
local ORDER = {
	value = { f = "value", desc = true }, -- Best value: upgrade per gold of leveling cost
	pct = { f = "pct", desc = true }, pctLow = { f = "pct", desc = false },
	price = { f = "price", desc = false }, priceHigh = { f = "price", desc = true },
	net = { f = "net", desc = false }, netHigh = { f = "net", desc = true },
}
AH.ORDER = ORDER
local function field(r, f)
	if f == "pct" then return r.pct or 1e9 end -- an empty slot ("new") counts as the most
	if f == "net" then return r.net or r.price end
	return r[f] or 0
end
-- Two sorts at once: a column picked after another sorts within its bands
-- ("Upgrade, then Price": upgrades in bands, highest first, the cheapest
-- first in each). Percents almost never tie, so without bands the second
-- sort would change nothing.
function AH.Band(r, f)
	if f == "pct" then
		local p = r.pct
		if not p then return 5, "New slot" end
		if p >= 50 then return 4, "+50% or more" elseif p >= 25 then return 3, "+25% to +50%"
		elseif p >= 10 then return 2, "+10% to +25%" end
		return 1, "Under +10%"
	end
	local v = (f == "net") and (r.net or r.price) or r.price
	if v < 10000 then return 1, "Under 1 gold" elseif v < 100000 then return 2, "1 to 10 gold"
	elseif v < 1000000 then return 3, "10 to 100 gold" end
	return 4, "100 gold or more"
end
local function banded()
	local o = ORDER[state.sort]
	return state.sort2 and ORDER[state.sort2] and o and o.f ~= "value" and ORDER[state.sort2].f ~= o.f
end
AH.Banded = banded
local function sortResults()
	local o = ORDER[state.sort] or ORDER.value
	local o2 = banded() and ORDER[state.sort2] or nil
	table.sort(state.results, function(a, b)
		if o2 then
			local ba, bb = AH.Band(a, o.f), AH.Band(b, o.f)
			if ba ~= bb then if o.desc then return ba > bb end return ba < bb end
			local va, vb = field(a, o2.f), field(b, o2.f)
			if va ~= vb then if o2.desc then return va > vb end return va < vb end
		end
		local va, vb = field(a, o.f), field(b, o.f)
		if va ~= vb then if o.desc then return va > vb end return va < vb end
		if (a.pct or 1e9) ~= (b.pct or 1e9) then return (a.pct or 1e9) > (b.pct or 1e9) end
		if a.price ~= b.price then return a.price < b.price end
		return tostring(a.key) < tostring(b.key)
	end)
end

-- A listing's name, its random suffix included ("Dragon Finger of the
-- Eagle"): from its link, else the client's, else nil while it loads.
local function listingName(l)
	local n = type(l.link) == "string" and l.link:match("%[(.-)%]")
	if n and n ~= "" then return n end
	if GetItemInfo then
		local ok, name = pcall(GetItemInfo, l.link)
		if ok and type(name) == "string" and name ~= "" then return name end
	end
	return nil
end

-- What a vendor pays for an item (copper), or nil while its data loads.
local function sellPrice(id)
	local info = C_Item and C_Item.GetItemInfo or GetItemInfo
	if not (info and id) then return nil end
	local ok, name, _, _, _, _, _, _, _, _, _, sell = pcall(info, id)
	if ok and name and type(sell) == "number" then return sell end
	return nil
end
AH.SellPrice = sellPrice

-- The leveling cost: the price less what a vendor pays you once you outgrow
-- it (worn gear is soulbound, so the Auction House won't take it back, but a
-- vendor will). nil while the vendor price loads.
function AH.LevelingCost(price, id)
	local sell = sellPrice(id)
	if not (price and sell) then return nil, sell end
	return math.max(0, price - sell), sell
end

-- The slot filters: a kind (armor, weapons, jewelry), or one slot.
AH.KINDS = {
	{ nil, "All" },
	{ "armor", "Armor", { head = true, shoulder = true, back = true, chest = true, wrist = true, hands = true, waist = true, legs = true, feet = true } },
	{ "weapons", "Weapons", { w2h = true, w1h = true, wmh = true, woh = true, shield = true, held = true, ranged = true } },
	{ "jewelry", "Jewelry", { neck = true, finger = true, trinket = true } },
}
local function kindHas(kind, group)
	if not kind then return true end
	for _, k in ipairs(AH.KINDS) do
		if k[1] == kind then return k[3][group] == true end
	end
	return true
end

-- Stats to filter by: a part of the keys GetItemStats gives (ITEM_MOD_INTELLECT_SHORT).
AH.STATS = {
	{ nil, "Any stat" },
	{ "STAMINA", "Stamina" }, { "INTELLECT", "Intellect" }, { "SPIRIT", "Spirit" },
	{ "AGILITY", "Agility" }, { "STRENGTH", "Strength" },
	{ "SPELL", "Spell power or healing" },
}
AH.UPGRADES = { 2, 5, 10, 20, 50 }
AH.PRICES = { 10000, 50000, 100000, 250000, 500000, 1000000 }

local function statLabel(key)
	for _, st in ipairs(AH.STATS) do if st[1] == key then return st[2] end end
	return key
end

-- A listing's stats, or nil while its data loads.
local function statsOf(l)
	if l.stats then return l.stats end
	local get = (C_Item and C_Item.GetItemStats) or GetItemStats
	if not get then return nil end
	local ok, st = pcall(get, l.link)
	if ok and type(st) == "table" and next(st) ~= nil then l.stats = st end
	return l.stats
end

local function hasStat(l, key)
	if not key then return true end
	local st = statsOf(l)
	if not st then return false end
	for k in pairs(st) do if tostring(k):find(key, 1, true) then return true end end
	return false
end

local function money(c) return BP.Money(c) end
-- A price for a column: to the copper under a gold, no copper from one
-- gold, gold alone from a hundred (the tooltip has it to the copper).
local function short(c)
	c = math.floor(c or 0)
	if c >= 1000000 then return BP.Money(c - c % 10000) end
	if c >= 10000 then return BP.Money(c - c % 100) end
	return BP.Money(c)
end
local function myMoney() return GetMoney and GetMoney() or nil end

-- The price cap in copper: a sum, what you have, or nil.
local function priceCap()
	if state.maxPrice == "afford" then return myMoney() end
	return state.maxPrice
end

local function shownName(r)
	return r.name or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(r.id)) or ("item " .. r.id)
end

-- The search box: words in the item's name or its slot.
local function matches(r, q)
	if not q then return true end
	if shownName(r):lower():find(q, 1, true) then return true end
	return tostring(r.slot or ""):lower():find(q, 1, true) ~= nil
end

-- The listings of an item with random rolls, once its search (a row's
-- click, or yours in the Auction House) is in: each listing's own link
-- judged, the best kept for its row. -> true when every listing was judged.
function AH.ReadRolls(itemKey)
	local A = api()
	if not (A and A.GetNumItemSearchResults and A.GetItemSearchResultInfo and type(itemKey) == "table" and itemKey.itemID) then return false end
	local okN, n = pcall(A.GetNumItemSearchResults, itemKey)
	if not (okN and type(n) == "number" and n > 0) then return false end
	local best, all, waiting = nil, 0, false
	for i = 1, n do
		local okR, info = pcall(A.GetItemSearchResultInfo, itemKey, i)
		local link = okR and type(info) == "table" and info.itemLink
		local price = okR and type(info) == "table" and (info.buyoutAmount or info.bidAmount)
		if type(link) == "string" and price and price > 0 then
			all = all + 1
			local points, pct, loading = judge(link)
			if loading then waiting = true
			elseif points and (not best or points > best.points or (points == best.points and price < best.price)) then
				best = { points = points, pct = pct, price = price, link = link,
					name = (GetItemInfo and GetItemInfo(link)) or nil }
			end
		end
	end
	if all == 0 then return false end
	state.rolls[itemKey.itemID] = { best = best, listings = all, at = GetTime and GetTime() or 0 }
	AH.Rebuild()
	return not waiting
end

-- Listings -> upgrades worth showing (your Upgrade at least, the filters):
-- one row an item by its name (the same item listed many times, at many
-- prices, or with a random suffix whose name hasn't loaded yet), at its
-- cheapest, with how many are up. The row's upgrade is that cheapest one's.
function AH.Rebuild()
	local rows, waiting = {}, 0
	local level = UnitLevel("player") or 1
	local min = BP.Settings().minUpgrade or 0
	local counts = {} -- slot group -> rows, before the kind and slot filters
	for _, l in pairs(state.found) do
		if not l.done then
			local points, pct, loading = judge(l.link, l.ahead)
			if loading then waiting = waiting + 1
			else
				l.done, l.points, l.pct = true, points, pct
			end
		end
		-- A requirement you don't meet, read once the game has the item.
		local cant = AH.Unmet(l.id, l.ahead)
		if cant == nil then waiting = waiting + 1 end
		l.name = l.name or listingName(l)
		if not l.name and (l.itemKey.itemSuffix or 0) ~= 0 then waiting = waiting + 1 end
		if l.done and l.points and not cant and (min <= 0 or l.pct == nil or l.pct >= min) then
			local key = l.name or ("#" .. tostring(l.id))
			local r = rows[key]
			if not r then
				r = { key = key, id = l.id, name = l.name, group = l.group, slot = l.slot, listings = 0, qty = 0 }
				rows[key] = r
			end
			if AH.RollsVary(l) then r.rolls = true end
			r.listings = r.listings + 1
			r.qty = r.qty + (l.qty or 1)
			if not r.price or l.price < r.price then
				r.price, r.link, r.itemKey, r.points, r.pct, r.src = l.price, l.link, l.itemKey, l.points, l.pct, l
				r.atLevel = (l.req or 0) > level and l.req or nil
			end
		end
	end
	-- Rows whose real listings were read: the best one's roll, gain and price
	-- in place of the best roll's; none an upgrade, the row goes.
	for key, r in pairs(rows) do
		local seen = r.rolls and state.rolls[r.id]
		if seen then
			local b = seen.best
			if b and (min <= 0 or b.pct == nil or b.pct >= min) then
				r.points, r.pct, r.price, r.link = b.points, b.pct, b.price, b.link
				r.name, r.rolls, r.real = b.name or r.name, nil, seen.listings
			else
				rows[key] = nil
			end
		end
	end
	local cap = priceCap()
	local out = {}
	for _, r in pairs(rows) do
		if (not cap or r.price <= cap) and (not state.minPct or r.pct == nil or r.pct >= state.minPct)
			and matches(r, state.query) and hasStat(r.src, state.stat) then
			counts[r.group] = (counts[r.group] or 0) + 1
			if kindHas(state.kind, r.group) and (not state.slot or r.group == state.slot) then
				-- Upgrade per gold: the percent (an empty slot counts as 100) for each
				-- gold of its leveling cost (the price less what a vendor pays back).
				r.net, r.sell = AH.LevelingCost(r.price, r.id)
				r.value = (r.pct or 100) / math.max((r.net or r.price) / 10000, 0.01)
				out[#out + 1] = r
			end
		end
	end
	state.results, state.loading, state.counts = out, waiting, counts
	sortResults()
	-- Names and gains still loading: look again in a second, ten times at most a search.
	if waiting > 0 and C_Timer and C_Timer.After and not state.retry and (state.retries or 0) < 10 then
		state.retry = true
		state.retries = (state.retries or 0) + 1
		C_Timer.After(1, function() state.retry = nil; if state.loading > 0 then AH.Rebuild() end end)
	end
	AH.Refresh()
	return out
end

-- One browse result -> a listing to judge, when it's gear for you.
local function take(r, ahead)
	local k = r and r.itemKey
	if type(k) ~= "table" or not k.itemID then return "no item" end
	local it = itemRecord(k.itemID)
	if not it then return "not in Polestar" end
	local group = BP.INV_GROUP[it.inv]
	if not group then return "not gear" end
	local _, classFile = UnitClass("player")
	local level = UnitLevel("player") or 1
	local at = ahead and math.min(60, level + LEVELS_AHEAD) or level
	if not BP.Usable(it, classFile, at) then return "not usable" end
	-- The search asks for your levels, but the answer isn't held to them.
	if (it.req or 0) > at then return "too high" end
	local cant, red = AH.Unmet(k.itemID, ahead)
	if cant == true then
		trace("  skip " .. k.itemID .. ": " .. tostring(red))
		return "can't use"
	end
	if not r.minPrice or r.minPrice <= 0 then return "no price" end
	local key = itemKeyString(k)
	local l = state.found[key]
	if not l or r.minPrice < l.price then
		state.found[key] = { key = key, itemKey = k, id = k.itemID, link = keyLink(k), price = r.minPrice,
			qty = r.totalQuantity, group = group, slot = groupLabel(group), req = it.req, ahead = ahead or nil }
	end
	trace("  keep " .. k.itemID .. ": slot " .. tostring(it.inv) .. ", type " .. tostring(it.class) .. "/" .. tostring(it.subclass)
		.. ", level " .. tostring(it.req) .. (cant == nil and ", tooltip not loaded" or ""))
	return "kept"
end

local function readBrowse()
	local A = api()
	local ok, list = pcall(A.GetBrowseResults)
	if not ok or type(list) ~= "table" then trace("  results unreadable: " .. tostring(list)); return end
	local ahead = state.phase == 2
	local why = {}
	for _, r in ipairs(list) do
		local w = take(r, ahead) or "?"
		why[w] = (why[w] or 0) + 1
	end
	local bits = {}
	for w, n in pairs(why) do bits[#bits + 1] = w .. " " .. n end
	table.sort(bits)
	trace("  " .. #list .. " results: " .. (#bits > 0 and table.concat(bits, ", ") or "none"))
end

-- The range a query searches, in words.
local function phaseText(phase)
	local level = UnitLevel("player") or 1
	if phase == 2 then return "levels " .. (level + 1) .. "–" .. math.min(60, level + LEVELS_AHEAD) end
	return "your level"
end

local function nextQuery()
	state.phase = (state.phase or 0) + 1
	state.idle = 0
	local q = state.queries and state.queries[state.phase]
	if not q then
		local n = 0
		for _ in pairs(state.found) do n = n + 1 end
		trace("done: " .. n .. " kept")
		state.scanning, state.phase = false, nil
		state.status = nil
		if state.rescan then
			state.rescan = nil
			AH.Scan()
			return
		end
		AH.Rebuild()
		return
	end
	send(function()
		local A = api()
		trace("send " .. state.phase .. ": levels " .. tostring(q.minLevel) .. "-" .. tostring(q.maxLevel))
		local ok, err = pcall(A.SendBrowseQuery, q)
		if not ok then
			state.scanning, state.status = false, "The Auction House didn't take the search: " .. tostring(err)
			AH.Refresh()
		end
	end)
end

-- The queries: what you can use now, then (Ahead on) the next five levels.
function AH.Queries()
	local level = UnitLevel("player") or 1
	local E = Enum or {}
	local itemClass = E.ItemClass or {}
	local classes = { { classID = itemClass.Weapon or 2 }, { classID = itemClass.Armor or 4 } }
	local sortOrder = E.AuctionHouseSortOrder and E.AuctionHouseSortOrder.Price or 0
	-- No "usable only" filter: Forever's Auction House answers it with
	-- nothing, so the search for your level came back empty. What you can
	-- wear is judged here (BP.Usable) for both searches alike.
	local function query(minL, maxL, filters)
		return { searchString = "", sorts = { { sortOrder = sortOrder, reverseSort = false } },
			minLevel = minL, maxLevel = maxL, filters = filters, itemClassFilters = classes }
	end
	local out = { query(math.max(1, level - 10), level, {}) }
	if aheadOn() and level < 60 then
		out[2] = query(level + 1, math.min(60, level + LEVELS_AHEAD), {})
	end
	return out
end

function AH.Scan()
	if not state.open then
		state.status = "Open the Auction House first."
		AH.Refresh()
		return false
	end
	if state.scanning then return false end
	local A = api()
	if not (A and A.SendBrowseQuery and A.GetBrowseResults) then
		state.status = "This client's Auction House can't be searched by add-ons."
		AH.Refresh()
		return false
	end
	state.found, state.results = {}, {}
	AH.ForgetUnmet() -- a skill or reputation earned since counts now
	trace("search: level " .. tostring(UnitLevel("player")) .. ", " .. (not aheadOn() and "now only" or "next levels too"))
	state.scanning, state.phase, state.status = true, nil, nil
	state.retries, state.missed, state.idle, state.searched = 0, nil, 0, true
	state.queries = AH.Queries()
	AH.Refresh()
	nextQuery()
	return true
end

-- Now only, or the next five levels too. Once you have searched, it searches
-- again for the new range; a search under way finishes, then runs once more.
function AH.ToggleAhead() AH.SetAhead(not aheadOn()) end
-- Search your level only (false) or the next five levels too (true).
function AH.SetAhead(on)
	local s = db()
	if aheadOn() == (on and true or false) then return end
	s.nextLevels = on and true or nil
	if state.scanning then
		state.rescan = true
	elseif state.open and state.queries then
		AH.Scan()
	end
	AH.Refresh()
end

local function onBrowse()
	if not state.scanning then trace("answer while not searching (ignored)"); return end
	state.idle = 0
	trace("answer for " .. tostring(state.phase))
	readBrowse()
	AH.Rebuild() -- what's found so far, while the search goes on
	local A = api()
	if A.HasFullBrowseResults and A.HasFullBrowseResults() ~= true and A.RequestMoreBrowseResults then
		trace("  more pages")
		send(function() pcall(A.RequestMoreBrowseResults) end)
		return
	end
	nextQuery()
end

-- Each frame while searching: a send held for the throttle goes out once the
-- server is ready, even if its "ready" never came; a query with no answer
-- (another search, the Auction House window's own, took its place) moves on
-- after a while, so the search always finishes.
function AH.Tick(elapsed)
	if not state.scanning then return end
	state.idle = (state.idle or 0) + (elapsed or 0)
	if state.pending then
		local A = api()
		if A and A.IsThrottledMessageSystemReady and A.IsThrottledMessageSystemReady() == true then
			local fn = state.pending
			state.pending, state.idle = nil, 0
			fn()
		end
		return
	end
	if state.idle < NO_ANSWER then return end
	trace("no answer for " .. tostring(state.phase) .. " in " .. NO_ANSWER .. "s: moving on")
	state.missed = phaseText(state.phase)
	nextQuery()
end

---------------------------------------------------------------------------
-- A click: the item searched in the Auction House window, to buy there
---------------------------------------------------------------------------

-- Its name in the game's search box, and the search started. DaylightUI's
-- window, standing in for the game's, takes a name put there and searches it
-- on its Buy page; the game's own window searches it here. Without the box,
-- the shift-click route (the game puts the name in the box the same way).
function AH.Search(l)
	if not (l and state.open) then return false end
	local name = l.name or listingName(l) or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(l.id))
	if not name then return false end
	local f = _G.AuctionHouseFrame
	local bar = f and f.SearchBar
	local box = bar and bar.SearchBox
	if box and box.SetText then
		if bar.SetSearchText then pcall(bar.SetSearchText, bar, name) else box:SetText(name) end
		local daylight = _G.DaylightUIAuctionHouse
		if not (daylight and daylight.IsShown and daylight:IsShown()) and bar.StartSearch then pcall(bar.StartSearch, bar) end
		state.status = "Searched: " .. name
		AH.Refresh()
		return true
	end
	local insert = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
	if insert and type(l.link) == "string" and l.link:find("|H", 1, true) then
		pcall(insert, l.link)
		state.status = "Searched: " .. name
		AH.Refresh()
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

-- Best value: the most upgrade for the gold it really costs you (the price
-- less what a vendor pays back), the default; then by upgrade, or by price.
local SORTS = {
	{ "value", "Best value", "The most upgrade for the gold: upgrade % per gold of leveling cost (the price less what a vendor pays you back)." },
	{ "pct", "Upgrade", "The biggest upgrade first." },
	{ "price", "Price: low", "The cheapest first." },
	{ "priceHigh", "Price: high", "The dearest first." },
}

local function priceLabel(c)
	if c == "afford" then return "What I can afford" end
	return c and ("Under " .. money(c)) or "Any price"
end
local function upgradeLabel(p) return p and ("+" .. p .. "% or more") or "Any upgrade" end

-- Beside the Auction House window that is on screen.
local function place()
	if not frame then return end
	local pos = db()
	frame:ClearAllPoints()
	if pos.point then
		frame:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0)
		return
	end
	for _, name in ipairs({ "DaylightUIAuctionHouse", "AuctionHouseFrame" }) do
		local w = _G[name]
		if w and w.IsShown and w:IsShown() and w.GetRight and (w:GetRight() or 0) > 0
			and (w:GetLeft() or -1) >= 0 then
			frame:SetPoint("TOPLEFT", w, "TOPRIGHT", 8, 0)
			return
		end
	end
	frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -40, -120)
end

-- The controls: a filter segment (Small label; the chosen one on the
-- control ground in text), a dropdown (the control ground, the value in
-- Label, a chevron at the right), the hover wash.
local function wash(t, name) return BP.Wash(t, name) end
local function segment(parent, label, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetHeight(24)
	b.bg = K.tex(b, "BACKGROUND", "panelAlt")
	b.bg:SetAllPoints()
	b.hl = wash(b:CreateTexture(nil, "HIGHLIGHT"), "hover")
	b.hl:SetAllPoints()
	b.label = K.text(b, "small", "textMuted", "CENTER")
	b.label:SetPoint("CENTER")
	b.label:SetText(label)
	b:SetWidth(b.label:GetStringWidth() + 20)
	function b:SetOn(on)
		self.on = on
		self.bg:SetShown(on and true or false)
		self.label:SetTextColor(BP.Color(on and "text" or "textMuted"))
	end
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function(self)
		if not self.tooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP"); self.tooltip(GameTooltip); GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetOn(false)
	return b
end
local function dropdown(parent, width, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(width, 26)
	local bg = K.tex(b, "BACKGROUND", "panelAlt")
	bg:SetAllPoints()
	BP.Border(b, 1, 1, 1, 0.1)
	b.hl = wash(b:CreateTexture(nil, "HIGHLIGHT"), "hover")
	b.hl:SetAllPoints()
	b.label = K.text(b, "label", "text")
	b.label:SetPoint("LEFT", 10, 0)
	b.label:SetPoint("RIGHT", -24, 0)
	b.chev = b:CreateTexture(nil, "ARTWORK")
	b.chev:SetSize(12, 12)
	b.chev:SetPoint("RIGHT", -8, 0)
	b.chev:SetTexture(K.MEDIA .. "chevron-down")
	b.chev:SetVertexColor(BP.Color("textDim"))
	-- On: a filter is set (the value in text); off: "Any ..." in textDim.
	function b:SetOn(on) self.on = on; self.label:SetTextColor(BP.Color(on and "text" or "textDim")) end
	b:SetScript("OnClick", onClick)
	return b
end

local function build()
	K = BP.UIKit
	frame = CreateFrame("Frame", "BiSPathAuction", UIParent)
	frame:SetSize(WIDTH, TOP + 20 + ROWS * ROW_H + 8)
	-- Over other add-ons' windows by the Auction House (a bag window drawn
	-- in a high layer, faded, showed through it), and in front when opened.
	frame:SetFrameStrata("FULLSCREEN")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	-- A solid ground whatever the look's opacity (a see-through Polestar
	-- look shows the Auction House through the prices otherwise).
	local bg = frame:CreateTexture(nil, "BACKGROUND")
	local br, bgc, bb = BP.Color("bg")
	bg:SetColorTexture(br, bgc, bb, 0.98)
	bg:SetAllPoints()
	BP.Border(frame, 1, 1, 1, 0.12)

	local bar = CreateFrame("Button", nil, frame)
	bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT"); bar:SetHeight(34)
	-- The starlit band behind the title (BiS Path's own).
	local sky = BP.Band(frame, "BACKGROUND", 1)
	sky:SetPoint("TOPLEFT"); sky:SetPoint("TOPRIGHT"); sky:SetHeight(74)
	sky:SetTexCoord(BP.BandCoords(WIDTH, 74))
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function() frame:StartMoving() end)
	bar:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		local p, _, rel, x, y = frame:GetPoint(1)
		local s = db()
		s.point, s.rel, s.x, s.y = p, rel, x, y
	end)
	local title = K.text(bar, "label", "text")
	BP.Font(title, "title")
	title:SetPoint("LEFT", 16, 0)
	title:SetText("Auction House upgrades")
	local sub = K.text(bar, "small", "textMuted")
	sub:SetPoint("LEFT", title, "RIGHT", 8, 0)
	sub:SetText("BiS Path")
	local close = CreateFrame("Button", nil, bar)
	close:SetSize(24, 24)
	close:SetPoint("RIGHT", -8, 0)
	close.icon = close:CreateTexture(nil, "ARTWORK")
	close.icon:SetSize(12, 12); close.icon:SetPoint("CENTER")
	close.icon:SetTexture(K.MEDIA .. "close")
	close.icon:SetVertexColor(BP.Color("textDim"))
	close:SetScript("OnEnter", function(self) self.icon:SetVertexColor(BP.Color("text")) end)
	close:SetScript("OnLeave", function(self) self.icon:SetVertexColor(BP.Color("textDim")) end)
	close:SetScript("OnClick", function() frame:Hide() end)

	frame.scan = K.primary(frame, "Find upgrades", function() AH.Scan() end, 124)
	frame.scan:SetHeight(28)
	frame.scan:SetPoint("TOPLEFT", 16, -42)
	-- Which levels: two choices side by side, the one in use lit (one button
	-- whose label was the setting read as an action to take).
	frame.now = segment(frame, "Your level", function() AH.SetAhead(false) end)
	frame.now:SetHeight(28)
	frame.now:SetPoint("LEFT", frame.scan, "RIGHT", 6, 0)
	frame.now.tooltip = function(tt)
		tt:AddLine("Your level")
		tt:AddLine("Only gear you can wear now.", 0.7, 0.7, 0.7, true)
	end
	frame.ahead = segment(frame, "+ next " .. LEVELS_AHEAD .. " levels", function() AH.SetAhead(true) end)
	frame.ahead:SetHeight(28)
	frame.ahead:SetPoint("LEFT", frame.now, "RIGHT", 0, 0)
	frame.ahead.tooltip = function(tt)
		tt:AddLine("Next levels")
		tt:AddLine("Also gear for the next " .. LEVELS_AHEAD .. " levels, to buy now and wear when you get there (\"wear at\").", 0.7, 0.7, 0.7, true)
	end
	local levelsBox = CreateFrame("Frame", nil, frame)
	levelsBox:SetPoint("TOPLEFT", frame.now, "TOPLEFT")
	levelsBox:SetPoint("BOTTOMRIGHT", frame.ahead, "BOTTOMRIGHT")
	BP.Border(levelsBox, 1, 1, 1, 0.1)

	-- Words in the name or slot.
	local box = CreateFrame("EditBox", nil, frame)
	box:SetHeight(28)
	box:SetPoint("LEFT", frame.ahead, "RIGHT", 8, 0)
	box:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
	box:SetAutoFocus(false)
	box:SetFontObject(GameFontHighlightSmall)
	box:SetTextInsets(28, 8, 0, 0)
	box:SetMaxLetters(40)
	-- A search well: shade at 35%, a hairline, the search glyph.
	local boxBg = box:CreateTexture(nil, "BACKGROUND")
	boxBg:SetColorTexture(0, 0, 0.02, 0.35)
	boxBg:SetAllPoints()
	BP.Border(box, 1, 1, 1, 0.1)
	box.glyph = box:CreateTexture(nil, "ARTWORK")
	box.glyph:SetSize(13, 13); box.glyph:SetPoint("LEFT", 9, 0)
	box.glyph:SetTexture(K.MEDIA .. "search")
	box.glyph:SetVertexColor(BP.Color("textMuted"))
	box.hint = K.text(box, "label", "textMuted")
	box.hint:SetPoint("LEFT", 28, 0)
	box.hint:SetText("Search names or slots")
	box:SetScript("OnTextChanged", function(self)
		local t = (self:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
		self.hint:SetShown(t == "")
		local q = t ~= "" and t:lower() or nil
		if q ~= state.query then state.query = q; AH.Rebuild() end
	end)
	box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	frame.search = box

	-- The filters, in a card of labelled rows: what to show, what it must
	-- have, the order. Choices of one are joined; menus have a chevron.
	local card = CreateFrame("Frame", nil, frame)
	card:SetPoint("TOPLEFT", 16, -82)
	card:SetPoint("RIGHT", frame, "RIGHT", -16, 0)
	card:SetHeight(108)
	local cardBg = K.tex(card, "BACKGROUND", "panel")
	cardBg:SetAllPoints()
	BP.Border(card, 1, 1, 1, 0.08)
	frame.card = card
	-- Rows of 36px split by hairlines: the label (Body, textDim) at 16,
	-- the controls on one column after it.
	local LABEL_W, ROW1, ROW2, ROW3 = 76, -5, -41, -77
	local function label(textStr, y)
		local fs = K.text(card, "body", "textDim")
		fs:SetPoint("LEFT", card, "TOPLEFT", 16, y - 13)
		fs:SetText(textStr)
	end
	for _, ly in ipairs({ -36, -72 }) do
		local line = wash(card:CreateTexture(nil, "ARTWORK"), "divider")
		line:SetHeight(1)
		line:SetPoint("TOPLEFT", 1, ly); line:SetPoint("TOPRIGHT", -1, ly)
	end
	-- Joined choices: each pill overlaps its neighbour's hairline.
	local function segments(list, y, onPick)
		local out, x = {}, LABEL_W
		for i, it in ipairs(list) do
			local b = segment(card, it[2], function() onPick(it[1]) end)
			b:SetPoint("TOPLEFT", x, y - 1)
			b.key = it[1]
			out[i] = b
			x = x + b:GetWidth() + 2
		end
		return out, x
	end
	local function menuPill(width) return dropdown(card, width) end

	label("Show", ROW1)
	local kx
	frame.kinds, kx = segments(AH.KINDS, ROW1, function(key)
		state.kind, state.slot = key, nil
		if frame.menu then frame.menu:Hide() end
		AH.Rebuild()
	end)
	frame.slotPill = menuPill(130)
	frame.slotPill:SetScript("OnClick", function() AH.SlotMenu() end)
	frame.slotPill:SetPoint("TOPLEFT", kx + 10, ROW1)

	label("Filter", ROW2)
	frame.statPill = menuPill(128)
	frame.statPill:SetScript("OnClick", function() AH.StatMenu() end)
	frame.statPill:SetPoint("TOPLEFT", LABEL_W, ROW2)
	frame.pricePill = menuPill(128)
	frame.pricePill:SetScript("OnClick", function() AH.PriceMenu() end)
	frame.pricePill:SetPoint("LEFT", frame.statPill, "RIGHT", 6, 0)
	frame.upgradePill = menuPill(128)
	frame.upgradePill:SetScript("OnClick", function() AH.UpgradeMenu() end)
	frame.upgradePill:SetPoint("LEFT", frame.pricePill, "RIGHT", 6, 0)

	label("Sort", ROW3)
	frame.sorts = segments(SORTS, ROW3, function(key)
		state.sort, state.sort2 = key, nil; db().sort, db().sort2 = key, nil
		sortResults(); AH.Refresh()
	end)
	for i, b in ipairs(frame.sorts) do
		local so = SORTS[i]
		b.tooltip = function(tt) tt:AddLine(so[2]); tt:AddLine(so[3], 0.7, 0.7, 0.7, true) end
	end

	frame.status = K.text(frame, "small", "textMuted")
	frame.status:SetPoint("TOPLEFT", 16, -200)
	frame.status:SetPoint("RIGHT", -100, 0)
	frame.status:SetJustifyH("LEFT")
	-- Every filter off at once: a quiet link, not another button.
	frame.clear = CreateFrame("Button", nil, frame)
	frame.clear:SetSize(90, 16)
	frame.clear:SetPoint("TOPRIGHT", -16, -199)
	frame.clear.label = K.text(frame.clear, "small", "accent", "RIGHT")
	frame.clear.label:SetPoint("RIGHT", 0, 0)
	frame.clear.label:SetText("Clear filters")
	frame.clear:SetScript("OnClick", function() AH.ClearFilters() end)
	frame.clear:SetScript("OnEnter", function(self) self.label:SetTextColor(BP.Color("text")) end)
	frame.clear:SetScript("OnLeave", function(self) self.label:SetTextColor(BP.Color("accent")) end)

	local scroll = K.scrollArea(frame)
	scroll:SetPoint("TOPLEFT", 0, -TOP)
	scroll:SetPoint("BOTTOMRIGHT", 0, 6)
	frame.scroll = scroll
	frame.body = scroll.child
	frame.body:SetWidth(WIDTH)
	frame.rows = {}
	-- Column heads: what each number is (the leveling cost explained on hover).
	local head = CreateFrame("Frame", nil, frame.body)
	head:SetHeight(20)
	head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT")
	local headRule = wash(head:CreateTexture(nil, "ARTWORK"), "divider")
	headRule:SetHeight(1)
	headRule:SetPoint("BOTTOMLEFT", 16, 0); headRule:SetPoint("BOTTOMRIGHT", -16, 0)
	local itemCap = K.text(head, "label", "textMuted")
	itemCap:SetPoint("LEFT", 16, 0)
	itemCap:SetText("Item")
	-- Sortable headings: a click sorts by the column, again turns it; the
	-- sorted one in text with an arrow for its way.
	frame.cols = {}
	local function col(textStr, right, width, key, turned, tip)
		local b = CreateFrame("Button", nil, head)
		b:SetSize(width, 20)
		b:SetPoint("RIGHT", right, 0)
		b.label = K.text(b, "label", "textMuted", "RIGHT")
		b.label:SetPoint("RIGHT", 0, 0)
		b.label:SetText(textStr)
		b.arrow = b:CreateTexture(nil, "ARTWORK")
		b.arrow:SetSize(10, 10)
		b.arrow:SetPoint("RIGHT", b.label, "LEFT", -4, 0)
		b.key, b.turned = key, turned
		-- The first column clicked sorts; another after it sorts within the
		-- first's bands; a click on either turns its way.
		b:SetScript("OnClick", function(self)
			local function mine(k) return k == self.key or k == self.turned end
			if mine(state.sort) then
				state.sort = (state.sort == self.key) and self.turned or self.key
			elseif mine(state.sort2) then
				state.sort2 = (state.sort2 == self.key) and self.turned or self.key
			elseif ORDER[state.sort] and ORDER[state.sort].f ~= "value" then
				state.sort2 = self.key
			else
				state.sort, state.sort2 = self.key, nil
			end
			db().sort, db().sort2 = state.sort, state.sort2
			sortResults(); AH.Refresh()
		end)
		b:SetScript("OnEnter", function(self)
			self.label:SetTextColor(BP.Color("text"))
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(textStr)
			for _, line in ipairs(tip) do GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
			GameTooltip:AddLine("Click to sort by it, again to turn it. After another column, it sorts within that one's bands (Upgrade, then Price: the cheapest of each upgrade band first). Sort above goes back to one.", 0.6, 0.6, 0.6, true)
			GameTooltip:Show()
		end)
		b:SetScript("OnLeave", function() GameTooltip:Hide(); AH.Refresh() end)
		frame.cols[#frame.cols + 1] = b
		return b
	end
	col("Upgrade", -222, 90, "pct", "pctLow", { "How much better than what you wear in that slot." })
	col("Price", -124, 90, "price", "priceHigh", { "The cheapest listing's price." })
	col("Leveling cost", -16, 104, "net", "netHigh", {
		"The price less what a vendor pays you when you outgrow the item and sell it.",
		"Once you wear it, it's soulbound: the Auction House won't take it back, but any vendor will. So a 1g item a vendor buys for 98s costs you 2s for the levels you wear it.",
		"Best value sorts by upgrade per gold of it. Price filters use the full price: that's what you need on hand." })
	frame.colHead = head

	state.sort = db().sort or state.sort
	state.sort2 = db().sort2
	frame:SetScript("OnShow", function(self) place(); if self.Raise then self:Raise() end; AH.Refresh() end)
	frame:Hide()
	tinsert(UISpecialFrames, "BiSPathAuction")
end

-- The filters on, in words ('"robe" · Weapons › Ranged · Intellect · under 10g'), or nil.
function AH.FilterText()
	local bits = {}
	if state.query then bits[#bits + 1] = '"' .. state.query .. '"' end
	local kind
	for _, k in ipairs(AH.KINDS) do if k[1] and k[1] == state.kind then kind = k[2] end end
	if kind and state.slot then bits[#bits + 1] = kind .. " › " .. groupLabel(state.slot)
	elseif state.slot then bits[#bits + 1] = groupLabel(state.slot)
	elseif kind then bits[#bits + 1] = kind end
	if state.stat then bits[#bits + 1] = "with " .. statLabel(state.stat) end
	if state.maxPrice == "afford" then bits[#bits + 1] = "what you can afford"
	elseif state.maxPrice then bits[#bits + 1] = "under " .. money(state.maxPrice) end
	if state.minPct then bits[#bits + 1] = "+" .. state.minPct .. "% or more" end
	if #bits == 0 then return nil end
	return "showing " .. table.concat(bits, " · ")
end

function AH.ClearFilters()
	state.kind, state.slot, state.maxPrice, state.stat, state.minPct, state.query = nil, nil, nil, nil, nil, nil
	if frame and frame.menu then frame.menu:Hide() end
	if frame and frame.search then frame.search:SetText(""); frame.search:ClearFocus() end
	AH.Rebuild()
end

-- A menu under a pill: items of { label, on, pick }. The pill again closes it.
local function openMenu(anchor, items, width)
	local m = frame.menu
	if not m then
		m = CreateFrame("Frame", nil, frame)
		m:SetFrameStrata("FULLSCREEN_DIALOG")
		local bg = K.tex(m, "BACKGROUND", "panel")
		bg:SetAllPoints()
		BP.Border(m, 1, 1, 1, 0.18)
		m.items = {}
		m:Hide()
		frame.menu = m
	end
	if m:IsShown() and m.anchor == anchor then m:Hide(); return end
	m.anchor = anchor
	for i, it in ipairs(items) do
		local b = m.items[i]
		if not b then
			b = K.pill(m, "", nil, 150)
			b:SetHeight(20)
			m.items[i] = b
		end
		b:SetWidth(width - 8)
		b:ClearAllPoints(); b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 22)
		b.label:SetText(it[1])
		b:SetScript("OnClick", function() m:Hide(); it[3]() end)
		b:SetOn(it[2])
		b:Show()
	end
	for i = #items + 1, #m.items do m.items[i]:Hide() end
	m:SetSize(width, 8 + #items * 22)
	m:ClearAllPoints(); m:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	m:Show()
end

-- The slots with upgrades (in the kind chosen), with how many each.
function AH.SlotMenu()
	local groups = {}
	for g, n in pairs(state.counts or {}) do
		if kindHas(state.kind, g) then groups[#groups + 1] = { g, n } end
	end
	table.sort(groups, function(a, b) return groupLabel(a[1]) < groupLabel(b[1]) end)
	local items = { { "Any slot", state.slot == nil, function() state.slot = nil; AH.Rebuild() end } }
	for _, gr in ipairs(groups) do
		items[#items + 1] = { groupLabel(gr[1]) .. "  (" .. gr[2] .. ")", state.slot == gr[1],
			function() state.slot = gr[1]; AH.Rebuild() end }
	end
	openMenu(frame.slotPill, items, 158)
end

function AH.StatMenu()
	local items = {}
	for _, st in ipairs(AH.STATS) do
		items[#items + 1] = { st[2], state.stat == st[1], function() state.stat = st[1]; AH.Rebuild() end }
	end
	openMenu(frame.statPill, items, 170)
end

function AH.PriceMenu()
	local items = { { "Any price", state.maxPrice == nil, function() state.maxPrice = nil; AH.Rebuild() end } }
	local have = myMoney()
	if have then
		items[#items + 1] = { "What I can afford (" .. money(have) .. ")", state.maxPrice == "afford",
			function() state.maxPrice = "afford"; AH.Rebuild() end }
	end
	for _, c in ipairs(AH.PRICES) do
		items[#items + 1] = { "Under " .. money(c), state.maxPrice == c, function() state.maxPrice = c; AH.Rebuild() end }
	end
	openMenu(frame.pricePill, items, 200)
end

function AH.UpgradeMenu()
	local items = { { "Any upgrade", state.minPct == nil, function() state.minPct = nil; AH.Rebuild() end } }
	for _, p in ipairs(AH.UPGRADES) do
		items[#items + 1] = { upgradeLabel(p), state.minPct == p, function() state.minPct = p; AH.Rebuild() end }
	end
	openMenu(frame.upgradePill, items, 150)
end

local function row(i)
	local r = frame.rows[i]
	if r then return r end
	r = CreateFrame("Button", nil, frame.body)
	r:SetHeight(ROW_H)
	r.hl = wash(r:CreateTexture(nil, "HIGHLIGHT"), "hover")
	r.hl:SetAllPoints()
	r.line = wash(r:CreateTexture(nil, "ARTWORK"), "divider")
	r.line:SetAlpha(0.5)
	r.line:SetHeight(1)
	r.line:SetPoint("BOTTOMLEFT", 16, 0); r.line:SetPoint("BOTTOMRIGHT", -16, 0)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(24, 24)
	r.icon:SetPoint("LEFT", 16, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.name = K.text(r, "label", "text")
	r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, 1)
	r.name:SetPoint("RIGHT", -310, 0)
	r.name:SetJustifyH("LEFT")
	r.sub = K.text(r, "small", "textMuted")
	r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, -1)
	r.sub:SetPoint("RIGHT", -310, 0)
	r.sub:SetJustifyH("LEFT")
	r.gain = K.text(r, "number", "success", "RIGHT")
	r.gain:SetPoint("RIGHT", -222, 0)
	r.price = K.text(r, "number", "text", "RIGHT")
	r.price:SetPoint("RIGHT", -124, 0)
	r.net = K.text(r, "number", "textDim", "RIGHT")
	r.net:SetPoint("RIGHT", -16, 0)
	r:SetScript("OnEnter", function(self)
		if not self.listing then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		pcall(GameTooltip.SetHyperlink, GameTooltip, self.listing.link)
		local l = self.listing
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine("Price (cheapest)", money(l.price), 0.7, 0.7, 0.7, 1, 1, 1)
		if l.sell then
			GameTooltip:AddDoubleLine("A vendor pays back", money(l.sell), 0.7, 0.7, 0.7, 1, 1, 1)
			GameTooltip:AddDoubleLine("Leveling cost", l.net > 0 and money(l.net) or "nothing", 0.7, 0.7, 0.7, 0.4, 1, 0.5)
			GameTooltip:AddLine("What it really costs you: the price less what a vendor pays when you outgrow it and sell it. Once you wear it it's soulbound, so the Auction House won't take it back, but any vendor will.", 0.6, 0.6, 0.6, true)
		end
		if l.rolls then
			GameTooltip:AddLine("Random rolls: the gain is this item's best roll. The listings may be other rolls, worth less or nothing to you: click to search it, then hover each listing for its own gain.", 1, 0.82, 0, true)
		end
		GameTooltip:AddDoubleLine("Listed", l.listings .. (l.listings == 1 and " auction" or " auctions"), 0.7, 0.7, 0.7, 1, 1, 1)
		local have = myMoney()
		if have and l.price > have then GameTooltip:AddLine("More than you have (" .. money(have) .. ")", 1, 0.4, 0.4) end
		GameTooltip:AddLine("Click: search it in the Auction House, to buy there", 0.6, 0.6, 0.6)
		GameTooltip:Show(); BP.Compare(GameTooltip)
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", function(self) if self.listing then AH.Search(self.listing) end end)
	frame.rows[i] = r
	return r
end

function AH.Refresh()
	if not (frame and frame:IsShown()) then return end
	for _, b in ipairs(frame.sorts) do b:SetOn(b.key == state.sort) end
	local two = banded()
	for _, b in ipairs(frame.cols) do
		local first = state.sort == b.key or state.sort == b.turned
		local second = two and (state.sort2 == b.key or state.sort2 == b.turned)
		b.label:SetTextColor(BP.Color((first or second) and "text" or "textMuted"))
		b.arrow:SetShown(first or second or false)
		if first or second then
			local o = ORDER[first and state.sort or state.sort2]
			b.arrow:SetTexture(K.MEDIA .. (o.desc and "chevron-down" or "chevron-up"))
			b.arrow:SetVertexColor(BP.Color(first and "accent" or "textDim"))
		end
	end
	frame.ahead:SetOn(aheadOn())
	frame.now:SetOn(not aheadOn())
	for _, b in ipairs(frame.kinds) do b:SetOn(b.key == state.kind) end
	frame.slotPill:SetOn(state.slot ~= nil)
	frame.statPill:SetOn(state.stat ~= nil)
	frame.pricePill:SetOn(state.maxPrice ~= nil)
	frame.upgradePill:SetOn(state.minPct ~= nil)
	local chev = "" -- the dropdowns draw their own chevron
	frame.slotPill.label:SetText((state.slot and groupLabel(state.slot) or "Any slot") .. chev)
	frame.statPill.label:SetText(statLabel(state.stat) .. chev)
	frame.pricePill.label:SetText(priceLabel(state.maxPrice) .. chev)
	frame.upgradePill.label:SetText(upgradeLabel(state.minPct) .. chev)
	local status = state.status
	if not status then
		local n = #state.results
		if state.scanning then
			local total = state.queries and #state.queries or 1
			status = "Searching " .. phaseText(state.phase)
				.. (total > 1 and (" (" .. (state.phase or 1) .. " of " .. total .. ")") or "")
				.. "  ·  " .. n .. " so far"
		elseif not state.searched then status = "Find upgrades searches what's listed now."
		else
			local f = AH.FilterText()
			-- Nothing to show: say why, and what might find some.
			local wider = (not aheadOn() and (UnitLevel("player") or 60) < 60) and ": try + next " .. LEVELS_AHEAD .. " levels" or "."
			if n > 0 then status = n .. (n == 1 and " upgrade" or " upgrades")
			elseif next(state.found) == nil then status = "No gear you can use is listed" .. wider
			elseif f then status = "No upgrades match these filters"
			elseif state.loading > 0 then status = "Checking what's listed"
			else status = "Nothing listed beats what you wear" .. wider end
			if f then status = status .. "  ·  " .. K.colored("accent", f) end
			if state.loading > 0 then status = status .. "  ·  " .. state.loading .. " still loading" end
			if state.missed then status = status .. "  ·  no answer for " .. state.missed .. ": search again" end
		end
	end
	frame.status:SetText(status)
	frame.clear:SetShown(AH.FilterText() ~= nil)
	local y = 0
	frame.colHead:SetShown(#state.results > 0)
	if #state.results > 0 then y = 24 end
	-- With two sorts, a small header over each of the first's bands.
	frame.bandHeads = frame.bandHeads or {}
	for _, h in ipairs(frame.bandHeads) do h:Hide() end
	local nb, lastBand = 0, nil
	local bandField = banded() and ORDER[state.sort].f or nil
	for i, l in ipairs(state.results) do
		if bandField then
			local bn, bl = AH.Band(l, bandField)
			if bn ~= lastBand then
				lastBand = bn
				nb = nb + 1
				local h = frame.bandHeads[nb]
				if not h then
					h = CreateFrame("Frame", nil, frame.body)
					h:SetHeight(26)
					h.label = K.text(h, "small", "textMuted")
					h.label:SetPoint("BOTTOMLEFT", 16, 5)
					h.count = K.text(h, "number", "textMuted", "RIGHT")
					h.count:SetPoint("BOTTOMRIGHT", -16, 5)
					h.rule = wash(h:CreateTexture(nil, "ARTWORK"), "divider")
					h.rule:SetHeight(1)
					h.rule:SetPoint("BOTTOMLEFT", 16, 0); h.rule:SetPoint("BOTTOMRIGHT", -16, 0)
					frame.bandHeads[nb] = h
				end
				local n = 0
				for _, o in ipairs(state.results) do if AH.Band(o, bandField) == bn then n = n + 1 end end
				h.label:SetText(bl)
				h.count:SetText(tostring(n))
				h:ClearAllPoints(); h:SetPoint("TOPLEFT", 0, -y); h:SetPoint("RIGHT", frame.body, "RIGHT", 0, 0)
				h:Show()
				y = y + 26
			end
		end
		local r = row(i)
		r.listing = l
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", frame.body, "RIGHT", 0, 0)
		r.icon:SetTexture(K.itemIcon(l.id))
		r.name:SetText(shownName(l))
		r.name:SetTextColor(K.itemColor(l.id))
		r.sub:SetText(l.slot .. (l.atLevel and ("  ·  wear at " .. l.atLevel) or "")
			.. (l.listings > 1 and ("  ·  " .. l.listings .. " listed") or "")
			.. (l.rolls and ("  ·  " .. K.colored("warning", "best roll: click to rate the listings")) or "")
			.. (l.real and ("  ·  " .. K.colored("success", "best of " .. l.real .. " listings")) or ""))
		r.gain:SetText(BP.GainText({ gainPct = l.pct, newSlot = l.pct == nil, value = l.points }))
		r.gain:SetTextColor(BP.Color(l.rolls and "warning" or "success"))
		r.price:SetText(short(l.price))
		local have = myMoney()
		if have and l.price > have then r.price:SetTextColor(1, 0.4, 0.4) else r.price:SetTextColor(1, 1, 1) end
		r.net:SetText(l.net == nil and "|c" .. BP.Hex("textMuted") .. "..|r" or (l.net > 0 and short(l.net) or "free"))
		r:Show()
		y = y + ROW_H
	end
	for i = #state.results + 1, #frame.rows do frame.rows[i]:Hide(); frame.rows[i].listing = nil end
	frame.body:SetHeight(math.max(y, 1))
end

-- The button that opens the window: at the Auction House window's top right
-- corner, outside it, so the window doesn't open over the Auction House
-- unasked. Shown with the Auction House while the window is closed.
local opener
local function ahWindow()
	for _, name in ipairs({ "DaylightUIAuctionHouse", "AuctionHouseFrame" }) do
		local w = _G[name]
		if w and w.IsShown and w:IsShown() then return w end
	end
	return nil
end
local function placeOpener()
	if not opener then return end
	opener:ClearAllPoints()
	local w = ahWindow()
	if w then opener:SetPoint("TOPLEFT", w, "TOPRIGHT", 4, -8)
	else opener:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -40, -120) end
end
function AH.ShowOpener()
	if not opener then
		K = BP.UIKit
		opener = segment(UIParent, "BiS Path  ›", function() AH.Show() end)
		opener:SetHeight(28)
		opener:SetWidth(opener.label:GetStringWidth() + 28)
		opener:SetFrameStrata("HIGH")
		opener:SetOn(true)
		BP.Border(opener, 1, 1, 1, 0.15)
		opener.tooltip = function(tt)
			tt:AddLine("BiS Path upgrades")
			tt:AddLine("What's for sale that is an upgrade for you.", 0.7, 0.7, 0.7, true)
		end
		AH.Opener = opener
	end
	placeOpener()
	opener:Show()
end
function AH.HideOpener() if opener then opener:Hide() end end

function AH.Show()
	if not frame then
		build()
		-- Closed with the Auction House still open: the button again.
		frame:SetScript("OnHide", function() if state.open and BP.Settings().ahPanel ~= false then AH.ShowOpener() end end)
	end
	AH.HideOpener()
	frame:Show()
end
function AH.Hide() if frame then frame:Hide() end end
function AH.Frame() return frame end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
	"ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED",
	"AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
	"AUCTION_HOUSE_BROWSE_FAILURE" }) do
	pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnUpdate", function(_, elapsed) if state.scanning then AH.Tick(elapsed) end end)
ev:SetScript("OnEvent", function(_, event, ...)
	if event == "ITEM_SEARCH_RESULTS_UPDATED" or event == "ITEM_SEARCH_RESULTS_ADDED" then
		-- An item's listings, searched: rate each roll (its names and gains may
		-- still be loading: once more a second later).
		local itemKey = ...
		local id = type(itemKey) == "table" and itemKey.itemID
		local wanted = false
		for _, l in pairs(state.found) do if l.id == id and AH.RollsVary(l) then wanted = true; break end end
		if wanted and not AH.ReadRolls(itemKey) and C_Timer and C_Timer.After then
			C_Timer.After(1, function() AH.ReadRolls(itemKey) end)
		end
		return
	end
	if event == "AUCTION_HOUSE_SHOW" then
		state.open = true
		-- The button, not the window: it opens when you ask. A frame later, so
		-- it sits by the Auction House window that is drawn by then.
		-- Or the window itself, when you chose it to open by itself.
		local how = BP.Settings().ahPanel
		if how == "auto" then
			AH.Show()
		elseif how ~= false then
			AH.ShowOpener()
			if C_Timer and C_Timer.After then C_Timer.After(0, placeOpener) end
		end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		state.open, state.scanning, state.pending, state.rescan = false, false, nil, nil
		state.rolls = {} -- (listings change: rated again next visit)
		-- The last visit's search log, kept with your settings as the game saves
		-- them (a /reload too): /bpath ahlog says the same in chat.
		local shown = {}
		for _, r in ipairs(state.results or {}) do shown[#shown + 1] = tostring(r.id) .. " " .. tostring(r.name) end
		BP.Settings().ahLog = { trace = AH.trace, shown = shown }
		if frame and frame.menu then frame.menu:Hide() end
		AH.Hide()
		AH.HideOpener()
	elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
		local fn = state.pending
		if fn then state.pending = nil; fn() end
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		if state.scanning then trace(event:sub(15)) end
		onBrowse()
	elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
		trace("the Auction House refused the search")
		if state.scanning then
			state.scanning, state.rescan = false, nil
			state.status = "The Auction House turned the search down: try again in a moment."
			AH.Refresh()
		end
	end
end)
