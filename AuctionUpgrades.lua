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
local ROW_H, ROWS, WIDTH = 22, 14, 500
local NO_ANSWER = 10 -- seconds without an answer before a search moves on

local state = {
	open = false,
	scanning = false, -- a browse in progress
	phase = nil,      -- the query being read: 1 now, 2 ahead
	queries = nil,
	found = {},       -- key -> listing
	results = {},     -- upgrades, sorted
	status = nil,
	sort = "price",   -- price | pct | value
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
}
AH.state = state

local function api() return C_AuctionHouse end

-- What the last searches did, for /bpath ahlog: sends, answers, what was kept.
AH.trace = {}
local function trace(line)
	local t = AH.trace
	t[#t + 1] = string.format("%.1f  %s", GetTime and GetTime() or 0, line)
	while #t > 80 do table.remove(t, 1) end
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

local function groupLabel(group) return (BP.GROUP_LABEL and BP.GROUP_LABEL[group]) or group end

-- The upgrade a link is for you: points, pct (nil: an empty slot), loading.
local function judge(link, later)
	local FLB = BP.FLB and BP.FLB()
	if not (FLB and FLB.GetGain) then return nil end
	local ok, gain, loading = pcall(FLB.GetGain, link, nil, later and { later = true } or nil)
	if not ok then return nil end
	if gain == nil then return nil, nil, loading == true end
	if type(gain) ~= "number" or gain <= 0 then return nil end
	local okS, sc = pcall(FLB.ScoreItem, link, nil, nil)
	local pct
	if okS and type(sc) == "number" and sc - gain > 0 then pct = gain / (sc - gain) * 100 end
	return gain, pct
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------

local function sortResults()
	local by = state.sort
	table.sort(state.results, function(a, b)
		if by == "price" then
			if a.price ~= b.price then return a.price < b.price end
			if (a.pct or 1e9) ~= (b.pct or 1e9) then return (a.pct or 1e9) > (b.pct or 1e9) end
			return tostring(a.key) < tostring(b.key)
		elseif by == "value" then
			if (a.value or 0) ~= (b.value or 0) then return (a.value or 0) > (b.value or 0) end
		end
		if (a.pct or 1e9) ~= (b.pct or 1e9) then return (a.pct or 1e9) > (b.pct or 1e9) end
		return a.price < b.price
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
		l.name = l.name or listingName(l)
		if not l.name and (l.itemKey.itemSuffix or 0) ~= 0 then waiting = waiting + 1 end
		if l.done and l.points and (min <= 0 or l.pct == nil or l.pct >= min) then
			local key = l.name or ("#" .. tostring(l.id))
			local r = rows[key]
			if not r then
				r = { key = key, id = l.id, name = l.name, group = l.group, slot = l.slot, listings = 0, qty = 0 }
				rows[key] = r
			end
			r.listings = r.listings + 1
			r.qty = r.qty + (l.qty or 1)
			if not r.price or l.price < r.price then
				r.price, r.link, r.itemKey, r.points, r.pct, r.src = l.price, l.link, l.itemKey, l.points, l.pct, l
				r.atLevel = (l.req or 0) > level and l.req or nil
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
	if not BP.Usable(it, classFile, ahead and math.min(60, level + LEVELS_AHEAD) or level) then return "not usable" end
	if not r.minPrice or r.minPrice <= 0 then return "no price" end
	local key = itemKeyString(k)
	local l = state.found[key]
	if not l or r.minPrice < l.price then
		state.found[key] = { key = key, itemKey = k, id = k.itemID, link = keyLink(k), price = r.minPrice,
			qty = r.totalQuantity, group = group, slot = groupLabel(group), req = it.req, ahead = ahead or nil }
	end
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
		trace("send " .. state.phase .. ": levels " .. tostring(q.minLevel) .. "-" .. tostring(q.maxLevel)
			.. (q.filters and #q.filters > 0 and ", usable only" or ""))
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
	local usable = E.AuctionHouseFilter and E.AuctionHouseFilter.UsableOnly
	local function query(minL, maxL, filters)
		return { searchString = "", sorts = { { sortOrder = sortOrder, reverseSort = false } },
			minLevel = minL, maxLevel = maxL, filters = filters, itemClassFilters = classes }
	end
	local out = { query(math.max(1, level - 10), level, usable and { usable } or {}) }
	if db().ahead ~= false and level < 60 then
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
	trace("search: level " .. tostring(UnitLevel("player")) .. ", " .. (db().ahead == false and "now only" or "next levels too"))
	state.scanning, state.phase, state.status = true, nil, nil
	state.retries, state.missed, state.idle, state.searched = 0, nil, 0, true
	state.queries = AH.Queries()
	AH.Refresh()
	nextQuery()
	return true
end

-- Now only, or the next five levels too. Once you have searched, it searches
-- again for the new range; a search under way finishes, then runs once more.
function AH.ToggleAhead()
	local s = db()
	if s.ahead == false then s.ahead = nil else s.ahead = false end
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

local SORTS = { { "price", "Cheapest" }, { "pct", "Upgrade" }, { "value", "Per gold" } }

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

local function build()
	K = BP.UIKit
	frame = CreateFrame("Frame", "BiSPathAuction", UIParent)
	frame:SetSize(WIDTH, 144 + ROWS * ROW_H)
	frame:SetFrameStrata("HIGH")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	local bg = K.tex(frame, "BACKGROUND", "bg")
	bg:SetAllPoints()
	bg:SetAlpha(0.95)
	BP.Border(frame, 1, 1, 1, 0.12)

	local bar = CreateFrame("Button", nil, frame)
	bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT"); bar:SetHeight(28)
	local barBg = K.tex(bar, "BACKGROUND", "sidebar")
	barBg:SetAllPoints()
	bar:RegisterForDrag("LeftButton")
	bar:SetScript("OnDragStart", function() frame:StartMoving() end)
	bar:SetScript("OnDragStop", function()
		frame:StopMovingOrSizing()
		local p, _, rel, x, y = frame:GetPoint(1)
		local s = db()
		s.point, s.rel, s.x, s.y = p, rel, x, y
	end)
	local title = K.text(bar, "label", "text")
	title:SetPoint("LEFT", 10, 0)
	title:SetText("BiS Path: upgrades on the Auction House")
	local close = K.pill(bar, "×", function() frame:Hide() end, 22)
	close:SetHeight(20)
	close:SetPoint("RIGHT", -4, 0)

	frame.scan = K.primary(frame, "Find upgrades", function() AH.Scan() end, 120)
	frame.scan:SetHeight(22)
	frame.scan:SetPoint("TOPLEFT", 10, -36)
	frame.ahead = K.pill(frame, "", function() AH.ToggleAhead() end, 130)
	frame.ahead:SetHeight(22)
	frame.ahead:SetPoint("LEFT", frame.scan, "RIGHT", 6, 0)
	frame.ahead.tooltip = function(tt)
		tt:AddLine("Next levels")
		tt:AddLine("Also search gear for the next " .. LEVELS_AHEAD .. " levels, to buy now and wear when you get there. Click to switch; it searches again.", 0.7, 0.7, 0.7, true)
	end

	-- Words in the name or slot.
	local box = CreateFrame("EditBox", nil, frame)
	box:SetHeight(22)
	box:SetPoint("LEFT", frame.ahead, "RIGHT", 8, 0)
	box:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
	box:SetAutoFocus(false)
	box:SetFontObject(GameFontHighlightSmall)
	box:SetTextInsets(8, 8, 0, 0)
	box:SetMaxLetters(40)
	local boxBg = K.tex(box, "BACKGROUND", "panel")
	boxBg:SetAllPoints()
	BP.Border(box, 1, 1, 1, 0.18)
	box.hint = K.text(box, "small", "textMuted")
	box.hint:SetPoint("LEFT", 8, 0)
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

	-- What kind of gear (Armor, Weapons, Jewelry), one slot, a stat.
	frame.kinds = {}
	local x = 10
	for i, k in ipairs(AH.KINDS) do
		local b = K.pill(frame, k[2], function()
			state.kind, state.slot = k[1], nil
			if frame.menu then frame.menu:Hide() end
			AH.Rebuild()
		end, 64)
		b:SetHeight(20)
		b:SetPoint("TOPLEFT", x, -64)
		b.key = k[1]
		frame.kinds[i] = b
		x = x + 68
	end
	frame.slotPill = K.pill(frame, "Slot", function() AH.SlotMenu() end, 100)
	frame.slotPill:SetHeight(20)
	frame.slotPill:SetPoint("TOPLEFT", x, -64)
	frame.statPill = K.pill(frame, "Any stat", function() AH.StatMenu() end, 104)
	frame.statPill:SetHeight(20)
	frame.statPill:SetPoint("TOPLEFT", x + 104, -64)

	-- Order, a price cap, the least upgrade.
	frame.sorts = {}
	x = 10
	for i, so in ipairs(SORTS) do
		local b = K.pill(frame, so[2], function()
			state.sort = so[1]; db().sort = so[1]
			sortResults(); AH.Refresh()
		end, 66)
		b:SetHeight(20)
		b:SetPoint("TOPLEFT", x, -90)
		b.key = so[1]
		frame.sorts[i] = b
		x = x + 70
	end
	frame.pricePill = K.pill(frame, "Any price", function() AH.PriceMenu() end, 128)
	frame.pricePill:SetHeight(20)
	frame.pricePill:SetPoint("TOPLEFT", x + 4, -90)
	frame.upgradePill = K.pill(frame, "Any upgrade", function() AH.UpgradeMenu() end, 128)
	frame.upgradePill:SetHeight(20)
	frame.upgradePill:SetPoint("TOPLEFT", x + 136, -90)

	frame.status = K.text(frame, "small", "textMuted")
	frame.status:SetPoint("TOPLEFT", 10, -118)
	frame.status:SetPoint("RIGHT", -64, 0)
	frame.status:SetJustifyH("LEFT")
	-- Every filter off at once.
	frame.clear = K.pill(frame, "Clear", function() AH.ClearFilters() end, 50)
	frame.clear:SetHeight(18)
	frame.clear:SetPoint("TOPRIGHT", -10, -115)

	local scroll = K.scrollArea(frame)
	scroll:SetPoint("TOPLEFT", 0, -138)
	scroll:SetPoint("BOTTOMRIGHT", 0, 6)
	frame.scroll = scroll
	frame.body = scroll.child
	frame.body:SetWidth(WIDTH)
	frame.rows = {}
	-- Column heads: what each number is (the leveling cost explained on hover).
	local head = CreateFrame("Frame", nil, frame.body)
	head:SetHeight(18)
	head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT")
	local function cap(textStr, right)
		local fs = K.text(head, "caption", "textMuted", "RIGHT")
		fs:SetPoint("RIGHT", right, 0)
		fs:SetText(textStr)
		return fs
	end
	cap("UPGRADE", -184); cap("PRICE", -96)
	local lv = CreateFrame("Button", nil, head)
	lv:SetSize(92, 18)
	lv:SetPoint("RIGHT", -6, 0)
	lv.label = K.text(lv, "caption", "success", "RIGHT")
	lv.label:SetPoint("RIGHT", -4, 0)
	lv.label:SetText("LEVELING COST")
	lv:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Leveling cost")
		GameTooltip:AddLine("The price less what a vendor pays you when you outgrow the item and sell it.", 1, 1, 1, true)
		GameTooltip:AddLine("Once you wear it, it's soulbound: the Auction House won't take it back, but any vendor will. So a 1g item a vendor buys for 98s costs you 2s for the levels you wear it.", 0.8, 0.8, 0.8, true)
		GameTooltip:AddLine("Per gold sorts by it. Price filters use the full price: that's what you need on hand.", 0.6, 0.6, 0.6, true)
		GameTooltip:Show()
	end)
	lv:SetScript("OnLeave", function() GameTooltip:Hide() end)
	frame.colHead = head

	state.sort = db().sort or state.sort
	frame:SetScript("OnShow", function() place(); AH.Refresh() end)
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
		m:SetFrameStrata("DIALOG")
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
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(16, 16)
	r.icon:SetPoint("LEFT", 10, 0)
	r.name = K.text(r, "small", "text")
	r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
	r.name:SetPoint("RIGHT", -236, 0)
	r.name:SetJustifyH("LEFT")
	r.gain = K.text(r, "small", "success", "RIGHT")
	r.gain:SetPoint("RIGHT", -184, 0)
	r.price = K.text(r, "small", "text", "RIGHT")
	r.price:SetPoint("RIGHT", -96, 0)
	r.net = K.text(r, "small", "success", "RIGHT")
	r.net:SetPoint("RIGHT", -10, 0)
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
		GameTooltip:AddDoubleLine("Listed", l.listings .. (l.listings == 1 and " auction" or " auctions"), 0.7, 0.7, 0.7, 1, 1, 1)
		local have = myMoney()
		if have and l.price > have then GameTooltip:AddLine("More than you have (" .. money(have) .. ")", 1, 0.4, 0.4) end
		GameTooltip:AddLine("Click: search it in the Auction House, to buy there", 0.6, 0.6, 0.6)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	r:SetScript("OnClick", function(self) if self.listing then AH.Search(self.listing) end end)
	frame.rows[i] = r
	return r
end

function AH.Refresh()
	if not (frame and frame:IsShown()) then return end
	for _, b in ipairs(frame.sorts) do b:SetOn(b.key == state.sort) end
	frame.ahead:SetOn(db().ahead ~= false)
	for _, b in ipairs(frame.kinds) do b:SetOn(b.key == state.kind) end
	frame.slotPill:SetOn(state.slot ~= nil)
	frame.statPill:SetOn(state.stat ~= nil)
	frame.pricePill:SetOn(state.maxPrice ~= nil)
	frame.upgradePill:SetOn(state.minPct ~= nil)
	frame.ahead.label:SetText(db().ahead == false and "Now only" or ("+ next " .. LEVELS_AHEAD .. " levels"))
	frame.slotPill.label:SetText((state.slot and groupLabel(state.slot) or "Slot") .. "  v")
	frame.statPill.label:SetText(statLabel(state.stat) .. "  v")
	frame.pricePill.label:SetText(priceLabel(state.maxPrice) .. "  v")
	frame.upgradePill.label:SetText(upgradeLabel(state.minPct) .. "  v")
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
			local wider = (db().ahead == false and (UnitLevel("player") or 60) < 60) and ": try + next " .. LEVELS_AHEAD .. " levels" or "."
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
	if #state.results > 0 then y = 18 end
	for i, l in ipairs(state.results) do
		local r = row(i)
		r.listing = l
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", frame.body, "RIGHT", 0, 0)
		r.icon:SetTexture(K.itemIcon(l.id))
		local name = shownName(l)
		r.name:SetText(name .. "  |c" .. BP.Hex("textMuted") .. l.slot .. (l.atLevel and (" · at " .. l.atLevel) or "")
			.. (l.listings > 1 and (" · " .. l.listings .. " up") or "") .. "|r")
		r.name:SetTextColor(K.itemColor(l.id))
		r.gain:SetText(BP.GainText({ gainPct = l.pct, newSlot = l.pct == nil, value = l.points }))
		r.price:SetText(money(l.price))
		local have = myMoney()
		if have and l.price > have then r.price:SetTextColor(1, 0.4, 0.4) else r.price:SetTextColor(1, 1, 1) end
		r.net:SetText(l.net == nil and "|c" .. BP.Hex("textMuted") .. "..|r" or (l.net > 0 and money(l.net) or "free"))
		r:Show()
		y = y + ROW_H
	end
	for i = #state.results + 1, #frame.rows do frame.rows[i]:Hide(); frame.rows[i].listing = nil end
	frame.body:SetHeight(math.max(y, 1))
end

function AH.Show()
	if not frame then build() end
	frame:Show()
end
function AH.Hide() if frame then frame:Hide() end end
function AH.Frame() return frame end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
for _, e in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
	"AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
	"AUCTION_HOUSE_BROWSE_FAILURE" }) do
	pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnUpdate", function(_, elapsed) if state.scanning then AH.Tick(elapsed) end end)
ev:SetScript("OnEvent", function(_, event)
	if event == "AUCTION_HOUSE_SHOW" then
		state.open = true
		if BP.Settings().ahPanel ~= false then AH.Show() end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		state.open, state.scanning, state.pending, state.rescan = false, false, nil, nil
		if frame and frame.menu then frame.menu:Hide() end
		AH.Hide()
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
