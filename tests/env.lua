-- Stand-ins for the WoW client, Polestar and Forever Leveling BiS, shared by
-- the tests. Fake data only: they check BiS Path's logic and wiring, not the
-- games' data. dofile("tests/env.lua") returns load(), which loads the add-on
-- in TOC order and returns its namespace's BP and the mock frames.

local root = (arg and arg[0] and arg[0]:match("^(.*)/tests/")) or "."

-- A frame/region that accepts any method.
-- Every texture path the add-on sets, and every |T inline icon in its text:
-- the smoke test checks each of BiS Path's own exists, and none is Polestar's.
TEXTURES_SEEN = {}
local function seeTextures(s)
	if type(s) ~= "string" then return end
	for path in s:gmatch("|T([^:|]+)") do TEXTURES_SEEN[path] = true end
end
local function mock(name)
	local o = { _name = name, _scripts = {}, _shown = true }
	return setmetatable(o, { __index = function(t, k)
		if type(k) ~= "string" or k:match("^[%l_]") then return nil end -- fields, not methods
		if k == "SetScript" then return function(self, ev, fn) self._scripts[ev] = fn end end
		if k == "GetScript" then return function(self, ev) return self._scripts[ev] end end
		if k == "GetStringWidth" or k == "GetWidth" then return function() return 80 end end
		if k == "GetHeight" or k == "GetStringHeight" then return function() return 14 end end
		if k == "IsShown" then return function(self) return self._shown end end
		if k == "Show" then return function(self) self._shown = true end end
		if k == "Hide" then return function(self) self._shown = false end end
		if k == "SetShown" then return function(self, v) self._shown = v and true or false end end
		if k == "GetText" then return function(self) return self._text or "" end end
		if k == "SetText" then return function(self, s) self._text = s; seeTextures(s) end end
		if k == "SetTexture" then return function(self, p) if type(p) == "string" then TEXTURES_SEEN[p] = true end end end
		if k == "AddLine" or k == "AddDoubleLine" then return function(_, a, b) seeTextures(a); seeTextures(b) end end
		if k == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
		if k == "GetLeft" then return function() return 1200 end end
		if k == "GetTop" then return function() return 700 end end
		if k == "GetVerticalScroll" then return function() return 0 end end
		if k == "SetAlpha" then return function(self, v) self._alpha = v end end
		if k == "GetAlpha" then return function(self) return self._alpha or 1 end end
		if k == "SetHeight" then return function(self, v) self._h = v end end
		if k == "GetEffectiveScale" then return function() return 1 end end
		if k:match("^Create") then return function() return mock(k) end end
		return function() return nil end
	end })
end

local frames = {}
function CreateFrame(kind, name) local f = mock(kind); frames[#frames + 1] = f; if name then _G[name] = f end return f end
UIParent = mock("UIParent")
UISpecialFrames = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) print("[chat] " .. m) end }
STANDARD_TEXT_FONT = "font"
GameTooltip = mock("GameTooltip")
SlashCmdList = {}
function tinsert(t, v) table.insert(t, v) end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strsplit(sep, s) local out = {} for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end return unpack(out) end
function geterrorhandler() return function(e) print("ERROR: " .. tostring(e)) end end
function UnitClass() return "Priest", "PRIEST" end
function UnitLevel() return 60 end
function UnitFactionGroup() return "Alliance" end
function IsEquippedItem(id) return id == 1001 end
C_Timer = { After = function(_, fn) fn() end }
function GetTime() return os.clock() end
time, date = os.time, os.date
function debugprofilestop() return os.clock() * 1000 end
function GetCursorPosition() return 100, 100 end
function IsModifiedClick() return false end
LOCALIZED_CLASS_NAMES_MALE = { PRIEST = "Priest" }
ITEM_QUALITY_COLORS = { [2] = { r = 0.1, g = 1, b = 0.1 }, [3] = { r = 0, g = 0.4, b = 1 }, [4] = { r = 0.6, g = 0.2, b = 1 } }
C_Item = {
	GetItemNameByID = function(id) return "Item" .. id end,
	GetItemQualityByID = function() return 3 end,
	GetItemIconByID = function() return 1 end,
	RequestLoadItemDataByID = function() end,
}

-- Polestar stand-in.
local items = {
	[1001] = { inv = 1, req = 48, class = 4, subclass = 1, stats = { int = 15, spi = 10, sp = 12 } }, -- quest head
	[1002] = { inv = 1, req = 58, class = 4, subclass = 1, stats = { int = 25, spi = 20, sp = 30 } }, -- raid head
	[1003] = { inv = 1, req = 45, class = 4, subclass = 2, stats = { agi = 30 } },                    -- leather: not for priests
	[1004] = { inv = 11, req = 50, class = 4, subclass = 0, stats = { int = 8, sp = 10 } },           -- ring, dungeon
	[1005] = { inv = 11, req = 50, class = 4, subclass = 0, stats = { int = 6, sp = 6 } },            -- ring, quest
	[1006] = { inv = 17, req = 50, class = 2, subclass = 10, stats = { int = 20, sp = 40, dps = 30 } }, -- staff, craft
	[1008] = { inv = 2, req = 45, class = 4, subclass = 0, stats = { int = 30, sp = 30 } },          -- neck, Horde vendor
	[1012] = { inv = 3, req = 58, class = 4, subclass = 1, stats = { int = 60, sp = 60 } },          -- shoulder, Alliance PvP rank 13
	[1011] = { inv = 1, req = 58, class = 4, subclass = 1, stats = { int = 60, sp = 60 } },          -- head, PvP rank gear from an "AH" Orgrimmar vendor
	[1017] = { inv = 7, req = 45, class = 4, subclass = 1, stats = { int = 40, sp = 40 } },          -- legs, Magram chain
	[1018] = { inv = 8, req = 45, ilvl = 50, class = 4, subclass = 1, stats = { int = 39, sp = 39 } }, -- feet, Gelkis chain
	[1020] = { inv = 8, req = 45, ilvl = 60, class = 4, subclass = 1, stats = { int = 38, sp = 39 } }, -- feet, 1% lower, higher item level
	[1019] = { inv = 3, req = 45, class = 4, subclass = 1, stats = { int = 20, sp = 20 } },          -- shoulder, curated
	[1014] = { inv = 6, req = 45, class = 4, subclass = 1, stats = { int = 99, sp = 99 } },          -- waist, chest luck
	[1015] = { inv = 8, req = 45, class = 4, subclass = 1, stats = { int = 99, sp = 99 } },          -- feet, chest, chance unknown
	[1016] = { inv = 16, req = 45, class = 4, subclass = 1, stats = { int = 99, sp = 99 } },         -- back, 0.3% world drop
	[1013] = { inv = 2, req = 40, class = 4, subclass = 0, stats = { int = 90, sp = 90 } },          -- neck, a Darkmoon Faire vendor's
	[1009] = { inv = 9, req = 50, class = 4, subclass = 1, stats = { int = 20, sp = 20 } },          -- wrist, Strat drop 12% (too slow alone)
	[1010] = { inv = 10, req = 50, class = 4, subclass = 1, stats = { int = 10, sp = 10 } },         -- hands, Strat quest
	[1007] = { inv = 26, req = 49, class = 2, subclass = 19, stats = { sp = 5, dps = 40 } },          -- wand, farming
	[1021] = { inv = 17, req = 58, class = 2, subclass = 10, stats = { int = 90, sp = 120, dps = 45 } }, -- staff, honor gear (no rank)
}
local codexItems = {
	[1001] = { sources = { { type = "quest", quest = 501 } } },
	[1002] = { sources = { { type = "drop", npc = 900, instance = "mc", chance = 15 } } },
	[1003] = { sources = { { type = "quest", quest = 502 } } },
	[1004] = { sources = { { type = "drop", npc = 901, instance = "strat", chance = 12 } } },
	[1005] = { sources = { { type = "quest", quest = 503 } } },
	[1006] = { sources = { { type = "craft", spell = 77, skillLine = 197 } } },
	[1007] = { sources = { { type = "drop", npc = 902, chance = 2 } } },
	[1008] = { sources = { { type = "vendor", npc = 903 } } },
	[1012] = { sources = { { type = "vendor", npc = 906, cost = 102553 }, { type = "pvp", rank = 13, npc = 906 } } },
	[1011] = { sources = { { type = "vendor", npc = 905, cost = 102553 }, { type = "pvp", rank = 13, npc = 905 } } },
	[1013] = { sources = { { type = "vendor", npc = 907, cost = 50000 } } },
	[1020] = { sources = { { type = "quest", quest = 510 } } },
	[1017] = { sources = { { type = "quest", quest = 505 } } },                     -- legs: a chain wanting the Magram
	[1018] = { sources = { { type = "quest", quest = 507 } } },                     -- feet: a chain wanting the Gelkis
	[1019] = { sources = { { type = "quest", quest = 509 } } },                     -- shoulder: a pick with Polestar's own guide
	[1014] = { sources = { { type = "object", object = 3714, chance = 0.05 } } },  -- a random "Solid Chest" roll
	[1015] = { sources = { { type = "object", object = 3715 } } },                 -- a chest with no known chance
	[1016] = { sources = { { type = "drop", npc = 902, chance = 0.3 } } },          -- a world-drop BoE
	[1009] = { sources = { { type = "drop", npc = 904, instance = "strat", chance = 12 } } },
	[1010] = { sources = { { type = "quest", quest = 504 } } },
	[1021] = { sources = { { type = "vendor", npc = 12782 } } },                    -- Captain O'Neal: honor and marks, no price
}
local instances = { mc = { key = "mc", kind = "raid", name = "Molten Core" }, strat = { key = "strat", kind = "dungeon", name = "Stratholme" } }
local npcs = { [900] = { instance = "mc" }, [901] = { instance = "strat" }, [902] = { level = 52, elite = true }, [903] = { faction = "H" }, [904] = { instance = "strat" }, [905] = { faction = "AH", spawns = { { map = 1454, x = 56, y = 37 } } }, [906] = { faction = "AH", spawns = { { map = 1453, x = 75, y = 66 } } }, [907] = { subName = "Darkmoon Faire Exotic Goods", spawns = { { map = 1429, x = 41, y = 70 } } }, [12782] = { faction = "A", spawns = { { map = 1453, x = 74, y = 67 } } } }
local quests = {
	[505] = { id = 505, title = "Magram reward", objectives = {} },
	[506] = { id = 506, title = "Brutal Politics", repFaction = 93, repStanding = 5, objectives = {} },
	[507] = { id = 507, title = "Gelkis reward", objectives = {} },
	[508] = { id = 508, title = "Valley of Bones", repFaction = 92, repStanding = 5, objectives = {} },
	[509] = { id = 509, title = "Curated quest", objectives = {} },
	[510] = { id = 510, title = "Plain feet quest", objectives = {} },
	[504] = { objectives = { { type = "kill", id = 904, count = 1 } } }, [501] = { objectives = { { type = "kill", id = 902, count = 5 } } }, [503] = { objectives = { { type = "kill", id = 901, count = 1 } } } }

Polestar = {
	Codex = {
		Load = function() return true end,
		Each = function(kind, fn) for id in pairs(codexItems) do fn(id, "x", 3, nil) end end,
		Item = function(id) return codexItems[id] end,
		Npc = function(id) return npcs[id] end,
		Instance = function(k) return instances[k] end,
		Quest = function(id) return quests[id] end,
		Faction = function(id) return ({ [92] = { id = 92, name = "Gelkis Clan Centaur" }, [93] = { id = 93, name = "Magram Clan Centaur" } })[id] end,
		Name = function(_, id) return ({ [1021] = "Premier Grand Marshal's Stave" })[id] or ("Item" .. id) end,
	},
	ItemDB = { Load = function() return true end, IsLoaded = function() return true end, Get = function(id) return items[id] end },
	Lookup = {
		Sources = function(kind, id)
			local rows = {}
			for _, s in ipairs(codexItems[id].sources) do
				local effort = ({ object = 240, pvp = 3600 * 40, vendor = 60, quest = 1200, drop = s.instance == "mc" and 7200 * 6 or (s.instance and 2400 * 8 or 3600 * 3), craft = 1800 })[s.type]
				rows[#rows + 1] = { type = s.type, src = s, available = true, effort = effort, label = "Src" .. id, zone = "Somewhere", chance = s.chance, instance = s.instance, map = 1453, x = 40, y = 60 }
			end
			return rows
		end,
		ChainProgress = function(q) return { quests = { { id = 1, title = "First", state = "done" }, { id = q, title = "Reward quest", state = "open" } }, step = 2, total = 2 } end,
		QuestEnd = function() return { name = "Giver", spawn = { map = 1453, x = 50, y = 50 } } end,
		QuestChain = function(q)
			if q == 505 then return { quests[506], quests[505] } end
			if q == 507 then return { quests[508], quests[507] } end
			if q == 503 then return { { id = 599, objectives = { { type = "item", id = 2099, count = 426 } } }, quests[503] } end
			return { quests[q] or { id = q } }
		end,
		KillSeconds = function() return 40 end,
		CuratedGuide = function(kind, id) if kind == "item" and id == 1019 then return "forever/class/curated" end end,
		PlayerInfo = function() return { code = "A", race = "NightElf", class = "PRIEST", level = 50 } end,
		RegisterPlanner = function(kind, fn) Polestar._planner = fn end,
		Guide = function(kind, id)
			local d = Polestar.Lookup.BuildGuide(kind, id)
			Polestar.RegisterGuide(d)
			print("OpenTab " .. d.id .. " (new tab, active tab kept)")
			return d.id
		end,
		BuildGuide = function(kind, id, row)
			if kind == "bispath" then local d = Polestar._planner(id); d.id = "lookup/bispath/1"; return d end
			local goals = { { t = "accept", quest = 1 }, { t = "collect", item = 2001, itemName = "Raw Winter Squid", count = 10 }, { t = "collect", item = id, rewardOf = 1 } }
			if id == 1006 then goals = { { t = "train", skill = "Tailoring", rank = "Artisan" }, { t = "skill", skill = "Tailoring", level = 225 }, { t = "craft", item = id, spell = 77, count = 1 } } end
			if id == 1007 then goals = { { t = "rep", faction = 529, factionName = "Argent Dawn", standing = 5 }, { t = "buy", item = id, count = 1 } } end
			return { steps = { { title = "Get " .. id, goals = goals } } }
		end,
	},
	Materials = { Price = function(item, n) return item == 2001 and 150 * n or nil end, Have = function(item) return item == 2001 and 4 or 0 end },
	Guides = {
		List = function() return { { id = "tailoring" }, { id = "centaurs" }, { id = "forever/class/curated" } } end,
		Get = function(id)
			if id == "centaurs" then return { category = "Reputation", title = "Gelkis and Magram Centaur Reputation", keywords = "Gelkis Clan Centaur, Magram Clan Centaur",
				steps = { { title = "Pick your clan", goals = { { t = "accept", quest = 93224, map = 1443, x = 66.6, y = 10.9 } } },
					{ title = "Buying Friendship", when = { { k = "onquest", q = { 93226 } } }, goals = { { t = "turnin", quest = 93226 } } } } } end
			if id == "forever/class/curated" then return { category = "Class", title = "Curated guide", steps = { { title = "Curated step", goals = { { t = "accept", quest = 509 }, { t = "turnin", quest = 509 } } } } } end
			return { kind = "profession", steps = { { goals = { { t = "craft", spell = 77, item = 1006, reagents = { { item = 2002, itemName = "Runecloth", count = 6 } } } } } } }
		end,
		ReadSteps = function(def) return def.steps end,
	},
	Compat = { GetFactionStanding = function() return 4 end },
	RegisterGuide = function(g) print("RegisterGuide " .. g.id .. " steps=" .. #g.steps) return true end,
	Nav = { API = {
		Navigate = function(owner, map, x, y, title) print("Navigate", owner, map, x, y, title) return true end,
		Estimate = function(m1, x1, y1, m2, x2, y2) if m1 ~= m2 then return 1000 end return math.abs(x1 - x2) + math.abs(y1 - y2) end,
	} },
	PlayerPoint = function() return { map = 1453, x = 1, y = 1 } end,
	Engine = { SetGuide = function(id) error("SetGuide would replace the active tab") end },
	Theme = nil, -- exercise the fallbacks
}

-- Forever Leveling BiS stand-in.
ForeverLevelingBiS_API = {
	version = 5,
	GetSpec = function() return "holy", "twohand", "PRIEST" end,
	GetWeights = function() return { int = 0.7, spi = 0.65, splpwr = 1, splheal = 1, critPct = 5, rangedDps = 0.5 } end,
	ScoreItem = function(id, off, line)
		local r = items[id]; local s = 0
		for k, v in pairs(r.stats) do s = s + v end
		if line == 2 then s = s + (r.stats.sp or 0) end -- shadow likes spell power more
		return s, false
	end,
	GetGain = function(id, line) if id == 1005 then return -1 end return line == 2 and 1.5 or 3.5 end,
	GetSpecLines = function() return { { spec = "holy", setup = "twohand" }, { spec = "shadow", setup = "twohand" } } end,
}
ForeverLevelingBiSChar = { key = "Me" }
ForeverLevelingBiSDB = { chars = { Me = { wish = { { 1005 } }, blacklist = { item = {} } } } }


local ENV = {}
function ENV.load()
	local ns = {}
	for _, f in ipairs({ "Core.lua", "Pace.lua", "RepGates.lua", "Forever.lua", "Optimizer.lua", "Route.lua", "Checklist.lua", "Zone.lua", "Moments.lua", "Events.lua", "Journal.lua", "Quests.lua", "Sets.lua", "Enchants.lua", "Journey.lua", "Export.lua", "RaidLoot.lua", "Bis.lua", "Alts.lua", "AuctionUpgrades.lua", "UI.lua", "Tracker.lua" }) do
		local chunk = assert(loadfile(root .. "/" .. f))
		chunk("BiSPath", ns)
	end
	-- The stand-in items have small ids: not Classic's leftovers here.
	ns.BP.Forever.CLASSIC_MAX = 0
	for _, f in ipairs(frames) do
		local h = f._scripts.OnEvent
		if h then h(f, "ADDON_LOADED", "BiSPath"); h(f, "PLAYER_LOGIN") end
	end
	return ns.BP, frames
end
function ENV.drive(BP)
	BP.RunOptimize()
	for _ = 1, 10000 do
		local busy = false
		for _, f in ipairs(frames) do
			local u = f._scripts.OnUpdate
			if u then busy = true; u(f, 0.016) end
		end
		if not busy then break end
	end
	return BP.LastPlan
end
ENV.items, ENV.codexItems = items, codexItems
return ENV
