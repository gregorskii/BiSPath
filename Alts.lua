-- BiS Path: your other characters' bags. Each character's unbound gear (in
-- its bags, and its bank when you open it) is written down at login and as it
-- changes; on another character of the same realm and faction, any of it that
-- is an upgrade there is listed (the tracker, and a line in chat at login):
-- a pick that is one letter in the mail away.
--
-- Kept in the account's saved variables (BiSPathDB.chars), on this computer.
local _, ns = ...
local BP = ns.BP

local A = {}
BP.Alts = A

local function me()
	local name = UnitName and UnitName("player") or "?"
	local realm = (GetRealmName and GetRealmName()) or ""
	return realm .. "-" .. name, name, realm
end

local function store()
	local db = BP.Account()
	db.chars = db.chars or {}
	return db.chars
end

-- Gear in one container that isn't bound to this character: id -> count.
local function scanBags(bags, into)
	local Ctr = C_Container
	local numSlots = (Ctr and Ctr.GetContainerNumSlots) or GetContainerNumSlots
	local info = Ctr and Ctr.GetContainerItemInfo
	local IDB = Polestar and Polestar.ItemDB
	if not (numSlots and info and IDB and IDB.Get) then return into end
	for _, bag in ipairs(bags) do
		for slot = 1, numSlots(bag) or 0 do
			local i = info(bag, slot)
			if type(i) == "table" and i.itemID and not i.isBound then
				local it = IDB.Get(i.itemID)
				if it and BP.INV_GROUP[it.inv] then into[i.itemID] = (into[i.itemID] or 0) + (i.stackCount or 1) end
			end
		end
	end
	return into
end

-- Write down what this character holds. withBank: the bank is open.
function A.Record(withBank)
	local key, name, realm = me()
	local all = store()
	local c = all[key] or {}
	all[key] = c
	local _, classFile = UnitClass("player")
	c.name, c.realm, c.class, c.level = name, realm, classFile, UnitLevel("player")
	c.faction = UnitFactionGroup and UnitFactionGroup("player") or nil
	c.at = time and time() or nil
	c.bags = scanBags({ 0, 1, 2, 3, 4 }, {})
	if withBank then c.bank = scanBags({ -1, 5, 6, 7, 8, 9, 10 }, {}) end
	return c
end

-- Upgrades your other characters (same realm and faction) hold for you, best
-- first: { item, pct, points, slot, owner, class, where = "bags" | "bank",
-- atLevel, lasts }.
local cache
function A.Upgrades()
	if BP.Settings().altItems == false then return {} end
	if cache then return cache end
	local key, _, realm = me()
	local faction = UnitFactionGroup and UnitFactionGroup("player")
	local out, seen = {}, {}
	local picks = BP.Moments and BP.Moments.PlanPicks() or {}
	for k, c in pairs(store()) do
		if k ~= key and c.realm == realm and c.faction == faction then
			for _, where in ipairs({ "bags", "bank" }) do
				for id in pairs(c[where] or {}) do
					local mine = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, true)) or (GetItemCount and GetItemCount(id, true)) or 0
					if not seen[id] and mine == 0 and not (IsEquippedItem and IsEquippedItem(id)) then
						local r = BP.Moments and BP.Moments.Judge(id, 5)
						if r then
							seen[id] = true
							r.owner, r.class, r.where, r.planned = c.name, c.class, where, picks[id] and true or nil
							out[#out + 1] = r
						end
					end
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if (a.planned or false) ~= (b.planned or false) then return a.planned or false end
		if (a.atLevel or 0) ~= (b.atLevel or 0) then return (a.atLevel or 0) < (b.atLevel or 0) end
		return (a.pct or 1e9) > (b.pct or 1e9)
	end)
	cache = out
	return out
end
function A.Clear() cache = nil end

-- At login: one line in chat when someone else holds an upgrade for you.
local function announce()
	if BP.Settings().discoverChat == false then return end
	local ups = A.Upgrades()
	if #ups == 0 then return end
	local bits = {}
	for i, r in ipairs(ups) do
		if i > 3 then break end
		local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(r.item)) or ("item " .. r.item)
		bits[#bits + 1] = name .. " " .. BP.GainText({ gainPct = r.pct, newSlot = r.pct == nil, value = r.points }) .. " "
			.. r.slot .. (r.atLevel and (" at " .. r.atLevel) or "") .. " (" .. r.owner .. "'s " .. r.where .. ")"
	end
	BP.Print("Your other characters hold " .. #ups .. (#ups == 1 and " upgrade" or " upgrades") .. " for you: "
		.. table.concat(bits, "; ") .. ". Mail " .. (#ups == 1 and "it" or "them") .. " over.")
end
A.Announce = announce

local pending = false
local function later(withBank)
	if withBank then pcall(A.Record, true); return end
	if pending then return end
	pending = true
	local function go() pending = false; pcall(A.Record, false) end
	if C_Timer and C_Timer.After then C_Timer.After(2, go) else go() end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED" }) do
	pcall(ev.RegisterEvent, ev, e)
end
local bankOpen = false
ev:SetScript("OnEvent", function(_, event)
	A.Clear()
	if event == "BANKFRAME_OPENED" then bankOpen = true; later(true)
	elseif event == "PLAYERBANKSLOTS_CHANGED" then later(true)
	elseif event == "BAG_UPDATE_DELAYED" then later(bankOpen)
	end
end)
local closeEv = CreateFrame("Frame")
pcall(closeEv.RegisterEvent, closeEv, "BANKFRAME_CLOSED")
closeEv:SetScript("OnEvent", function() bankOpen = false end)

BP.On("PLAN", function() A.Clear() end)
BP.On("LOGIN", function()
	pcall(A.Record, false)
	if C_Timer and C_Timer.After then C_Timer.After(12, function() A.Clear(); pcall(announce) end) end
end)
