-- BiS Path: reputation gates the data doesn't record, and what a gate really
-- costs.
--
-- Polestar's Codex knows the standing a quest asks for (Brutal Politics: the
-- Magram) on about four hundred of the original game's quests. Two kinds of
-- gate are missing from it:
--   * NPCs who won't deal with you below a standing. Forever's Blackmaw
--     furbolgs of Ursolan (Azshara) attack anyone below Neutral with Timbermaw
--     Hold, so Report to Rageroar can be taken from Ekkal but never handed in,
--     and none of their quests carry a standing in the data.
--   * NPCs nobody listed: learned here, when you target or mouse over one of
--     your picks' quest NPCs and it is hostile to you.
--
-- And the cost: Polestar counts four hours a standing, whatever the gap; from
-- Hostile 2575/3000 to Neutral (3,425 reputation) and from Friendly to Honored
-- (12,000) cost the same. Here it is the reputation still to earn, at a
-- conservative rate, so a pick behind a grind never reads as Low or Medium.
local _, ns = ...
local BP = ns.BP

local G = {}
BP.RepGates = G

local TIMBERMAW = 576
local NEUTRAL, FRIENDLY = 4, 5

-- npc -> { faction, standing (1 Hated .. 8 Exalted) }: won't give or take a
-- quest below it.
G.NPCS = {
	-- Ursolan, the Blackmaw camp (new in Forever).
	[236573] = { TIMBERMAW, NEUTRAL }, -- Gatekeeper Rageroar
	[236770] = { TIMBERMAW, NEUTRAL }, -- Korsa, the missing Blackmaw scout
	[237007] = { TIMBERMAW, NEUTRAL }, -- Graal
	[235906] = { TIMBERMAW, NEUTRAL }, -- Elder Bramblesnap
	[235909] = { TIMBERMAW, NEUTRAL }, -- Furze
	[249853] = { TIMBERMAW, NEUTRAL }, -- Lorekeeper Nok
	[249855] = { TIMBERMAW, NEUTRAL }, -- Unele
	-- Timbermaw Hold itself.
	[11555] = { TIMBERMAW, NEUTRAL },  -- Gorn One Eye
	[11558] = { TIMBERMAW, NEUTRAL },  -- Kernda
	[11557] = { TIMBERMAW, FRIENDLY }, -- Meilosh
}

-- Reputation at the bottom of each standing (the client's bar values).
G.BOTTOM = { -42000, -6000, -3000, 0, 3000, 9000, 21000, 42000 }
G.TOP = 42999
-- Where a character starts with a faction it hasn't met (the client tells no
-- standing before then): Timbermaw Hold, Hostile 2500/3000 in Forever.
G.BASE = { [TIMBERMAW] = -3500 }
-- Reputation an hour: kills, turn-ins and travel together, kept low on
-- purpose (Polestar's four hours for a 3,000 standing). An estimate that runs
-- long costs a pick its place; one that runs short costs the player hours.
G.REP_PER_HOUR = 750

-- Factions whose reputation comes slower than that. No source gives a rate
-- an hour; these are worked out from what each kill, turn-in and quest is
-- worth (WoW Forever guides, Dec 2026: Method's Argent Dawn guide,
-- ConquestCapped's Cenarion Circle guide; Classic guides for the rest),
-- solo, rounded down. `rate` while the easy reputation lasts, `slow` from
-- standing `slowAt` on (kills that stop counting, turn-ins only), and below
-- `level` its content is above you: G.UNDER_LEVEL of the rate.
--   Argent Dawn: +5 a Plaguelands undead to Friendly (to Honored in
--     Stratholme and Scholomance), zone quests over 1,000 each; then bosses,
--     quests and Scourgestones (+25 and a +25 token for 20 kills).
--   Timbermaw Hold: +5 a Deadwood or Winterfall furbolg (Felwood 48+), only
--     their named ones past Revered.
--   Cenarion Circle: Silithus one-time quests (about 5,500 in all), cultists
--     +1 to Honored; Forever removed the Twilight Texts turn-in (Nov 25), so
--     after the quests only Silithyst and Abyssal Council turn-ins.
--   Thorium Brotherhood: 25 a material turn-in to Friendly; then Dark Iron
--     Residue from Blackrock Depths (960 for Friendly to Honored).
--   Wintersaber Trainers: repeatable Winterspring quests only, a known grind.
--   Shen'dralar: Dire Maul North librams and runs.
--   Ravenholdt: +5 a Syndicate kill until Honored, then Thieves' Tools.
G.RATES = {
	[529] = { level = 55, rate = 750, slowAt = 6, slow = 350 }, -- Argent Dawn
	[576] = { level = 48, rate = 750, slowAt = 7, slow = 300 }, -- Timbermaw Hold
	[609] = { level = 54, rate = 600, slowAt = 6, slow = 300 }, -- Cenarion Circle
	[59] = { level = 52, rate = 500, slowAt = 5, slow = 300 },  -- Thorium Brotherhood
	[589] = { level = 58, rate = 250 },                         -- Wintersaber Trainers
	[809] = { level = 58, rate = 400 },                         -- Shen'dralar
	[349] = { level = 30, rate = 600, slowAt = 6, slow = 250 }, -- Ravenholdt
}
G.UNDER_LEVEL = 0.4 -- below a faction's content level: lower mobs, fewer quests, or none yet

-- Reputation an hour with `faction` while in standing `inStanding` (the one
-- you're climbing out of), at level `level` (the plan's target).
function G.Rate(faction, inStanding, level)
	local r = G.RATES[faction]
	if not r then return G.REP_PER_HOUR end
	local rate = (r.slowAt and inStanding >= r.slowAt) and r.slow or r.rate
	if r.level and level and level < r.level then rate = rate * G.UNDER_LEVEL end
	return rate
end

local STANDING_NAME = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
G.STANDING_NAME = STANDING_NAME

-- Your reputation with a faction, as the bar's value: the client's, else the
-- faction's start, else the bottom of the standing Polestar reports.
function G.Value(faction)
	if GetFactionInfoByID then
		local ok, name, _, st, _, _, value = pcall(GetFactionInfoByID, faction)
		if ok and name and tonumber(value) then return tonumber(value) end
		if ok and name and st and G.BOTTOM[st] then return G.BOTTOM[st] end
	end
	if G.BASE[faction] then return G.BASE[faction] end
	local st = BP.Standing and BP.Standing(faction) or NEUTRAL
	return G.BOTTOM[st] or 0
end

function G.StandingOf(faction)
	local v = G.Value(faction)
	local st = 1
	for i, bottom in ipairs(G.BOTTOM) do if v >= bottom then st = i end end
	return st
end

-- Reputation still to earn for a standing (0 when you have it).
function G.Gap(faction, standing)
	local need = G.BOTTOM[standing]
	if not need then return 0 end
	local gap = need - G.Value(faction)
	return gap > 0 and gap or 0
end

-- Seconds to earn `points` reputation; with `faction`, from where you stand
-- (value `from`, else your own) standing by standing at each one's rate.
function G.Seconds(points, faction, from)
	points = points or 0
	if not faction then return math.floor(points / G.REP_PER_HOUR * 3600 + 0.5) end
	local level = BP.TargetLevel and BP.TargetLevel() or (UnitLevel and UnitLevel("player")) or 60
	local v = from or G.Value(faction)
	local goal, secs = v + points, 0
	while v < goal do
		local st = 1
		for i, bottom in ipairs(G.BOTTOM) do if v >= bottom then st = i end end
		local top = math.min(goal, G.BOTTOM[st + 1] or goal)
		if top <= v then top = goal end
		secs = secs + (top - v) / G.Rate(faction, st, level) * 3600
		v = top
	end
	return math.floor(secs + 0.5)
end

-- The rate in words, for tooltips: "about 350 reputation an hour".
function G.RateText(faction, standing)
	local level = BP.TargetLevel and BP.TargetLevel() or 60
	local rate = G.Rate(faction, standing or G.StandingOf(faction), level)
	local r = G.RATES[faction]
	local under = r and r.level and level < r.level
	return string.format("about %d reputation an hour%s", math.floor(rate + 0.5),
		under and (" (its content starts near level " .. r.level .. ")") or "")
end

local function factionName(faction)
	local C = Polestar and Polestar.Codex
	local f = C and C.Faction and C.Faction(faction)
	if f and f.name then return f.name end
	if GetFactionInfoByID then
		local ok, name = pcall(GetFactionInfoByID, faction)
		if ok and name then return name end
	end
	return "Faction " .. tostring(faction)
end
G.FactionName = factionName

-- A need: { faction, name, standing, have, points, seconds }, or nil when met.
function G.Need(faction, standing)
	local points = G.Gap(faction, standing)
	if points <= 0 then return nil end
	return { faction = faction, name = factionName(faction), standing = standing, have = G.StandingOf(faction),
		points = points, seconds = G.Seconds(points, faction) }
end

-- "Neutral with Timbermaw Hold (3,425 reputation to go)".
local function commas(n)
	local s = tostring(math.floor(n or 0))
	repeat
		local k
		s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
	until k == 0
	return s
end
function G.NeedText(need)
	local s = (STANDING_NAME[need.standing] or "?") .. " with " .. (need.name or "?")
	local points = need.faction and G.Gap(need.faction, need.standing) or need.points
	if points and points > 0 then s = s .. " (" .. commas(points) .. " reputation to go)" end
	return s
end

---------------------------------------------------------------------------
-- NPCs found hostile in play (per character, kept across sessions)
---------------------------------------------------------------------------

local function learned()
	local s = BP.Settings()
	s.hostileNpcs = s.hostileNpcs or {}
	return s.hostileNpcs
end

-- The gate an NPC puts on you now: { faction, standing } from the list, or
-- { hostile = name } when you found it hostile, or nil.
function G.NpcGate(npcId)
	if not npcId then return nil end
	local g = G.NPCS[npcId]
	if g then return { faction = g[1], standing = g[2] } end
	local seen = learned()[npcId]
	if seen then return { hostile = seen.name or ("NPC " .. npcId) } end
	return nil
end

-- A quest's own gates: the Codex's standing, its givers' and its turn-in's.
-- -> list of needs (unmet only), and the name of a hostile NPC it needs.
-- With several givers, one who'll deal with you is enough.
function G.QuestGates(q)
	local needs, hostile = {}, nil
	if type(q) ~= "table" then return needs, nil end
	local function addNeed(faction, standing)
		local n = G.Need(faction, standing)
		if n then needs[#needs + 1] = n end
	end
	if q.repFaction and q.repStanding then addNeed(q.repFaction, q.repStanding) end
	-- A standing the data leaves out (Forever.lua's QUEST_REP: the Armaments of Battle).
	local fix = q.id and BP.Forever and BP.Forever.QUEST_REP and BP.Forever.QUEST_REP[q.id]
	if fix then addNeed(fix[1], fix[2]) end
	for _, ends in ipairs({ q.start, q["end"] }) do
		local list = type(ends) == "table" and ends.npc or nil
		local other = type(ends) == "table" and ((ends.object and #ends.object > 0) or (ends.item and #ends.item > 0))
		if type(list) == "table" and #list > 0 and not other then
			local best -- the easiest of its NPCs
			for _, id in ipairs(list) do
				local g = G.NpcGate(id)
				local cost
				if not g then cost = 0
				elseif g.hostile then cost = math.huge
				else cost = G.Gap(g.faction, g.standing) end
				if not best or cost < best.cost then best = { cost = cost, g = g } end
			end
			if best and best.cost > 0 then
				if best.g.hostile then hostile = hostile or best.g.hostile
				else addNeed(best.g.faction, best.g.standing) end
			end
		end
	end
	return needs, hostile
end

-- Merge needs: one per faction, the highest standing.
function G.Merge(into, needs)
	for _, n in ipairs(needs or {}) do
		local found
		for _, m in ipairs(into) do
			if m.faction == n.faction then found = m; break end
		end
		if not found then into[#into + 1] = n
		elseif n.standing > found.standing then
			for k, v in pairs(n) do found[k] = v end
		end
	end
	return into
end

-- Is quest q (on its own, its chain done) blocked for you now? -> need text
-- or hostile text, or nil. For the zone list: quests you could go and take.
function G.QuestBlocked(q)
	local C = Polestar and Polestar.Codex
	local rec = type(q) == "table" and q or (C and C.Quest and C.Quest(q))
	if not rec then return nil end
	local needs, hostile = G.QuestGates(rec)
	if hostile then return hostile .. " is hostile to you" end
	if needs[1] then return "Needs " .. G.NeedText(needs[1]) end
	return nil
end

-- Quests new in Forever (ids from 80000): what they need beyond level and
-- earlier quests isn't in any data BiS Path can read. One whose giver or
-- turn-in NPC has no side in the Codex (Ekkal is "AH"; the Blackmaw have
-- none) may well be gated: say so, rather than call it easy.
G.NEW_QUESTS = 80000
function G.Unverified(q)
	local C = Polestar and Polestar.Codex
	if type(q) ~= "table" or (q.id or 0) < G.NEW_QUESTS or not (C and C.Npc) then return false end
	for _, ends in ipairs({ q.start, q["end"] }) do
		for _, id in ipairs(type(ends) == "table" and ends.npc or {}) do
			local npc = C.Npc(id)
			if npc and not npc.faction and not G.NPCS[id] then return true end
		end
	end
	return false
end

---------------------------------------------------------------------------
-- Learning: a pick's quest NPC that turns out hostile
---------------------------------------------------------------------------

-- NPCs that give or take a quest in any pick's chain (the Optimizer adds them).
G.Watch = {}

local function npcIdOf(unit)
	local guid = UnitGUID and BP.Known(UnitGUID(unit))
	if type(guid) ~= "string" then return nil end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind ~= "Creature" then return nil end
	return tonumber(id)
end

local function changed()
	if BP.ClearChainCache then BP.ClearChainCache() end
	if BP.Zone and BP.Zone.Clear then BP.Zone.Clear() end
	if BP.Tracker and BP.Tracker.Refresh then pcall(BP.Tracker.Refresh) end
end

function G.Check(unit)
	local id = npcIdOf(unit)
	if not id or not G.Watch[id] or G.NPCS[id] then return end
	if UnitIsPlayer and BP.Known(UnitIsPlayer(unit)) then return end
	local reaction = UnitReaction and BP.Known(UnitReaction("player", unit))
	if type(reaction) ~= "number" then return end
	local seen = learned()
	local name = UnitName and BP.Known(UnitName(unit)) or ("NPC " .. id)
	if reaction <= 3 and not seen[id] then
		seen[id] = { name = name, at = time and time() or nil }
		BP.Note(name .. " won't deal with you (hostile): picks whose quests need " .. name
			.. " are left out until that changes. Optimize again to re-plan.", true)
		changed()
	elseif reaction >= 4 and seen[id] then
		seen[id] = nil
		BP.Note(name .. " will deal with you now: Optimize again to count their quests.", true)
		changed()
	end
end

-- Standings your plan waits on: say when one is reached.
local reached = {}
function G.CheckReached()
	local plan = BP.LastPlan
	for _, e in ipairs(plan and plan.slots or {}) do
		for _, need in ipairs(e.src and e.src.repNeeds or {}) do
			local key = tostring(need.faction) .. ":" .. tostring(need.standing)
			if need.faction and not reached[key] and G.Gap(need.faction, need.standing) <= 0 then
				reached[key] = true
				local item = e.pick and e.pick.id
				local name = item and C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(item)
				BP.Note((STANDING_NAME[need.standing] or "?") .. " with " .. (need.name or "?") .. ": "
					.. (name or "a pick") .. " is open now. Optimize again to re-plan.", true)
				changed()
			end
		end
	end
end

BP.On("LOGIN", function()
	local f = CreateFrame("Frame")
	for _, e in ipairs({ "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "UPDATE_FACTION" }) do
		pcall(f.RegisterEvent, f, e)
	end
	f:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_TARGET_CHANGED" then pcall(G.Check, "target")
		elseif event == "UPDATE_MOUSEOVER_UNIT" then pcall(G.Check, "mouseover")
		elseif event == "UPDATE_FACTION" then pcall(G.CheckReached) end
	end)
	-- Standings already reached at login aren't news.
	for _, e in ipairs(BP.LastPlan and BP.LastPlan.slots or {}) do
		for _, need in ipairs(e.src and e.src.repNeeds or {}) do
			if need.faction and G.Gap(need.faction, need.standing) <= 0 then
				reached[tostring(need.faction) .. ":" .. tostring(need.standing)] = true
			end
		end
	end
end)
