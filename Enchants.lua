local _, ns = ...
local BP = ns.BP

-- Enchants: what each worn piece has, and the best one for you to put on it.
--
-- The candidates are Forever's enchant scrolls ("Enchant Chest - Greater
-- Stats", items an enchanter makes and the Auction House sells), found by
-- name in Polestar's item catalogue. Each is scored by Forever Leveling
-- BiS's API (GetEnchantScore, through the spell the scroll casts): BiS Path
-- keeps no enchant data of its own. The price is the scroll's last seen
-- Auction House price (Polestar's Materials).
local E = {}
BP.Enchants = E

-- The word after "Enchant" in a scroll's name -> the slot it goes on.
E.SLOT_WORD = {
	["Boots"] = "feet", ["Chest"] = "chest", ["Bracer"] = "wrist", ["Cloak"] = "back",
	["Gloves"] = "hands", ["Shield"] = "shield", ["Weapon"] = "weapon", ["2H Weapon"] = "2h",
}
-- Slots an enchant can go on, with their inventory slot.
E.SLOTS = { { key = "back", inv = 15 }, { key = "chest", inv = 5 }, { key = "wrist", inv = 9 },
	{ key = "hands", inv = 10 }, { key = "feet", inv = 8 }, { key = "mainhand", inv = 16 }, { key = "offhand", inv = 17 } }
local INV = {}
for _, s in ipairs(E.SLOTS) do INV[s.key] = s.inv end
E.INV = INV

local catalog -- { { id, name, kind } }, read once
local scoreCache = {} -- "id:offhand" -> score | false

function E.Reset() catalog = nil; scoreCache = {} end

-- Every enchant scroll Polestar knows.
function E.Catalog()
	if catalog then return catalog end
	local C = Polestar and Polestar.Codex
	if not (C and C.Each) then return {} end
	local out = {}
	pcall(C.Each, "item", function(id, name)
		if type(name) == "string" and name:sub(1, 8) == "Enchant " then
			local word, what = name:match("^Enchant (.-) %- (.+)$")
			local kind = word and E.SLOT_WORD[word]
			if kind then out[#out + 1] = { id = tonumber(id), name = name, what = what, kind = kind } end
		end
	end)
	table.sort(out, function(a, b) return a.id < b.id end)
	catalog = out
	return out
end

local function itemSpell(id)
	local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
	if not f then return nil end
	local ok, _, spellId = pcall(f, id)
	return ok and spellId or nil
end

local function reqLevel(id)
	local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if not f then return 0 end
	local ok, name, _, _, _, req = pcall(f, id)
	if not (ok and name) then
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		return nil -- not loaded yet
	end
	return req or 0
end

-- The score FLBiS gives the scroll `id` for your spec, or nil.
function E.Score(id, offHand, spec, level, setup)
	local key = id .. ":" .. (offHand and 1 or 0) .. ":" .. tostring(spec) .. ":" .. tostring(level) .. ":" .. tostring(setup)
	local c = scoreCache[key]
	if c ~= nil then return c or nil end
	local FLB = BP.FLB and BP.FLB()
	if not (FLB and FLB.GetEnchantScore) then return nil end
	local spell = itemSpell(id)
	if not spell then return nil end -- (not loaded yet: asked again next time)
	local _, classFile = UnitClass("player")
	local ok, s = pcall(FLB.GetEnchantScore, classFile, spec, level, setup, spell, offHand)
	s = ok and type(s) == "number" and s > 0 and s or nil
	scoreCache[key] = s or false
	return s
end

-- What kind of thing is in a weapon slot: "2h", "1h", "shield" or nil.
local function handKind(link)
	if not link then return nil end
	local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	if not f then return nil end
	local ok, _, _, _, equipLoc = pcall(f, link)
	if not ok then return nil end
	if equipLoc == "INVTYPE_2HWEAPON" then return "2h" end
	if equipLoc == "INVTYPE_SHIELD" then return "shield" end
	if equipLoc == "INVTYPE_WEAPON" or equipLoc == "INVTYPE_WEAPONMAINHAND" or equipLoc == "INVTYPE_WEAPONOFFHAND" then return "1h" end
	return nil -- a held-in-off-hand item, a ranged weapon: no enchant
end

-- Which scroll kinds fit slot `key` holding `link`.
local function fits(kind, key, link)
	if key == "mainhand" then
		local h = handKind(link)
		if kind == "weapon" then return h == "1h" or h == "2h" end
		if kind == "2h" then return h == "2h" end
		return false
	elseif key == "offhand" then
		local h = handKind(link)
		if kind == "shield" then return h == "shield" end
		if kind == "weapon" then return h == "1h" end
		return false
	end
	return kind == key
end

-- The enchant on an item link: its id (0: none).
function E.EnchantId(link)
	local e = type(link) == "string" and link:match("item:%-?%d+:(%-?%d*)") or nil
	return tonumber(e) or 0
end

-- The enchant's words on your worn item in slot `inv` (the tooltip's green
-- line), when the game says them.
local function enchantText(inv)
	local T = C_TooltipInfo
	if not (T and T.GetInventoryItem) then return nil end
	local ok, data = pcall(T.GetInventoryItem, "player", inv)
	if not (ok and data and data.lines) then return nil end
	for _, l in ipairs(data.lines) do
		local t = l.leftText
		local c = l.leftColor
		-- The enchant: green, and not an Equip:/Use: or set line.
		if t and c and c.g and c.g > 0.9 and (c.r or 1) < 0.2 and not t:find("^Equip:") and not t:find("^Use:")
			and not t:find("^%(") and not t:find("^Set:") then
			return t
		end
	end
	return nil
end

-- Slot `key`: { inv, link, item, enchanted, text, best = { id, name, what, score, price } | nil,
-- options = n }; best is the highest-scoring scroll you can use.
function E.ForSlot(key, opts)
	opts = opts or {}
	local inv = INV[key]
	if not inv then return nil end
	local link = GetInventoryItemLink and GetInventoryItemLink("player", inv) or nil
	local out = { key = key, inv = inv, link = link, item = link and tonumber(link:match("item:(%d+)")) or nil }
	out.enchanted = E.EnchantId(link) > 0
	if out.enchanted then out.text = enchantText(inv) end
	local level = opts.level or (UnitLevel and UnitLevel("player")) or 60
	local spec, setup = opts.spec, opts.setup
	local best, n = nil, 0
	for _, c in ipairs(E.Catalog()) do
		if fits(c.kind, key, link) then
			local req = reqLevel(c.id)
			if req and req <= level then
				local s = E.Score(c.id, key == "offhand", spec, level, setup)
				if s then
					n = n + 1
					if not best or s > best.score then best = { id = c.id, name = c.name, what = c.what, score = s } end
				end
			end
		end
	end
	if best then
		local M = Polestar and Polestar.Materials
		if M and M.Price then
			local ok, p = pcall(M.Price, best.id, 1)
			best.price = ok and type(p) == "number" and p > 0 and p or nil
		end
	end
	out.best, out.options = best, n
	-- Something to do: an item there, no enchant on it, and one to put on.
	out.missing = out.item ~= nil and not out.enchanted and best ~= nil
	return out
end

-- Every slot, for the plan's spec (or your active one).
function E.All(plan)
	local opts = { spec = plan and plan.spec or (BP.ActiveSpec and BP.ActiveSpec()) or nil, setup = plan and plan.setup or nil }
	local out = {}
	for _, s in ipairs(E.SLOTS) do
		local v = E.ForSlot(s.key, opts)
		if v then out[s.key] = v end
	end
	return out
end

-- The enchants worth getting now: slots where you wear what you'll keep (the
-- plan's pick, or nothing in your plan beats it) and the item has none.
-- -> { { key, label, slot = ForSlot's }, ... }, gold (copper) known
function E.ToGet(plan)
	local list, gold = {}, 0
	if not plan then return list, gold end
	local keep = {}
	for _, en in ipairs(plan.slots or {}) do
		local key = type(en.slot) == "table" and en.slot.key or en.slot
		if key and (en.have or en.keep or not en.pick) then keep[key] = true end
	end
	local all = E.All(plan)
	for _, s in ipairs(E.SLOTS) do
		local v = all[s.key]
		-- (A one-hander's off hand has no plan slot of its own: kept with the main hand.)
		local kept = keep[s.key] or (s.key == "offhand" and keep.mainhand)
		if v and v.missing and kept then
			list[#list + 1] = { key = s.key, slot = v }
			gold = gold + (v.best.price or 0)
		end
	end
	return list, gold
end

-- Scores read before the scrolls' data loaded come out right once it has.
local f = CreateFrame("Frame")
f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
local pending = false
f:SetScript("OnEvent", function(_, event)
	if event == "GET_ITEM_INFO_RECEIVED" then
		scoreCache = {}
	end
	if pending or not (C_Timer and C_Timer.After) then return end
	pending = true
	C_Timer.After(0.5, function()
		pending = false
		if BP.BisView and BP.BisView.Render then BP.BisView.Render() end
	end)
end)
