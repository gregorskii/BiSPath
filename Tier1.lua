-- Forever's Tier 1, crafted: what making a set's pieces takes and costs.
--
-- Four pieces of each Tier 1 set (Vestments of Conviction: leggings, hands,
-- shoulders, feet) have a crafted copy of the same name, item level 60 to the
-- drop's 70. Each takes its pattern (a vendor's: Aisarra Nightmeadow sells
-- them), Malleable Essence of Nature (from disenchanting Hyjal Summit or
-- Barrow Deeps loot) and a profession's materials, crafted at 300.
--
-- No recipe data ships with BiS Path: Polestar names each piece's recipe,
-- profession and pattern, and the pattern's vendor; the reagents are read
-- from the game, off the pattern's tooltip ("Requires Malleable Essence of
-- Nature (5), Mooncloth (3), ..."), and kept (BiSPathDB.reagents) so they're
-- there next session before the game loads the pattern again. Prices are
-- Polestar's Auction House prices; the pattern's, as its vendor's window
-- last showed it (BP.MerchantPrice).
local _, ns = ...
local BP = ns.BP

local T = {}
BP.Tier1 = T

local ESSENCE = 274030 -- Malleable Essence of Nature
T.ESSENCE = ESSENCE

local function codex() return Polestar and Polestar.Codex end
local function codexItem(id)
	local C = codex()
	local ok, rec = pcall(C and C.Item or function() end, id)
	return ok and type(rec) == "table" and rec or nil
end
local function craftSource(rec)
	for _, s in ipairs(rec and rec.sources or {}) do
		if s.type == "craft" and s.spell then return s end
	end
end

-- Crafted Tier 1 pieces by name (Polestar's English name and the game's).
local byName
local function crafts()
	if byName then return byName end
	local F = BP.Forever
	if not (F and F.RAID_ITEMS and codex()) then return {} end
	byName = {}
	for id in pairs(F.RAID_ITEMS) do
		local rec = codexItem(id)
		if craftSource(rec) then
			if rec.name then byName[rec.name] = id end
			local n = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
			if n then byName[n] = id end
		end
	end
	return byName
end
function T._Forget() byName = nil end -- for tests

-- A set piece's crafted copy (the piece itself when it's the crafted one), or nil.
function T.CraftOf(id)
	if craftSource(codexItem(id)) and BP.Forever and BP.Forever.RAID_ITEMS[id] then return id end
	local name = BP.ItemName and BP.ItemName(id)
	return name and crafts()[name] or nil
end

-- How a crafted piece is made: { spell, profession, skill, pattern, vendor,
-- vendorName, price = the vendor's record or nil }.
function T.Recipe(craftId)
	local s = craftSource(codexItem(craftId))
	if not s then return nil end
	local C = codex()
	local okR, pats = pcall(C and C.RecipeItems or function() end, s.spell)
	local pattern = okR and type(pats) == "table" and pats[1] or nil
	local vendor
	for _, src in ipairs((pattern and codexItem(pattern) or {}).sources or {}) do
		if src.type == "vendor" and src.npc then vendor = src.npc; break end
	end
	local okN, npc = pcall(C and C.Npc or function() end, vendor)
	return { spell = s.spell, profession = s.profession, skill = s.skill or 300, pattern = pattern, vendor = vendor,
		vendorName = okN and type(npc) == "table" and npc.name or nil,
		price = vendor and pattern and BP.MerchantPrice and BP.MerchantPrice(vendor, pattern) or nil }
end

-- An item's id by its name: the game's, else Polestar's names (one walk for
-- every name still wanted, cached).
local nameIds = {}
local function idOf(name)
	if nameIds[name] ~= nil then return nameIds[name] or nil end
	local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	local ok, id = pcall(f or function() end, name)
	if ok and type(id) == "number" then nameIds[name] = id; return id end
	local C = codex()
	if C and C.Each then
		C.Each("item", function(i, n) if n == name then id = i; return false end end)
	end
	nameIds[name] = type(id) == "number" and id or false
	return nameIds[name] or nil
end
T._idOf = idOf

-- The reagents in a pattern tooltip's "Requires A (n), B (n)" line: the one
-- whose every part is "name (count)" and isn't the profession's own line.
local function parseRequires(lines, profession)
	local word = ITEM_REQ_SKILL and ITEM_REQ_SKILL:match("^(.-)%s*%%s") or "Requires"
	for _, line in ipairs(lines or {}) do
		local text = type(line) == "table" and line.leftText or line
		local rest = type(text) == "string" and (text:match("^" .. word .. "%s+(.+)$") or text:match("^Reagents:%s*(.+)$"))
		if rest then
			local list, okAll = {}, true
			for part in (rest .. ","):gmatch("%s*(.-)%s*,") do
				local name, n = part:match("^(.-)%s*%((%d+)%)$")
				if not name or name == "" or name == profession then okAll = false; break end
				list[#list + 1] = { name = name, count = tonumber(n) }
			end
			if okAll and #list > 0 then return list end
		end
	end
	return nil
end
T._parse = parseRequires

-- A crafted piece's reagents: { { id, name, count }... }, or nil until the
-- game has loaded its pattern (asked for: the next draw has them).
function T.Reagents(craftId)
	local r = T.Recipe(craftId)
	if not r then return nil end
	local db = BiSPathDB
	local kept = db and db.reagents and db.reagents[r.spell]
	if kept then return kept end
	if not r.pattern then return nil end
	local TT = C_TooltipInfo and C_TooltipInfo.GetItemByID
	local ok, data = pcall(TT or function() end, r.pattern)
	local parts = ok and type(data) == "table" and parseRequires(data.lines, r.profession)
	if not parts then
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, r.pattern) end
		return nil
	end
	local out = {}
	for _, p in ipairs(parts) do
		local id = idOf(p.name)
		if not id then return nil end -- a name we can't place: try again later
		out[#out + 1] = { id = id, name = p.name, count = p.count }
	end
	if db then
		db.reagents = db.reagents or {}
		db.reagents[r.spell] = out
	end
	return out
end

local function count(id)
	local Count = (C_Item and C_Item.GetItemCount) or GetItemCount
	local ok, c = pcall(Count or function() return 0 end, id, true)
	return (ok and type(c) == "number") and c or 0
end
local function auction(id, n)
	if n <= 0 then return 0 end
	local M = Polestar and Polestar.Materials
	local ok, price = false, nil
	if M and M.Price then ok, price = pcall(M.Price, id, n) end
	return (ok and type(price) == "number" and price > 0) and price or nil
end
T._auction = auction

-- The crafting plan for a set: its pieces with a crafted copy, and for the
-- ones you have neither copy of, the materials (with your counts and their
-- Auction House prices), the patterns and the all-in gold.
-- { pieces = { { drop, craft, have, recipe, reagents, gold } }, mats = { { id, need, have, buy, gold } },
--   patterns = { { id, vendor, vendorName, gold, note, have } }, gold, unpriced, unread, profession, skill, rank }
function T.Plan(set)
	if not (set and set.items) then return nil end
	local S = BP.Sets
	local plan = { pieces = {}, mats = {}, patterns = {}, gold = 0, unpriced = 0, unread = 0 }
	local need, order = {}, {}
	for _, id in ipairs(set.items) do
		local cid = T.CraftOf(id)
		if cid then
			local have = (S and S.Have and (S.Have(id) or S.Have(cid))) or false
			local piece = { drop = id, craft = cid, have = have, recipe = T.Recipe(cid), reagents = T.Reagents(cid) }
			plan.pieces[#plan.pieces + 1] = piece
			if piece.recipe and not plan.profession then
				plan.profession, plan.skill = piece.recipe.profession, piece.recipe.skill
			end
			if not have then
				if piece.reagents then
					for _, r in ipairs(piece.reagents) do
						if not need[r.id] then need[r.id] = 0; order[#order + 1] = r.id end
						need[r.id] = need[r.id] + r.count
					end
				else
					plan.unread = plan.unread + 1
				end
				local rc = piece.recipe
				if rc and rc.pattern then
					local p = { id = rc.pattern, vendor = rc.vendor, vendorName = rc.vendorName, have = count(rc.pattern) > 0 }
					if rc.price and BP.RecordedCost then
						local g, _, note = BP.RecordedCost(rc.price, rc.pattern)
						p.gold, p.note = g, note
					end
					plan.patterns[#plan.patterns + 1] = p
				end
			end
		end
	end
	if #plan.pieces == 0 then return nil end
	-- The essence first, then by how much is needed.
	table.sort(order, function(a, b)
		if (a == ESSENCE) ~= (b == ESSENCE) then return a == ESSENCE end
		if need[a] ~= need[b] then return need[a] > need[b] end
		return a < b
	end)
	for _, id in ipairs(order) do
		local have = count(id)
		local buy = math.max(0, need[id] - have)
		local gold = auction(id, buy)
		if buy > 0 and not gold then plan.unpriced = plan.unpriced + 1 end
		plan.mats[#plan.mats + 1] = { id = id, need = need[id], have = have, buy = buy, gold = gold }
		plan.gold = plan.gold + (gold or 0)
	end
	for _, p in ipairs(plan.patterns) do
		if not p.have then
			if p.gold then plan.gold = plan.gold + p.gold else plan.unpriced = plan.unpriced + 1 end
		end
	end
	-- Each piece's own share: its reagents still to buy, at the same prices.
	for _, piece in ipairs(plan.pieces) do
		if not piece.have and piece.reagents then
			local g = 0
			for _, r in ipairs(piece.reagents) do g = g + (auction(r.id, r.count) or 0) end
			piece.gold = g
		end
	end
	plan.rank = plan.profession and BP.SkillRank and BP.SkillRank(plan.profession) or 0
	T.waiting = plan.unread > 0
	return plan
end

-- The pattern's tooltip came: the Sets view draws again with its reagents.
local ev = CreateFrame("Frame")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:SetScript("OnEvent", function()
	local J = BP.Journal
	if T.waiting and J and J.state and J.state.kind == "sets" and J.Render and not T.soon and C_Timer and C_Timer.After then
		T.soon = true
		C_Timer.After(0.5, function() T.soon = false; pcall(J.Render, true) end)
	end
end)
