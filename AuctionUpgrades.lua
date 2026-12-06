-- BiS Path: upgrades on the Auction House, from what is listed now.
--
-- A window beside the Auction House (the game's, or DaylightUI's). Find
-- upgrades asks the Auction House for the gear you can use (weapons and armor
-- at your level, and optionally the next five levels), scores every listing
-- with Forever Leveling BiS by its own link (so "of the Eagle" scores as the
-- Eagle), and lists the upgrades: sorted by upgrade, by price, or by upgrade
-- per gold, filtered by kind (armor, weapons, jewelry), slot and price. A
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
local ROW_H, ROWS, WIDTH = 22, 14, 440

local state = {
	open = false,
	scanning = false, -- a browse in progress
	phase = nil,      -- the query being read: 1 now, 2 ahead
	queries = nil,
	found = {},       -- key -> listing
	results = {},     -- upgrades, sorted
	status = nil,
	sort = "pct",     -- pct | price | value
	kind = nil,       -- armor | weapons | jewelry, or nil for all
	slot = nil,       -- one slot group, or nil for all
	maxPrice = nil,   -- copper, or nil
	pending = nil,    -- a send waiting for the throttle
	loading = 0,      -- listings whose item data isn't in yet
}
AH.state = state

local function api() return C_AuctionHouse end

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

-- Listings -> upgrades worth showing (your Upgrade at least, the filters):
-- one row an item (its suffix too), at its cheapest, with how many are up.
function AH.Rebuild()
	local rows, waiting = {}, 0
	local level = UnitLevel("player") or 1
	local min = BP.Settings().minUpgrade or 0
	local counts = {} -- slot group -> rows, before the slot filters
	for _, l in pairs(state.found) do
		if not l.done then
			local points, pct, loading = judge(l.link, l.ahead)
			if loading then waiting = waiting + 1
			else
				l.done, l.points, l.pct = true, points, pct
			end
		end
		l.name = l.name or listingName(l)
		if l.done and l.points and (min <= 0 or l.pct == nil or l.pct >= min)
			and (not state.maxPrice or l.price <= state.maxPrice) then
			local key = tostring(l.id) .. ":" .. (l.name or ("#" .. tostring(l.itemKey.itemSuffix or 0)))
			local r = rows[key]
			if not r then
				r = { key = key, id = l.id, name = l.name, link = l.link, itemKey = l.itemKey, group = l.group, slot = l.slot,
					points = l.points, pct = l.pct, price = l.price, listings = 0, qty = 0,
					atLevel = (l.req or 0) > level and l.req or nil }
				rows[key] = r
				counts[l.group] = (counts[l.group] or 0) + 1
			end
			r.listings = r.listings + 1
			r.qty = r.qty + (l.qty or 1)
			if l.price < r.price then r.price, r.link, r.itemKey = l.price, l.link, l.itemKey end
		end
	end
	local out = {}
	for _, r in pairs(rows) do
		if kindHas(state.kind, r.group) and (not state.slot or r.group == state.slot) then
			-- Upgrade per gold: the percent (an empty slot counts as 100) for each gold.
			r.value = (r.pct or 100) / math.max(r.price / 10000, 0.01)
			out[#out + 1] = r
		end
	end
	state.results, state.loading, state.counts = out, waiting, counts
	sortResults()
	if waiting > 0 and C_Timer and C_Timer.After and not state.retry then
		state.retry = true
		C_Timer.After(1, function() state.retry = nil; if state.loading > 0 then AH.Rebuild() end end)
	end
	AH.Refresh()
	return out
end

-- One browse result -> a listing to judge, when it's gear for you.
local function take(r, ahead)
	local k = r and r.itemKey
	if type(k) ~= "table" or not k.itemID then return end
	local it = itemRecord(k.itemID)
	local group = it and BP.INV_GROUP[it.inv]
	if not group then return end
	local _, classFile = UnitClass("player")
	local level = UnitLevel("player") or 1
	if not BP.Usable(it, classFile, ahead and math.min(60, level + LEVELS_AHEAD) or level) then return end
	if not r.minPrice or r.minPrice <= 0 then return end
	local key = itemKeyString(k)
	local l = state.found[key]
	if not l or r.minPrice < l.price then
		state.found[key] = { key = key, itemKey = k, id = k.itemID, link = keyLink(k), price = r.minPrice,
			qty = r.totalQuantity, group = group, slot = groupLabel(group), req = it.req, ahead = ahead or nil }
	end
end

local function readBrowse()
	local A = api()
	local ok, list = pcall(A.GetBrowseResults)
	if not ok or type(list) ~= "table" then return end
	local ahead = state.phase == 2
	for _, r in ipairs(list) do take(r, ahead) end
end

local function nextQuery()
	state.phase = (state.phase or 0) + 1
	local q = state.queries and state.queries[state.phase]
	if not q then
		state.scanning, state.phase = false, nil
		state.status = nil
		AH.Rebuild()
		return
	end
	send(function()
		local A = api()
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
	state.scanning, state.phase, state.status = true, nil, "Searching…"
	state.queries = AH.Queries()
	AH.Refresh()
	nextQuery()
	return true
end

local function onBrowse()
	if not state.scanning then return end
	readBrowse()
	local A = api()
	if A.HasFullBrowseResults and A.HasFullBrowseResults() ~= true and A.RequestMoreBrowseResults then
		send(function() pcall(A.RequestMoreBrowseResults) end)
		return
	end
	nextQuery()
end

---------------------------------------------------------------------------
-- A click: the item searched in the Auction House window, to buy there
---------------------------------------------------------------------------

local function money(c) return BP.Money(c) end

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

local SORTS = { { "pct", "Upgrade" }, { "price", "Price" }, { "value", "Per gold" } }
local PRICES = { nil, 10000, 50000, 100000, 250000, 500000, 1000000 }

local function priceLabel(c) return c and ("Under " .. money(c)) or "Any price" end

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
	frame.ahead = K.pill(frame, "", function()
		local s = db(); s.ahead = (s.ahead == false) and nil or false
		AH.Refresh()
	end, 130)
	frame.ahead:SetHeight(22)
	frame.ahead:SetPoint("LEFT", frame.scan, "RIGHT", 6, 0)
	frame.ahead.tooltip = function(tt)
		tt:AddLine("Next levels")
		tt:AddLine("Also search gear for the next " .. LEVELS_AHEAD .. " levels, to buy now and wear when you get there.", 0.7, 0.7, 0.7, true)
	end

	-- What kind of gear (Armor, Weapons, Jewelry), then one slot from a menu.
	frame.kinds = {}
	local x = 10
	for i, k in ipairs(AH.KINDS) do
		local b = K.pill(frame, k[2], function()
			state.kind, state.slot = k[1], nil
			if frame.menu then frame.menu:Hide() end
			AH.Rebuild()
		end, 70)
		b:SetHeight(20)
		b:SetPoint("TOPLEFT", x, -64)
		b.key = k[1]
		frame.kinds[i] = b
		x = x + 74
	end
	frame.slotPill = K.pill(frame, "Slot", function() AH.SlotMenu() end, 96)
	frame.slotPill:SetHeight(20)
	frame.slotPill:SetPoint("TOPLEFT", x, -64)

	-- Order, and a price cap.
	frame.sorts = {}
	x = 10
	for i, s in ipairs(SORTS) do
		local b = K.pill(frame, s[2], function() state.sort = s[1]; sortResults(); AH.Refresh() end, 74)
		b:SetHeight(20)
		b:SetPoint("TOPLEFT", x, -90)
		b.key = s[1]
		frame.sorts[i] = b
		x = x + 78
	end
	frame.pricePill = K.pill(frame, "Any price", function()
		local i = 1
		for n = 1, #PRICES + 1 do if PRICES[n] == state.maxPrice then i = n end end
		state.maxPrice = PRICES[(i % (#PRICES + 1)) + 1]
		AH.Rebuild()
	end, 140)
	frame.pricePill:SetHeight(20)
	frame.pricePill:SetPoint("TOPLEFT", x, -90)

	frame.status = K.text(frame, "small", "textMuted")
	frame.status:SetPoint("TOPLEFT", 10, -118)
	frame.status:SetPoint("RIGHT", -64, 0)
	frame.status:SetJustifyH("LEFT")
	-- Every filter off at once.
	frame.clear = K.pill(frame, "Clear", function()
		state.kind, state.slot, state.maxPrice = nil, nil, nil
		if frame.menu then frame.menu:Hide() end
		AH.Rebuild()
	end, 50)
	frame.clear:SetHeight(18)
	frame.clear:SetPoint("TOPRIGHT", -10, -115)

	local scroll = K.scrollArea(frame)
	scroll:SetPoint("TOPLEFT", 0, -138)
	scroll:SetPoint("BOTTOMRIGHT", 0, 6)
	frame.scroll = scroll
	frame.body = scroll.child
	frame.body:SetWidth(WIDTH)
	frame.rows = {}

	frame:SetScript("OnShow", function() place(); AH.Refresh() end)
	frame:Hide()
	tinsert(UISpecialFrames, "BiSPathAuction")
end

-- The filters on, in words ("Weapons › Ranged · under 10g"), or nil.
function AH.FilterText()
	local bits = {}
	local kind
	for _, k in ipairs(AH.KINDS) do if k[1] and k[1] == state.kind then kind = k[2] end end
	if kind and state.slot then bits[#bits + 1] = kind .. " › " .. groupLabel(state.slot)
	elseif state.slot then bits[#bits + 1] = groupLabel(state.slot)
	elseif kind then bits[#bits + 1] = kind end
	if state.maxPrice then bits[#bits + 1] = "under " .. money(state.maxPrice) end
	if #bits == 0 then return nil end
	return "showing " .. table.concat(bits, " · ")
end

-- The slots with upgrades (in the kind chosen), with how many each.
function AH.SlotMenu()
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
	if m:IsShown() then m:Hide(); return end
	local groups = {}
	for g, n in pairs(state.counts or {}) do
		if kindHas(state.kind, g) then groups[#groups + 1] = { g, n } end
	end
	table.sort(groups, function(a, b) return groupLabel(a[1]) < groupLabel(b[1]) end)
	table.insert(groups, 1, { nil, nil })
	for i, gr in ipairs(groups) do
		local b = m.items[i]
		if not b then
			b = K.pill(m, "", nil, 150)
			b:SetHeight(20)
			m.items[i] = b
		end
		b:ClearAllPoints(); b:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 22)
		b.label:SetText(gr[1] and (groupLabel(gr[1]) .. "  (" .. gr[2] .. ")") or "Any slot")
		b:SetScript("OnClick", function() state.slot = gr[1]; m:Hide(); AH.Rebuild() end)
		b:SetOn(state.slot == gr[1])
		b:Show()
	end
	for i = #groups + 1, #m.items do m.items[i]:Hide() end
	m:SetSize(158, 8 + #groups * 22)
	m:ClearAllPoints(); m:SetPoint("TOPLEFT", frame.slotPill, "BOTTOMLEFT", 0, -2)
	m:Show()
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
	r.name:SetPoint("RIGHT", -170, 0)
	r.name:SetJustifyH("LEFT")
	r.gain = K.text(r, "small", "success", "RIGHT")
	r.gain:SetPoint("RIGHT", -112, 0)
	r.price = K.text(r, "small", "text", "RIGHT")
	r.price:SetPoint("RIGHT", -10, 0)
	r:SetScript("OnEnter", function(self)
		if not self.listing then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		pcall(GameTooltip.SetHyperlink, GameTooltip, self.listing.link)
		local l = self.listing
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine("Cheapest", money(l.price), 0.7, 0.7, 0.7, 1, 1, 1)
		GameTooltip:AddDoubleLine("Listed", l.listings .. (l.listings == 1 and " auction" or " auctions"), 0.7, 0.7, 0.7, 1, 1, 1)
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
	frame.pricePill:SetOn(state.maxPrice ~= nil)
	frame.ahead.label:SetText(db().ahead == false and "Now only" or ("+ next " .. LEVELS_AHEAD .. " levels"))
	frame.slotPill.label:SetText((state.slot and groupLabel(state.slot) or "Slot") .. " ▾")
	frame.pricePill.label:SetText(priceLabel(state.maxPrice))
	local status = state.status
	if not status then
		local n = #state.results
		if state.scanning then status = "Searching…"
		elseif next(state.found) == nil then status = "Find upgrades searches what's listed now."
		else
			status = n .. (n == 1 and " upgrade" or " upgrades")
			local f = AH.FilterText()
			if f then status = status .. "  ·  " .. K.colored("accent", f) end
			if state.loading > 0 then status = status .. "  ·  " .. state.loading .. " still loading" end
		end
	end
	frame.status:SetText(status)
	frame.clear:SetShown(AH.FilterText() ~= nil)
	local y = 0
	for i, l in ipairs(state.results) do
		local r = row(i)
		r.listing = l
		r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, -y); r:SetPoint("RIGHT", frame.body, "RIGHT", 0, 0)
		r.icon:SetTexture(K.itemIcon(l.id))
		local name = l.name or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(l.id)) or ("item " .. l.id)
		r.name:SetText(name .. "  |c" .. BP.Hex("textMuted") .. l.slot .. (l.atLevel and (" · at " .. l.atLevel) or "")
			.. (l.listings > 1 and (" · " .. l.listings .. " up") or "") .. "|r")
		r.name:SetTextColor(K.itemColor(l.id))
		r.gain:SetText(BP.GainText({ gainPct = l.pct, newSlot = l.pct == nil, value = l.points }))
		r.price:SetText(money(l.price))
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
ev:SetScript("OnEvent", function(_, event)
	if event == "AUCTION_HOUSE_SHOW" then
		state.open = true
		if BP.Settings().ahPanel ~= false then AH.Show() end
	elseif event == "AUCTION_HOUSE_CLOSED" then
		state.open, state.scanning, state.pending = false, false, nil
		if frame and frame.menu then frame.menu:Hide() end
		AH.Hide()
	elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
		local fn = state.pending
		if fn then state.pending = nil; fn() end
	elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
		onBrowse()
	elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then
		if state.scanning then
			state.scanning, state.status = false, "The Auction House turned the search down: try again in a moment."
			AH.Refresh()
		end
	end
end)
