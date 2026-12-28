-- BiS Path core: saved settings, the bridges to Forever Leveling BiS (its
-- public API and the player's own wish lists and blacklist) and to Polestar
-- (its Codex, ItemDB, Lookup and Theme), and the slot tables.
--
-- Nothing of either addon is copied: item scores come from
-- ForeverLevelingBiS_API at run time, item facts and sources from Polestar's
-- data addons at run time.

local ADDON, ns = ...
local BP = {}
ns.BP = BP
BiSPath = BP

local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
BP.VERSION = meta and meta(ADDON, "Version") or "dev"
if BP.VERSION:find("@", 1, true) then BP.VERSION = "dev" end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------

local DEFAULTS = {
	effort = "medium",              -- low | medium | high
	target = nil,                   -- nil = the character's level
	minPct = 80,                    -- flag picks below this share of the slot's best
	content = { quests = true, dungeons = true, raids = false, farming = true, crafting = true, vendors = true, pvp = false, faire = false, auction = false, grinds = false },
	minUpgrade = 5,                 -- skip picks under this % better than what you wear (0 = any): Medium's
	order = "value",                -- value (gain per hour) | fastest | impact (biggest gain)
	preferIlvl = false,             -- among picks within 2% of the best score, the higher item level
	goldBudget = nil,               -- gold to spend on the plan, in gold: nil = any, 0 = none (only free sources)
	useWishLists = true,
	specMode = "main",              -- main | line:N (one FLBiS spec line) | both (Hybrid: every line)
	weaponSetup = nil,              -- nil = FLBiS's Weapons box; else twohand | held | dualwield | shield
	session = nil,                  -- hours to spend this session; nil = no limit
}

local function copyDefaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			copyDefaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

function BP.Settings()
	-- A look-up's run sees its own values over yours (BP.Optimize's opts.settings).
	if BP._settingsOver then return BP._settingsOver end
	BiSPathChar = BiSPathChar or {}
	copyDefaults(BiSPathChar, DEFAULTS)
	BiSPathChar.pins = BiSPathChar.pins or {}   -- slotKey -> itemId
	BiSPathChar.skips = BiSPathChar.skips or {} -- itemId -> true
	BiSPathChar.slotEffort = BiSPathChar.slotEffort or {} -- slotKey -> low | medium | high (BP.SetSlotEffort)
	BiSPathChar.chase = BiSPathChar.chase or {} -- slotKey -> true: an upgrade at any effort (BP.SetChase)
	return BiSPathChar
end

-- A value the client lets add-on code read, or nil. Some of the client's
-- answers (a unit's AFK flag, combat, GUIDs in instances) can come back
-- "secret": testing or comparing one raises an error and taints BiS Path.
function BP.Known(v)
	if issecretvalue and issecretvalue(v) then return nil end
	return v
end

-- The game's side-by-side "currently equipped" tooltips beside an item
-- tooltip BiS Path shows (the game adds them only with Shift held, or its
-- "always compare" option, to tooltips it opens itself).
function BP.Compare(tt)
	if GameTooltip_ShowCompareItem and tt then pcall(GameTooltip_ShowCompareItem, tt) end
end

function BP.Account()
	BiSPathDB = BiSPathDB or {}
	BiSPathDB.window = BiSPathDB.window or {}
	return BiSPathDB
end

BP.EFFORT_HOURS = { low = 1.5, medium = 5, high = math.huge }
BP.EFFORTS = { "low", "medium", "high" }
BP.EFFORT_LABEL = { low = "Low", medium = "Medium", high = "High" }
BP.CONTENT = {
	{ key = "quests", label = "Quests" },
	{ key = "dungeons", label = "Dungeons" },
	{ key = "raids", label = "Raids" },
	{ key = "farming", label = "Farming" },
	{ key = "crafting", label = "Crafting" },
	{ key = "vendors", label = "Vendors" },
	{ key = "pvp", label = "PvP" },
	{ key = "faire", label = "Faire" },
	{ key = "auction", label = "Auction" },
	-- Not a source: gear behind a long reputation grind (Revered and up, or
	-- over 10 hours to earn), left out at any effort while off.
	{ key = "grinds", label = "Rep grinds", tip = "Gear behind Revered or Exalted, or more than 10 hours of reputation to earn. Off: left out at any effort (rep is slower than a drop)." },
}

-- Is the Darkmoon Faire in town this week? From the game's calendar when the
-- client has one (true / false), else nil: not known.
function BP.FaireActive()
	local Cal = C_Calendar
	if not (Cal and Cal.GetNumDayEvents and Cal.GetDayEvent and C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime) then return nil end
	local ok, result = pcall(function()
		if Cal.OpenCalendar and not BP._calendarOpened then Cal.OpenCalendar(); BP._calendarOpened = true end
		local now = C_DateAndTime.GetCurrentCalendarTime()
		for i = 1, Cal.GetNumDayEvents(0, now.monthDay) do
			local ev = Cal.GetDayEvent(0, now.monthDay, i)
			if ev and type(ev.title) == "string" and ev.title:lower():find("darkmoon", 1, true) then return true end
		end
		return false
	end)
	if ok then return result end
	return nil
end

-- The character's current PvP rank: number (1 Private/Scout .. 14, 0 for
-- none), its name, and the share of the way to the next rank (0..1).
function BP.PvPRank()
	local id = UnitPVPRank and UnitPVPRank("player") or 0
	if not id or id < 5 then return 0, nil, 0 end
	local name = GetPVPRankInfo and GetPVPRankInfo(id) or nil
	local progress = GetPVPRankProgress and GetPVPRankProgress() or 0
	return id - 4, name, progress or 0
end

-- Forever's PvP ranks work like a reputation: fixed rank points, the same for
-- everyone (not the old weekly standings against the rest of the server, so
-- rank 14 isn't one player a server), and never spent. Rank points for each
-- rank, counted from none (Forever, Oct 2026: ForeverChanges, Warcraft Tavern).
local RANK_POINTS = { [0] = 0, 750, 1650, 2700, 3900, 5250, 6750, 8400, 10200, 12150, 14250, 16600, 19100, 21750, 24750 }
BP.PVP_RANK_POINTS = RANK_POINTS
-- The season's weekly ceiling: the week each rank first opens (rank 3 in
-- week 1, rank 14 from week 10).
local RANK_WEEK = { 1, 1, 1, 2, 2, 3, 4, 5, 6, 7, 7, 8, 9, 10 }
BP.PVP_RANK_WEEK = RANK_WEEK
-- Rank points an hour, rough: a battleground win gives 100 and a loss 25 (one
-- guide's figures; Blizzard hasn't published them), about three games an
-- hour, half of them won. Change it here when real numbers come out.
BP.RANK_POINTS_PER_HOUR = 180

-- Your rank points: those of your rank, and your share of the way to the next.
function BP.PvPPoints()
	local mine, _, progress = BP.PvPRank()
	if mine >= 14 then return RANK_POINTS[14] end
	local p = math.max(0, math.min(1, progress or 0))
	return RANK_POINTS[mine] + (RANK_POINTS[mine + 1] - RANK_POINTS[mine]) * p
end

-- What rank `need` still takes, like a reputation gate: nil when you have it,
-- else { rank, have, value, target, points, seconds, week }.
function BP.PvPNeed(need)
	need = math.min(need or 0, 14)
	local mine = BP.PvPRank()
	if need <= 0 or mine >= need then return nil end
	local value = BP.PvPPoints()
	local points = RANK_POINTS[need] - value
	return { rank = need, have = mine, value = value, target = RANK_POINTS[need], points = points,
		seconds = math.floor(points / BP.RANK_POINTS_PER_HOUR * 3600 + 0.5), week = RANK_WEEK[need] }
end

-- Seconds from where you stand to rank `need` (the trip to the vendor when
-- you have it).
function BP.PvPSeconds(need)
	local n = BP.PvPNeed(need)
	return n and n.seconds or 300
end

-- The target: a preset (BP.TARGETS) or a level of your own (the - and + buttons).
--   now      My level: exact FLBiS scores
--   next5    +5 levels: gear you grow into soon
--   prebis   Pre-raid 60: level 60 from everything but raids
--   bis      Raid BiS 60: level 60 with raids (their drops timed in weeks)
--   custom   s.target
BP.TARGETS = {
	{ key = "now", label = "My level", tip = "The best gear for the level you are now. Scored exactly by Forever Leveling BiS." },
	{ key = "next5", label = "+5 levels", tip = "Gear you'll grow into over the next five levels: worth getting now and wearing for longer. Scored with Forever Leveling BiS's weights for that level." },
	{ key = "prebis", label = "Pre-raid 60", tip = "The best you can get at 60 before raiding: quests, dungeons, crafting, vendors and the rest, raids off." },
	{ key = "bis", label = "Raid BiS 60", tip = "Best in slot at 60, raids included, at High effort. Raids lock for the week, so their drops are timed in weeks, not hours." },
}

function BP.TargetMode()
	local s = BP.Settings()
	if s.targetMode then return s.targetMode end
	-- (before presets: a target of 60 was Pre-BiS 60, none was Now)
	if s.target == 60 then return "prebis" end
	if s.target then return "custom" end
	return "now"
end

-- The level from which My level and +5 levels plan for 60, or nil (off).
function BP.SixtyFrom()
	local v = BP.Settings().sixtyFrom
	if v == false then return nil end
	return tonumber(v) or 57
end

function BP.TargetLevel()
	local s = BP.Settings()
	local mine = UnitLevel("player") or 60
	local mode = BP.TargetMode()
	-- Near 60, gear capped below it is soon replaced: My level and +5 levels
	-- plan for 60 from the level you chose (Settings: Plan for level 60 from).
	local from = BP.SixtyFrom()
	if (mode == "now" or mode == "next5") and from and mine >= from then return 60 end
	if mode == "now" then return mine end
	if mode == "next5" then return math.min(60, mine + 5) end
	if mode == "prebis" or mode == "bis" then return 60 end
	return s.target or mine
end

-- Choose a preset: Pre-raid turns raids off, Raid BiS turns them on at High.
function BP.SetTarget(mode)
	local s = BP.Settings()
	s.targetMode = mode
	s.target = nil
	s.content = s.content or {}
	if mode == "prebis" then s.content.raids = false
	elseif mode == "bis" then s.content.raids = true; s.effort = "high" end
end

-- A level of your own (the - and + buttons).
function BP.SetTargetLevel(level)
	local s = BP.Settings()
	s.targetMode = "custom"
	s.target = math.max(1, math.min(60, level))
end

---------------------------------------------------------------------------
-- Slots
---------------------------------------------------------------------------

BP.SLOTS = {
	{ key = "head", label = "Head", inv = 1 },
	{ key = "neck", label = "Neck", inv = 2 },
	{ key = "shoulder", label = "Shoulder", inv = 3 },
	{ key = "back", label = "Back", inv = 15 },
	{ key = "chest", label = "Chest", inv = 5 },
	{ key = "wrist", label = "Wrist", inv = 9 },
	{ key = "hands", label = "Hands", inv = 10 },
	{ key = "waist", label = "Waist", inv = 6 },
	{ key = "legs", label = "Legs", inv = 7 },
	{ key = "feet", label = "Feet", inv = 8 },
	{ key = "finger1", label = "Ring", inv = 11, group = "finger" },
	{ key = "finger2", label = "Ring", inv = 12, group = "finger" },
	{ key = "trinket1", label = "Trinket", inv = 13, group = "trinket" },
	{ key = "trinket2", label = "Trinket", inv = 14, group = "trinket" },
	{ key = "mainhand", label = "Main hand", inv = 16 },
	{ key = "offhand", label = "Off hand", inv = 17 },
	{ key = "ranged", label = "Ranged", inv = 18 }, -- or the relic, for paladins, druids and shamans
}

-- Item inventory type -> scan group.
BP.INV_GROUP = {
	[1] = "head", [2] = "neck", [3] = "shoulder", [16] = "back", [5] = "chest", [20] = "chest",
	[9] = "wrist", [10] = "hands", [6] = "waist", [7] = "legs", [8] = "feet",
	[11] = "finger", [12] = "trinket",
	[17] = "w2h", [13] = "w1h", [21] = "wmh", [22] = "woh", [14] = "shield", [23] = "held",
	[15] = "ranged", [26] = "ranged", [25] = "ranged", [28] = "ranged",
}

-- Which scan groups fill the weapon slots, by Forever Leveling BiS's weapon setup.
BP.SETUP_GROUPS = {
	twohand = { mainhand = { "w2h" } },
	-- "wmh": main-hand-only one-handers, never in the off hand.
	dualwield = { mainhand = { "w1h", "wmh" }, offhand = { "w1h", "woh" } },
	shield = { mainhand = { "w1h", "wmh" }, offhand = { "shield" } },
	held = { mainhand = { "w1h", "wmh" }, offhand = { "held" } },
	onehand = { mainhand = { "w1h", "wmh" } },
}

-- Your own weapon setup over FLBiS's (the plan's Weapons pills): nil
-- follows FLBiS's Weapons box. Each spec's setups as FLBiS's API lists them
-- (its default first); a choice the spec can't use falls back to FLBiS's.
BP.SETUP_LABEL = { twohand = "Two-hand", held = "1H + off-hand", dualwield = "Dual wield", shield = "1H + shield", onehand = "One-hand" }
local CASTER = { twohand = true, held = true }
local SPEC_SETUPS = {
	WARRIOR = { arms = { twohand = true, dualwield = true }, fury = { dualwield = true, twohand = true }, protection = { shield = true } },
	PALADIN = { holy = { held = true, twohand = true }, protection = { shield = true }, retribution = { twohand = true } },
	HUNTER = { ["*"] = { twohand = true, dualwield = true } },
	ROGUE = { ["*"] = { dualwield = true } },
	SHAMAN = { elemental = { held = true, twohand = true }, restoration = { held = true, twohand = true }, enhancement = { twohand = true, shield = true } },
	PRIEST = { ["*"] = CASTER }, MAGE = { ["*"] = CASTER }, WARLOCK = { ["*"] = CASTER }, DRUID = { ["*"] = CASTER },
}
-- The order the pills offer them.
local SETUP_ORDER = { "twohand", "held", "dualwield", "shield" }

local function specSetups(classFile, spec)
	local c = SPEC_SETUPS[classFile]
	if not c then return nil end
	return c[tostring(spec or ""):lower()] or c["*"]
end

-- The setups any of the class's specs can use, in pill order: the choices.
function BP.WeaponChoices(classFile)
	local c, have, out = SPEC_SETUPS[classFile], {}, {}
	for _, t in pairs(c or {}) do for k in pairs(t) do have[k] = true end end
	for _, k in ipairs(SETUP_ORDER) do if have[k] then out[#out + 1] = k end end
	return out
end

-- The setup a spec's line plans with: your Weapons choice when the spec can
-- use it, else FLBiS's.
function BP.WeaponSetup(classFile, spec, flbSetup)
	local want = BP.Settings().weaponSetup
	if want then
		local ok = specSetups(classFile, spec)
		if ok and ok[want] then return want end
	end
	return flbSetup
end

---------------------------------------------------------------------------
-- Proficiency (Classic rules; Forever keeps them)
---------------------------------------------------------------------------

local function set(...) local t = {} for _, v in ipairs({ ... }) do t[v] = true end return t end

-- Armor subclass worn as the class's own type: { at 40+, below 40 }.
local ARMOR = {
	WARRIOR = { 4, 3 }, PALADIN = { 4, 3 }, HUNTER = { 3, 2 }, SHAMAN = { 3, 2 },
	ROGUE = { 2, 2 }, DRUID = { 2, 2 }, PRIEST = { 1, 1 }, MAGE = { 1, 1 }, WARLOCK = { 1, 1 },
}
local SHIELD = set("WARRIOR", "PALADIN", "SHAMAN")
-- Weapon subclasses: 0 1H axe, 1 2H axe, 2 bow, 3 gun, 4 1H mace, 5 2H mace,
-- 6 polearm, 7 1H sword, 8 2H sword, 10 staff, 13 fist, 15 dagger, 16 thrown,
-- 18 crossbow, 19 wand.
local WEAPONS = {
	WARRIOR = set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),
	PALADIN = set(0, 1, 4, 5, 6, 7, 8),
	HUNTER = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),
	ROGUE = set(2, 3, 4, 7, 13, 15, 16, 18),
	PRIEST = set(4, 10, 15, 19),
	SHAMAN = set(0, 1, 4, 5, 10, 13, 15),
	MAGE = set(7, 10, 15, 19),
	WARLOCK = set(7, 10, 15, 19),
	DRUID = set(4, 5, 10, 13, 15),
}
local RANGED_SUB = set(2, 3, 16, 18, 19)
-- Relics in the ranged slot: 7 libram, 8 idol, 9 totem.
local RELIC = { PALADIN = 7, DRUID = 8, SHAMAN = 9 }
-- Every class, in the game's order (look-ups: the BiS tab, the Sets view).
BP.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local CLASS_BIT = { WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024 }

local function hasBit(mask, bit) return math.floor(mask / bit) % 2 == 1 end
-- A class mask (an item's or quest's) lets classFile in; none lets everyone.
function BP.ClassAllowed(mask, classFile)
	if not mask or mask <= 0 then return true end
	return hasBit(mask, CLASS_BIT[classFile] or 0)
end

-- rec: a Polestar.ItemDB record. Returns true when the class can wear it as
-- its own armor type (the default of Forever Leveling BiS's Armor type).
-- anyArmor: any armor the class can wear (a warrior in leather, a paladin in
-- cloth), as BiS lists count it; else its own type only.
-- An item whose stats come from a random roll ("of Shadow Wrath", "of the
-- Owl"): Polestar holds none but its armor or damage, as the roll is all the
-- rest. Forever Leveling BiS scores one asked about without its roll as only
-- its armor; with the roll in its item string (BP.ScoreLink), as that roll.
local ROLL_FREE = { armor = true, dps = true, speed = true, min = true, max = true }
function BP.RollFree(rec)
	if not (rec and (rec.class == 2 or rec.class == 4) and (rec.quality or 2) >= 2 and (rec.inv or 0) > 0) then return false end
	for k, v in pairs(rec.stats or {}) do
		if not ROLL_FREE[k] and type(v) == "number" and v ~= 0 then return false end
	end
	return true
end
-- Of a random-roll item's drops, how many are the roll you want: a guess
-- (an item has a dozen or more rolls; the plan counts the wished one's gain).
BP.ROLL_SHARE = 0.1

function BP.Usable(rec, classFile, level, anyArmor)
	if rec.allow and rec.allow > 0 and not hasBit(rec.allow, CLASS_BIT[classFile] or 0) then return false end
	if rec.class == 4 then -- armor
		if rec.inv == 28 then return RELIC[classFile] == rec.subclass end
		if rec.subclass == 0 then return true end -- rings, necks, trinkets, held items
		if rec.subclass == 6 then return SHIELD[classFile] or false end
		if rec.inv == 16 then return rec.subclass == 1 end -- every cloak is cloth
		local a = ARMOR[classFile]
		if not a then return false end
		local own = (level >= 40) and a[1] or a[2]
		if anyArmor then return rec.subclass >= 1 and rec.subclass <= own end
		return rec.subclass == own
	elseif rec.class == 2 then
		local w = WEAPONS[classFile]
		if not (w and w[rec.subclass]) then return false end
		if rec.inv == 15 or rec.inv == 26 or rec.inv == 25 then return RANGED_SUB[rec.subclass] or false end
		return true
	end
	return false
end

---------------------------------------------------------------------------
-- Forever Leveling BiS
---------------------------------------------------------------------------

-- A pick's time as the plan counts it: with getting there and runs shared
-- with other picks (its share), else the source's own time.
-- Is a source's time our estimate? A grind first (reputation, PvP rank,
-- skill-ups), raid weeks, or anything over ten hours.
function BP.IsEstimate(src, secs)
	if not src then return false end
	if src.weeks and src.weeks > 1 then return true end
	if src.rollLuck then return true end
	if BP.GrindsOf and #BP.GrindsOf(src) > 0 then return true end
	return (secs or src.seconds or 0) >= 10 * 3600
end

function BP.PickSeconds(e)
	return e and (e.marginal or e.added or (e.src and e.src.seconds)) or nil
end

-- What each effort level sets among More options: the order, and the least
-- upgrade worth a trip. Changed by hand afterwards, those hold until an
-- effort is clicked again.
BP.EFFORT_PRESETS = {
	low = { order = "fastest", minUpgrade = 10 },
	medium = { order = "value", minUpgrade = 5 },
	high = { order = "impact", minUpgrade = 0 },
}
function BP.ApplyEffort(effort)
	local s = BP.Settings()
	s.effort = effort
	local p = BP.EFFORT_PRESETS[effort]
	if p then s.order, s.minUpgrade = p.order, p.minUpgrade end
end

-- A pick's upgrade, as Polestar shows it: "+23%" over what you wear, "new"
-- for an empty slot, else Forever Leveling BiS's points ("+3.6").
-- A gain in words: its points first, then the percent over what you wear
-- ("+7.8 · 64%"): a weak ring makes any ring a big percent, the points say
-- how much it really is. compact: the percent alone, for narrow columns.
function BP.GainText(e, compact)
	local pts = e.value and e.value > 0 and ((e.value >= 100 and string.format("+%d", math.floor(e.value + 0.5))) or string.format("+%.1f", e.value)) or nil
	if e.gainPct then
		local pct = math.floor(e.gainPct + 0.5) .. "%"
		if compact or not pts then return "+" .. pct end
		return pts .. " · " .. pct
	end
	if e.newSlot then return (pts and not compact) and (pts .. " · new") or "new" end
	return pts or "+0.0"
end

-- What the gain means, for tooltips: our percent is over the item you wear
-- in that slot (other add-ons may count it against your whole gear).
function BP.GainNote(e)
	if e.gainPct then return "Gain: +" .. math.floor(e.gainPct + 0.5) .. "% over the item you wear in that slot, by Forever Leveling BiS's score for your spec." end
	if e.newSlot then return "Gain: new, nothing worn in that slot." end
	return nil
end

-- What a pick's time is made of, as short lines (for tooltips and details).
function BP.TimeParts(e)
	local out, src = {}, e and e.src
	if not src then return out end
	if e.trip and e.trip > 60 then
		out[#out + 1] = BP.EffortText(math.max(0, (e.marginal or src.seconds) - e.trip)) .. " there, " .. BP.EffortText(e.trip) .. " getting there"
	end
	if src.groupSeconds then out[#out + 1] = "includes " .. BP.EffortText(src.groupSeconds) .. " for elites: a group, or clearing them solo" end
	if src.pace and src.pace ~= 1 then
		out[#out + 1] = string.format("at your pace: x%.1f of the estimate (from %d %s)", src.pace, src.paceN or 0, (src.paceN or 0) == 1 and "pick" or "picks")
	end
	return out
end

function BP.FLB()
	local api = ForeverLevelingBiS_API
	if api and (api.version or 1) >= 4 then return api end
end

-- The character's saved entry in Forever Leveling BiS (read only).
local function flbChar()
	local db, ch = ForeverLevelingBiSDB, ForeverLevelingBiSChar
	if type(db) ~= "table" or type(db.chars) ~= "table" then return nil end
	local key = type(ch) == "table" and ch.key
	return key and db.chars[key] or nil
end

local function itemOf(entry)
	if type(entry) == "number" then return entry end
	if type(entry) == "table" then return tonumber(entry.id or entry[1]) end
end

-- A wished item's roll: Forever's random suffixes ("of Shadow Wrath") are
-- bonus lists, as FLBiS's wish list keeps them ({ id, suffix }); the item
-- string with it, which FLBiS scores as that roll. id -> item string.
local wishRolls = {}
local function rollString(id, suffix)
	suffix = tonumber(suffix)
	return suffix and string.format("item:%d::::::::::::1:%d", id, suffix) or nil
end
-- What to ask FLBiS to score for an item: its wished roll's item string
-- (a random-roll item asked about bare is only its armor), else its id.
function BP.ScoreLink(id) return wishRolls[id] or id end
function BP.WishRoll(id) return wishRolls[id] end

-- Every item on any of the character's wish lists (and the account's).
function BP.WishItems()
	local out = {}
	wishRolls = {}
	local c = flbChar()
	local function addList(list)
		if type(list) ~= "table" then return end
		for _, e in ipairs(list) do
			local id = itemOf(e)
			if id then
				out[id] = true
				local roll = type(e) == "table" and (e.itemString or rollString(id, e.suffix))
				if roll and not wishRolls[id] then wishRolls[id] = roll end
			end
		end
	end
	-- FLBiS's own answer first (v6): its item strings, roll and all.
	local FLB = BP.FLB and BP.FLB()
	if FLB and FLB.GetWishList then
		local ok, list = pcall(FLB.GetWishList)
		if ok then addList(list) end
	end
	if c then
		addList(c.wish)
		for _, l in ipairs(type(c.wishLists) == "table" and c.wishLists or {}) do addList(l.items) end
	end
	local db = ForeverLevelingBiSDB
	if type(db) == "table" then
		for _, l in ipairs(type(db.wishLists) == "table" and db.wishLists or {}) do addList(l.items) end
	end
	return out
end

-- The character's Forever Leveling BiS blacklist: { item = {}, boss = {}, dungeon = {} }.
function BP.Blacklist()
	local c = flbChar()
	local bl = c and type(c.blacklist) == "table" and c.blacklist or {}
	return { item = bl.item or {}, boss = bl.boss or {}, dungeon = bl.dungeon or {} }
end

---------------------------------------------------------------------------
-- Polestar
---------------------------------------------------------------------------

function BP.PS() return Polestar end

-- BiS Path's own look: its palette, fonts, borders, washes and the night-sky
-- band, fixed here (and its icons in media/ui, from tools/gen_media.py), so
-- it stays as it is when another add-on changes its look. It started from
-- Polestar's Dusk scheme, by eye.
local PALETTE = {
	bg = { 0.095, 0.115, 0.178, 0.97 }, panel = { 0.11, 0.133, 0.203, 0.98 }, panelAlt = { 0.139, 0.166, 0.249, 1 },
	sidebar = { 0.072, 0.088, 0.14, 1 }, footer = { 0.08, 0.097, 0.151, 1 },
	text = { 0.967, 0.974, 0.991, 1 }, textDim = { 0.765, 0.793, 0.868, 1 }, textMuted = { 0.606, 0.637, 0.726, 1 },
	border = { 1, 1, 1, 0.1 }, accent = { 0.9, 0.73, 0.4, 1 }, onAccent = { 0.04, 0.05, 0.08, 1 },
	success = { 0.42, 0.85, 0.6, 1 }, warning = { 0.98, 0.75, 0.3, 1 }, danger = { 0.96, 0.45, 0.45, 1 },
	quest = { 1, 0.84, 0.45, 1 }, npc = { 0.58, 0.79, 1, 1 }, item = { 0.78, 0.68, 1, 1 }, place = { 0.96, 0.68, 0.52, 1 },
}

-- The looks: Dusk (the palette above, the night-sky band) and others, each
-- its own colours over Dusk's and its own band (tools/gen_media.py). Chosen
-- on the Settings tab (BiSPathDB.look) and fixed for the session: windows
-- are coloured as they're built, so a new look shows after a reload.
local function hex(h, a)
	return { tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255, a or 1 }
end
BP.LOOKS = {
	{ key = "dusk", label = "Dusk", band = "band", desc = "Night sky and gold: the look Polestar's windows have." },
	{ key = "arcane", label = "Arcane", band = "band-arcane", desc = "Plum and violet, faint runes.",
		pal = { bg = hex("16121f", 0.97), panel = hex("1d1729", 0.98), panelAlt = hex("2a2139"), sidebar = hex("120e1a"), footer = hex("140f1d"),
			accent = hex("c9a2ff"), text = hex("f5f2fb"), textDim = hex("d2c9e2"), textMuted = hex("a399b8") } },
	{ key = "forge", label = "Forge", band = "band-forge", desc = "Charcoal and embers, sparks rising.",
		pal = { bg = hex("17130f", 0.97), panel = hex("201a14", 0.98), panelAlt = hex("2c241b"), sidebar = hex("120f0b"), footer = hex("15110d"),
			accent = hex("ffa24a"), text = hex("fbf6ef"), textDim = hex("dbd0c2"), textMuted = hex("b3a593") } },
	{ key = "verdant", label = "Verdant", band = "band-verdant", desc = "Deep green and mint, a path winding through.",
		pal = { bg = hex("0f1916", 0.97), panel = hex("14221e", 0.98), panelAlt = hex("1d2f29"), sidebar = hex("0b1411"), footer = hex("0d1714"),
			accent = hex("5fd6a8"), text = hex("f1faf6"), textDim = hex("c6dad3"), textMuted = hex("95b0a7") } },
	{ key = "classic", label = "Classic", band = "band-classic", desc = "The game's own windows: dark stone and Blizzard gold.",
		pal = { bg = hex("0d0c0b", 0.96), panel = hex("161412", 0.97), panelAlt = hex("221f1b"), sidebar = hex("0a0908"), footer = hex("100e0d"),
			accent = hex("ffd100"), text = hex("ffffff"), textDim = hex("d9d4c8"), textMuted = hex("9d978b") } },
}
-- Daylight UI's look, read from its plugin API (DaylightUI.API) when the
-- session starts: its window and card surfaces, text colours, accent, font
-- and window shell. Offered only when Daylight UI is loaded.
local function daylightAPI()
	local dui = _G.DaylightUI
	local api = type(dui) == "table" and dui.API
	if type(api) == "table" and type(api.Colors) == "function" and type(api.Accent) == "function" then return api end
end
BP.DaylightAPI = daylightAPI
BP.LOOKS[#BP.LOOKS + 1] = { key = "daylight", label = "Daylight", daylight = true,
	desc = "Daylight UI's colours, accent, font and window shell, as you've set them there.",
	available = function() return daylightAPI() ~= nil end }
local function rgba(c, a)
	if type(c) ~= "table" or type(c[1]) ~= "number" then return nil end
	return { c[1], c[2], c[3], a or c[4] or 1 }
end
-- The Daylight palette over Dusk's: anything Daylight UI doesn't say keeps Dusk's.
local function daylightPalette(pal)
	local api = daylightAPI()
	if not api then return end
	local okI, ink = pcall(api.Colors)
	local okC, card = pcall(type(api.CardColors) == "function" and api.CardColors or function() return {} end)
	local okA, ar, ag, ab = pcall(api.Accent)
	ink = okI and type(ink) == "table" and ink or {}
	card = okC and type(card) == "table" and card or {}
	local own = {
		bg = rgba(card.window, 0.97), panel = rgba(card.card, 0.98), panelAlt = rgba(card.control, 1),
		sidebar = rgba(card.sidebar, 1), footer = rgba(card.sidebar, 1),
		text = rgba(ink.TEXT, 1), textDim = rgba(ink.LABEL, 1), textMuted = rgba(ink.OFF, 1),
		success = rgba(ink.GOOD, 1), warning = rgba(ink.WARN, 1), danger = rgba(ink.BAD, 1),
		accent = (okA and type(ar) == "number") and { ar, ag, ab, 1 } or nil,
	}
	for k, v in pairs(own) do pal[k] = v end
end
local LOOK_BY_KEY = {}
for _, l in ipairs(BP.LOOKS) do
	local pal = {}
	for k, v in pairs(PALETTE) do pal[k] = v end
	for k, v in pairs(l.pal or {}) do pal[k] = v end
	l.palette = pal
	LOOK_BY_KEY[l.key] = l
end
local function usable(l) return l and (not l.available or l.available()) end
local activeLook
-- Never chosen: Daylight with Daylight UI loaded, else Dusk.
local function defaultLook() return usable(LOOK_BY_KEY.daylight) and "daylight" or "dusk" end
local function savedLook()
	local l = LOOK_BY_KEY[BiSPathDB and BiSPathDB.look or defaultLook()]
	return usable(l) and l or LOOK_BY_KEY.dusk
end
-- The look this session draws in (Dusk until the saved settings are read,
-- and Dusk when the saved one needs an add-on that isn't loaded).
function BP.Look()
	if activeLook then return activeLook end
	if not BiSPathDB then return LOOK_BY_KEY.dusk end
	activeLook = savedLook()
	if activeLook.daylight then daylightPalette(activeLook.palette) end
	return activeLook
end
-- The looks you can pick now (Daylight only with Daylight UI loaded).
function BP.Looks()
	local out = {}
	for _, l in ipairs(BP.LOOKS) do if usable(l) then out[#out + 1] = l end end
	return out
end
-- The look chosen (shown after a reload) and choosing one.
function BP.ChosenLook() return savedLook().key end
function BP.SetLook(key)
	local db = BP.Account()
	db.look = LOOK_BY_KEY[key] and key or nil -- Dusk kept too: it beats the Daylight default
end
-- A window's ground and edge: Daylight UI's shell in the Daylight look, else
-- a solid ground (a see-through one shows the world through rows) and a hairline.
function BP.Shell(frame)
	local api = BP.Look().daylight and daylightAPI()
	if api and type(api.Skin) == "function" and pcall(api.Skin, frame, { window = true }) then
		frame.bpDaylight = true
		-- Its shell is laid out at the frame's size: again after each resize.
		if frame.HookScript then
			frame:HookScript("OnSizeChanged", function(self)
				if self.bpReshelling then return end
				self.bpReshelling = true
				pcall(api.Skin, self, { window = true })
				self.bpReshelling = nil
			end)
		end
		return
	end
	local bg = frame:CreateTexture(nil, "BACKGROUND")
	local r, g, b = BP.Color("bg")
	bg:SetColorTexture(r, g, b, 0.98)
	bg:SetAllPoints()
	BP.Border(frame, 1, 1, 1, 0.12)
	return bg
end

function BP._ResetLook() activeLook = nil end -- for tests

function BP.Color(name)
	local pal = BP.Look().palette
	local c = pal[name] or pal.text
	return c[1], c[2], c[3], c[4]
end

-- Hover, selected and divider washes: white ink at these alphas.
local WASH = { hover = 0.07, selected = 0.12, divider = 0.1, border = 0.1 }
function BP.Wash(t, name)
	t:SetColorTexture(1, 1, 1, WASH[name] or 0.1)
	return t
end

-- An item's quality colour, lifted toward the text colour until it reads
-- (4.5:1) on the lightest ground a name sits on (a selected row).
local function lum(r, g, b)
	local function ch(c) return c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4 end
	return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)
end
local function contrast(a, b)
	local la, lb = lum(a[1], a[2], a[3]), lum(b[1], b[2], b[3])
	if la < lb then la, lb = lb, la end
	return (la + 0.05) / (lb + 0.05)
end
local function lightest(pal)
	local p, k = pal.panel, WASH.selected
	return { p[1] + (1 - p[1]) * k, p[2] + (1 - p[2]) * k, p[3] + (1 - p[3]) * k }
end
function BP.Legible(r, g, b)
	if not r then return r, g, b end
	local pal = BP.Look().palette
	local t, LIGHTEST = pal.text, lightest(pal)
	local c = { r, g, b }
	for i = 0, 20 do
		local k = i / 20
		c = { r + (t[1] - r) * k, g + (t[2] - g) * k, b + (t[3] - b) * k }
		if contrast(c, LIGHTEST) >= 4.5 then break end
	end
	return c[1], c[2], c[3]
end

-- The look's band (media/ui/band*, 1024x128): a texture on `parent`, and
-- the part of it to show at w x h, cropped so its art keeps its size.
local BAND_DIR, BAND_W, BAND_H = "Interface\\AddOns\\BiSPath\\media\\ui\\", 1024, 128
function BP.Band(parent, layer, sub)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub)
	local band = BP.Look().band
	if band then t:SetTexture(BAND_DIR .. band) else t:Hide() end -- Daylight: no art band
	return t
end
function BP.BandCoords(w, h)
	return 0, math.min(1, (w or BAND_W) / BAND_W), 0, math.min(1, (h or BAND_H) / BAND_H)
end

-- Copper as gold, silver and copper with their coin icons ("5g 20s 98c"):
-- the client's own when it has one (Forever's has no GetCoinTextureString).
local COIN = "|TInterface\\MoneyFrame\\UI-%sIcon:0:0:2:0|t"
function BP.Money(copper)
	copper = math.floor(tonumber(copper) or 0)
	if GetCoinTextureString then
		local ok, s = pcall(GetCoinTextureString, copper)
		if ok and type(s) == "string" and s ~= "" then return s end
	end
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local out = {}
	if g > 0 then out[#out + 1] = g .. COIN:format("Gold") end
	if s > 0 then out[#out + 1] = s .. COIN:format("Silver") end
	if c > 0 or #out == 0 then out[#out + 1] = c .. COIN:format("Copper") end
	return table.concat(out, " ")
end

function BP.Hex(name)
	local r, g, b = BP.Color(name)
	return string.format("ff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- The game's font, at a size for each role, with a soft shadow.
local FONT_SIZE = { hero = 26, display = 18, title = 15, name = 15, goal = 14, cardTitle = 14, heading = 13, body = 13,
	label = 12, note = 12, number = 12, mono = 12, small = 11, caption = 11 }
-- The Daylight look writes in Daylight UI's font (the player's pick there).
local function lookFont()
	local api = BP.Look().daylight and daylightAPI()
	if api and type(api.Font) == "function" then
		local ok, f = pcall(api.Font)
		if ok and type(f) == "string" and f ~= "" then return f end
	end
	return STANDARD_TEXT_FONT
end
function BP.Font(fs, role)
	local size, font = FONT_SIZE[role] or 12, lookFont()
	-- A font the client can't load: the game's own (no text otherwise).
	local ok, loaded = pcall(fs.SetFont, fs, font, size, "")
	if font ~= STANDARD_TEXT_FONT and (not ok or loaded == false) then fs:SetFont(STANDARD_TEXT_FONT, size, "") end
	if fs.SetShadowOffset then fs:SetShadowOffset(1, -1); fs:SetShadowColor(0, 0, 0, 0.6) end
	return fs
end

function BP.Border(frame, r, g, b, a)
	if not frame.bpBorder then
		frame.bpBorder = {}
		for i = 1, 4 do frame.bpBorder[i] = frame:CreateTexture(nil, "BORDER") end
		local e = frame.bpBorder
		e[1]:SetPoint("TOPLEFT"); e[1]:SetPoint("TOPRIGHT"); e[1]:SetHeight(1)
		e[2]:SetPoint("BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT"); e[2]:SetHeight(1)
		e[3]:SetPoint("TOPLEFT"); e[3]:SetPoint("BOTTOMLEFT"); e[3]:SetWidth(1)
		e[4]:SetPoint("TOPRIGHT"); e[4]:SetPoint("BOTTOMRIGHT"); e[4]:SetWidth(1)
	end
	for _, t in ipairs(frame.bpBorder) do t:SetColorTexture(r, g, b, a) end
end

-- Does the character know this profession (its name in the client's words)?
function BP.HasProfession(name)
	if not (GetNumSkillLines and GetSkillLineInfo) then return true end
	name = name:lower()
	for i = 1, GetNumSkillLines() do
		local skill, header = GetSkillLineInfo(i)
		if not header and skill and skill:lower() == name then return true end
	end
	return false
end

-- A skill's rank (Lockpicking, a profession), or 0 when you haven't it.
function BP.SkillRank(name)
	if not (GetNumSkillLines and GetSkillLineInfo) then return 0 end
	name = name:lower()
	for i = 1, GetNumSkillLines() do
		local skill, header, _, rank = GetSkillLineInfo(i)
		if not header and skill and skill:lower() == name then return rank or 0 end
	end
	return 0
end

-- The other faction's capitals (uiMap ids), for checks that do not trust an
-- NPC's faction flag (Polestar's data marks some city vendors "AH").
local CAPITALS = {
	Alliance = { [1454] = "Orgrimmar", [1456] = "Thunder Bluff", [1458] = "Undercity" },
	Horde = { [1453] = "Stormwind", [1455] = "Ironforge", [1457] = "Darnassus" },
}
function BP.EnemyCapitals() return CAPITALS[UnitFactionGroup("player") or ""] or {} end

-- A spec pinned by name ("pin:holy"): the FLBiS line that is that spec now
-- (FLBiS puts the line your talents are on first, so a line's number moves
-- when you swap) as "line:N", else "spec:<name>" (its weights alone).
-- The plan's spec against Forever Leveling BiS's: { want (the spec the plan
-- is for), flb (FLBiS's main spec), exact (FLBiS scores it: its main spec or
-- one of its spec lines), stale (the plan shown was made for another spec),
-- follows (the plan follows FLBiS) }; nil for a hybrid plan or no FLBiS.
function BP.SpecSync()
	local FLB = BP.FLB()
	local flb = FLB and FLB.GetSpec and FLB.GetSpec() or nil
	if not flb then return nil end
	local mode = BP.EffectiveSpecMode()
	local want, exact
	if mode == "main" then want, exact = flb, true
	elseif mode:match("^line:") then
		local n = tonumber(mode:match("^line:(%d+)$"))
		for _, l in ipairs(BP.SpecLines()) do if l.index == n then want = l.spec end end
		exact = true
	elseif mode:match("^spec:") then want, exact = mode:match("^spec:(.+)$"), false
	else return nil end
	if not want then return nil end
	want, flb = tostring(want):lower(), tostring(flb):lower()
	local plan = BP.LastPlan
	local stale = plan and plan.spec and tostring(plan.spec):lower() ~= tostring(want):lower() or false
	return { want = want, flb = flb, exact = exact, stale = stale, follows = mode == "main" }
end

function BP.ResolvePin(mode)
	local want = type(mode) == "string" and mode:match("^pin:(.+)$")
	if not want then return mode end
	for _, l in ipairs(BP.SpecLines()) do
		if tostring(l.spec):lower() == want:lower() then return l.index == 1 and "main" or ("line:" .. l.index) end
	end
	return "spec:" .. want
end

-- The spec the plan is for now: Settings' Spec, or in Two sets the set on
-- show (set 1: FLBiS's main line; set 2: s.setB).
-- main (your talents' spec) | line:N | both | spec:<name>; a pin:<name> is
-- resolved to one of those.
function BP.EffectiveSpecMode()
	local s = BP.Settings()
	local mode = s.specMode or "main"
	if mode == "sets" then
		if (s.activeSet or 1) == 2 then return BP.ResolvePin(s.setB or BP.DefaultSetB() or "main") end
		return "main"
	end
	return BP.ResolvePin(mode)
end

-- The spec pinned in Settings (Plan for: Holy), or nil when the plan follows your talents.
function BP.PinnedSpec()
	local m = BP.Settings().specMode
	return type(m) == "string" and m:match("^pin:(.+)$") or nil
end

-- Every spec of your class for the picker: your FLBiS spec lines first
-- (exact scores), then the class's other specs, scored by FLBiS's weights
-- alone. -> { { key (a spec mode), label, spec, weightsOnly, compare, weights } }
-- First "Active": the spec your talents are on, whichever that is; then each
-- FLBiS line pinned by name, so the plan stays on it when you swap talents.
function BP.AllSpecs()
	local out, seen = {}, {}
	local lines = BP.SpecLines()
	if lines[1] then
		-- (Follows FLBiS's spec: change it there and the plan follows.)
		local sp = tostring(lines[1].spec or "")
		out[1] = { key = "main", label = "As FLBiS (" .. ((BP.SPEC_NAMES and BP.SPEC_NAMES[sp:lower()]) or sp:gsub("^%l", string.upper)) .. ")", spec = lines[1].spec, follows = true,
			compare = lines[1].compare, weights = lines[1].weights, index = 1 }
	end
	for _, l in ipairs(lines) do
		out[#out + 1] = { key = "pin:" .. tostring(l.spec):lower(), label = l.label, spec = l.spec,
			compare = l.compare, weights = l.weights, index = l.index, pinned = true }
		if l.spec then seen[l.spec:lower()] = true end
	end
	local FLB = BP.FLB()
	local _, classFile = UnitClass("player")
	local ok, specs = false, nil
	if FLB and FLB.GetSpecs then ok, specs = pcall(FLB.GetSpecs, classFile) end
	for _, sp in ipairs(ok and type(specs) == "table" and specs or {}) do
		local name = type(sp) == "table" and (sp.key or sp.spec or sp.name) or sp
		if type(name) == "string" and not seen[name:lower()] then
			seen[name:lower()] = true
			local nice = BP.SPEC_NAMES[name:lower()] or (name:gsub("^%l", string.upper))
			out[#out + 1] = { key = "spec:" .. name, label = nice, spec = nice, weightsOnly = true }
		end
	end
	return out
end

-- FLBiS's spec keys whose names need more than a capital letter.
BP.SPEC_NAMES = { beastmastery = "Beast Mastery", survivalmelee = "Survival (melee)", bear = "Bear" }

-- Two sets' second set: the first spec that isn't your active one.
function BP.DefaultSetB()
	local all = BP.AllSpecs()
	local main = all[1] and all[1].follows and tostring(all[1].spec):lower()
	for _, sp in ipairs(all) do
		if sp.key ~= "main" and tostring(sp.spec):lower() ~= main then return sp.key end
	end
	return nil
end

function BP.SpecLines()
	local FLB = BP.FLB()
	local out = {}
	if not (FLB and FLB.GetSpecLines) then return out end
	local ok, got = pcall(FLB.GetSpecLines)
	for i, l in ipairs(ok and type(got) == "table" and got or {}) do
		if i > 3 then break end
		local spec = l.spec and (l.spec:gsub("^%l", string.upper)) or ("Spec " .. i)
		-- FLBiS's own line label when it has one ("Shadow (PvP)"), and what the
		-- line's gains compare with: worn, bags (best you carry), bank, a set.
		out[#out + 1] = { index = i, label = (type(l.label) == "string" and l.label ~= "") and l.label or spec, spec = spec,
			compare = l.compare, weights = l.weights }
	end
	return out
end

---------------------------------------------------------------------------
-- Dual talent and gear sets: which spec you're in, which set is whose
---------------------------------------------------------------------------

-- The active talent set: 1 (Primary) or 2 (Secondary). Forever has Retail's
-- C_SpecializationInfo.GetActiveSpecGroup (Polestar's Compat reads it too).
function BP.ActiveTalentSet()
	local S = C_SpecializationInfo
	local ok, g = pcall(function() return S and S.GetActiveSpecGroup and S.GetActiveSpecGroup() end)
	g = ok and BP.Known(g) or nil
	return type(g) == "number" and g or 1
end

-- The spec your active talents are: the FLBiS spec line linked to that
-- talent set (Settings: each line can be linked to Primary or Secondary),
-- else FLBiS's main spec. -> spec key ("shadow"), linked (true when a line
-- is linked to the active set).
function BP.ActiveSpec()
	local FLB = BP.FLB()
	if not FLB then return nil, false end
	local g = BP.ActiveTalentSet()
	if FLB.GetSpecLines then
		local ok, lines = pcall(FLB.GetSpecLines)
		for _, l in ipairs(ok and type(lines) == "table" and lines or {}) do
			if l.talents == g and l.spec then return tostring(l.spec):lower(), true end
		end
	end
	local ok, spec = pcall(FLB.GetSpec)
	return ok and spec and tostring(spec):lower() or nil, false
end

-- Your equipment manager sets: { { id, name, icon, equipped, items = { [invSlot] = itemId } } }.
function BP.GearSets()
	local E = C_EquipmentSet
	local out = {}
	if not (E and E.GetEquipmentSetIDs and E.GetEquipmentSetInfo) then return out end
	local ok, ids = pcall(E.GetEquipmentSetIDs)
	for _, id in ipairs(ok and type(ids) == "table" and ids or {}) do
		local okI, name, icon, _, equipped = pcall(E.GetEquipmentSetInfo, id)
		if okI and name then
			local items = {}
			local okL, list = pcall(function() return E.GetItemIDs and E.GetItemIDs(id) end)
			for slot, item in pairs(okL and type(list) == "table" and list or {}) do
				if type(item) == "number" and item > 0 then items[slot] = item end
			end
			out[#out + 1] = { id = id, name = name, icon = icon, equipped = BP.Known(equipped) and true or false, items = items }
		end
	end
	return out
end

-- Which of your gear sets is each spec's: a set named for the spec ("Shadow",
-- "Holy DPS"?) first, then by what the sets hold: each spec takes the set
-- that scores best by its own weights (sets compared under one spec's
-- weights, so the specs' different scales don't matter), the clearest pick
-- first. -> { [spec] = set }. Cached until a set, your talents or FLBiS change.
local setSpecCache
function BP.ForgetGearSets() setSpecCache = nil end
function BP.GearSetSpecs()
	if setSpecCache then return setSpecCache end
	local out = {}
	local sets = BP.GearSets()
	local FLB = BP.FLB()
	local _, classFile = UnitClass("player")
	local specs = {}
	if FLB and FLB.GetSpecLines then
		local ok, lines = pcall(FLB.GetSpecLines)
		local seen = {}
		for _, l in ipairs(ok and type(lines) == "table" and lines or {}) do
			local sp = l.spec and tostring(l.spec):lower()
			if sp and not seen[sp] then seen[sp] = true; specs[#specs + 1] = { spec = sp, setup = l.setup } end
		end
	end
	if #sets == 0 or #specs == 0 then setSpecCache = out; return out end
	local taken = {}
	-- 1. Named for the spec.
	for _, sp in ipairs(specs) do
		for _, gs in ipairs(sets) do
			if not taken[gs] and gs.name:lower():find(sp.spec, 1, true) then out[sp.spec], taken[gs] = gs, true; break end
		end
	end
	-- 2. By what they hold.
	local IDB = Polestar and Polestar.ItemDB
	local level = UnitLevel and UnitLevel("player") or 60
	local scores = {}
	for _, sp in ipairs(specs) do
		if not out[sp.spec] and FLB.GetWeights and IDB and IDB.Get and BP.RoughScore then
			local okW, w = pcall(FLB.GetWeights, classFile, sp.spec, level, sp.setup)
			local row = {}
			for _, gs in ipairs(sets) do
				local total = 0
				for _, item in pairs(gs.items) do
					local okR, rec = pcall(IDB.Get, item)
					if okR and rec and okW and w then total = total + (BP.RoughScore(rec, w) or 0) end
				end
				row[gs] = total
			end
			scores[sp.spec] = row
		end
	end
	local pending = {}
	for spec in pairs(scores) do pending[#pending + 1] = spec end
	while #pending > 0 do
		-- The spec whose best free set leads its second best by the most.
		local bestI, bestSet, bestLead
		for i, spec in ipairs(pending) do
			local a, b, aSet = -1, -1, nil
			for gs, v in pairs(scores[spec]) do
				if not taken[gs] then
					if v > a then b, a, aSet = a, v, gs elseif v > b then b = v end
				end
			end
			if aSet and a > 0 then
				local lead = a - math.max(b, 0)
				if not bestLead or lead > bestLead then bestI, bestSet, bestLead = i, aSet, lead end
			end
		end
		if not bestI then break end
		out[pending[bestI]], taken[bestSet] = bestSet, true
		table.remove(pending, bestI)
	end
	setSpecCache = out
	return out
end

-- Where you stand: { group (talent set), spec (the active talents'), set (that
-- spec's gear set, or nil), setOn (it's what you wear), wearing (the set you
-- wear, if any), wearingSpec (whose that set is) }.
function BP.SpecState()
	local spec = BP.ActiveSpec()
	local bySpec = BP.GearSetSpecs()
	local st = { group = BP.ActiveTalentSet(), spec = spec, set = spec and bySpec[spec] or nil }
	for sp, gs in pairs(bySpec) do
		if gs.equipped then st.wearing, st.wearingSpec = gs, sp end
	end
	st.setOn = st.set ~= nil and st.set.equipped or false
	return st
end

-- Talents swapped, a set saved or put on: BP.Fire("SPEC") once things settle.
do
	local f = CreateFrame("Frame")
	for _, e in ipairs({ "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "EQUIPMENT_SETS_CHANGED", "EQUIPMENT_SWAP_FINISHED" }) do
		pcall(f.RegisterEvent, f, e)
	end
	local pending = false
	f:SetScript("OnEvent", function()
		setSpecCache = nil
		if pending then return end
		pending = true
		local function go() pending = false; BP.Fire("SPEC") end
		if C_Timer and C_Timer.After then C_Timer.After(0.5, go) else go() end
	end)
end

-- A copy of plain data for the saved variables: tables, strings, numbers,
-- booleans; functions and frames left out; shared tables copied once.
function BP.DataCopy(v, seen)
	if type(v) ~= "table" then
		local t = type(v)
		if t == "string" or t == "number" or t == "boolean" then return v end
		return nil
	end
	seen = seen or {}
	if seen[v] then return seen[v] end
	local out = {}
	seen[v] = out
	for k, x in pairs(v) do
		local kt = type(k)
		if kt == "string" or kt == "number" then
			local c = BP.DataCopy(x, seen)
			if c ~= nil then out[k] = c end
		end
	end
	return out
end

-- Makes a frame resizable from a grip in its bottom-right corner (Polestar's
-- resize art). onDone(w, h) after a drag, to save the size.
function BP.MakeResizable(frame, minW, minH, maxW, maxH, onDone)
	frame:SetResizable(true)
	if frame.SetResizeBounds then
		frame:SetResizeBounds(minW, minH, maxW, maxH)
	else
		if frame.SetMinResize then frame:SetMinResize(minW, minH) end
		if frame.SetMaxResize then frame:SetMaxResize(maxW, maxH) end
	end
	local grip = CreateFrame("Button", nil, frame)
	grip:SetSize(16, 16)
	grip:SetPoint("BOTTOMRIGHT", -2, 2)
	grip:SetFrameLevel((frame:GetFrameLevel() or 1) + 10)
	grip.icon = grip:CreateTexture(nil, "OVERLAY")
	grip.icon:SetAllPoints()
	grip.icon:SetTexture("Interface\\AddOns\\BiSPath\\media\\ui\\resize")
	grip.icon:SetVertexColor(BP.Color("textMuted"))
	grip:SetScript("OnEnter", function(self) self.icon:SetVertexColor(BP.Color("text")) end)
	grip:SetScript("OnLeave", function(self) self.icon:SetVertexColor(BP.Color("textMuted")) end)
	grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
	grip:SetScript("OnMouseUp", function()
		frame:StopMovingOrSizing()
		if onDone then onDone(frame:GetWidth(), frame:GetHeight()) end
	end)
	return grip
end

---------------------------------------------------------------------------
-- Messages
---------------------------------------------------------------------------

function BP.Print(msg)
	if BP.HookChatFrame then BP.HookChatFrame(DEFAULT_CHAT_FRAME) end
	DEFAULT_CHAT_FRAME:AddMessage("|c" .. BP.Hex("accent") .. "BiS Path|r " .. tostring(msg))
end

-- How much BiS Path says in chat on its own (Settings, Chat): "all", only
-- "important" notes (the plan changed, a last chance, don't sell), or "off".
-- What you ask for (a slash command, a button) always answers.
function BP.ChatLevel()
	local s = BP.Settings()
	if s.chatLevel then return s.chatLevel end
	if s.discoverChat == false then return "off" end -- the old on/off switch
	return "all"
end

-- A note BiS Path makes on its own: printed when the Chat setting lets it.
-- An item's name: the game's, else Polestar's (the game hasn't loaded it
-- yet; asked for it so it has next time), never a bare number when either knows.
-- An item's record (inv, class, subclass, req): Polestar's ItemDB, else a
-- Forever raid drop's from the game (RaidLoot.lua).
function BP.ItemRec(id)
	local IDB = Polestar and Polestar.ItemDB
	local ok, rec = pcall(IDB and IDB.Get or function() end, id)
	if ok and rec then return rec end
	if BP.RaidLoot and BP.RaidLoot.Has(id) then return BP.RaidLoot.Rec(id) end
	return nil
end

function BP.ItemName(id)
	id = tonumber(id)
	if not id then return "?" end
	local n = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
	if n then return n end
	if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
	local C = Polestar and Polestar.Codex
	local ok, cn = pcall(C and C.Name or function() end, "item", id)
	return (ok and type(cn) == "string" and cn ~= "") and cn or ("item " .. id)
end

-- An item for chat: its link, so you can hover or click it (the game's
-- link in its quality's colour; before the game has it, one built from
-- Polestar's name: "item:ID" alone, since this client opens no link
-- whose empty fields trail it).
function BP.ItemLink(id)
	id = tonumber(id)
	if not id then return "?" end
	local Info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local ok, _, link = pcall(Info or function() end, id)
	if ok and type(link) == "string" then return link end
	return "|cffffffff|Hitem:" .. id .. "|h[" .. BP.ItemName(id) .. "]|h|r"
end

-- Puts an item's link in the chat box you are typing in; with none open,
-- opens one with the link in it. Returns true when the link went somewhere.
function BP.LinkInChat(id)
	if not tonumber(id) then return false end
	local link = BP.ItemLink(id)
	local insert = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
	if insert then
		local ok, done = pcall(insert, link)
		if ok and done then return true end
	end
	local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or _G.ChatFrame_OpenChat
	if open then return (pcall(open, link)) end
	return false
end

-- Item links in chat show their tooltip while the mouse is over them (the
-- game shows one only on a click): BiS Path's notes name items to hover.
do
	local hooked, showing = {}, {}
	local function hookFrame(cf)
		if not (cf and cf.HookScript) or hooked[cf] then return end
		hooked[cf] = true
		pcall(function()
				cf:HookScript("OnHyperlinkEnter", function(self, link)
					if issecretvalue and issecretvalue(link) then return end
					if type(link) == "string" and link:match("^item:") then
						GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
						pcall(GameTooltip.SetHyperlink, GameTooltip, link)
						GameTooltip:Show()
						showing[self] = true
					end
				end)
				cf:HookScript("OnHyperlinkLeave", function(self)
					if showing[self] then showing[self] = nil; GameTooltip:Hide() end
				end)
		end)
	end
	local function hook()
		for i = 1, (_G.NUM_CHAT_WINDOWS or 10) do hookFrame(_G["ChatFrame" .. i]) end
		hookFrame(_G.DEFAULT_CHAT_FRAME)
	end
	-- The frame BiS Path prints to may be a chat add-on's, made after login.
	BP.HookChatFrame = hookFrame
	local f = CreateFrame("Frame")
	pcall(f.RegisterEvent, f, "PLAYER_LOGIN")
	f:SetScript("OnEvent", function() pcall(hook) end)
end

function BP.Note(msg, important)
	local lv = BP.ChatLevel()
	if lv == "off" or (lv == "important" and not important) then return false end
	BP.Print(msg)
	return true
end

-- Key bindings (Bindings.xml): Game Menu, Key Bindings, BiS Path.
BINDING_HEADER_BISPATH = "BiS Path"
BINDING_NAME_BISPATH_TOGGLE = "Open or close BiS Path"
BINDING_NAME_BISPATH_TRACKER = "Show or hide the tracker"
BINDING_NAME_BISPATH_GUIDEME = "Guide me to the current pick"

local listeners = {}
function BP.On(name, fn) listeners[name] = listeners[name] or {}; table.insert(listeners[name], fn) end
function BP.Fire(name, ...)
	for _, fn in ipairs(listeners[name] or {}) do
		local ok, err = pcall(fn, ...)
		if not ok then geterrorhandler()(err) end
	end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" and name == ADDON then
		BP.Settings(); BP.Account()
		BP.Fire("LOADED") -- saved variables are in; before PLAYER_LOGIN (Polestar reopens tabs then)
	elseif event == "PLAYER_LOGIN" then
		BP.Fire("LOGIN")
	end
end)

-- What you wear in an item's slot that scores about nothing for your spec
-- but has a use or proc effect (Chained Essence of Eranikus, Guardian
-- Talisman): Forever Leveling BiS scores stats only, so a gain over it is
-- the whole new item, not a gain over a good piece. -> { id, ... } or nil.
local function hasEffect(id)
	local f = (C_Item and C_Item.GetItemSpell) or _G.GetItemSpell
	if not f then return false end
	local ok, name = pcall(f, id)
	return ok and name ~= nil
end
function BP.UnscoredWorn(id)
	local IDB = Polestar and Polestar.ItemDB
	local it = IDB and IDB.Get and IDB.Get(id)
	local g = it and BP.INV_GROUP[it.inv]
	if not (g and GetInventoryItemID) then return nil end
	local out
	for _, sl in ipairs(BP.SLOTS) do
		if (sl.group or sl.key) == g then
			local wid = GetInventoryItemID("player", sl.inv)
			if wid and wid ~= id then
				local sc = BP.SpecScore and BP.SpecScore(wid)
				if (not sc or sc < 0.5) and hasEffect(wid) then
					out = out or {}
					out[#out + 1] = wid
				end
			end
		end
	end
	return out
end

-- The tooltip line for it, or nil: "Your Guardian Talisman scores 0 here …".
function BP.UnscoredNote(id)
	local worn = BP.UnscoredWorn(id)
	if not worn then return nil end
	local names = {}
	for _, wid in ipairs(worn) do names[#names + 1] = BP.ItemName(wid) end
	return "Your " .. table.concat(names, " and ") .. (#worn == 1 and " scores" or " score")
		.. " 0 here: a use or proc effect isn't counted, so this gain is the whole item, not a gain over a good one."
end
