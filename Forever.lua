-- What WoW: Forever really is, where Polestar's data (built from Classic
-- databases and recordings) says otherwise: our own cache, like the
-- reputation one. Each fix names where it comes from. A merchant window you
-- open still has the last word on prices (Optimizer.lua's BP.ReadMerchant).
--
--   Not in Forever: raids and world bosses Forever doesn't have (Molten
--     Core, Blackwing Lair, Zul'Gurub, both Ahn'Qirajs, Naxxramas; the world
--     bosses, inactive), and Darkmoon Card trinkets (decks can't be turned
--     in yet): never planned, never BiS.
--   Tier 0.5: each piece of Forever's T0.5 sets from its class's chain
--     quest (An Earnest Proposition .. Saving the Best for Last), not the
--     100 gold "vendor" Deliana, Mokvar and the city guards are in the data.
--   Reputation gates the data lacks (Darkspear Raiders, Barkskin Burrow).
--
-- Sources (2026-12-09): warcraft.wiki.gg/wiki/World_of_Warcraft:_Forever (raids);
-- warcraftmaps.com/guides/world-bosses (world bosses inactive);
-- warcrafttavern.com/forever/guides/darkmoon-faire (decks not turned in yet);
-- conquestcapped.com/guides/wow-forever/wow-forever-darkspear-islands-reputation,
-- .../wow-forever-barkskin-burrow-reputation; wowhead.com/forever (vendor data);
-- Polestar's quest data for the T0.5 chain (tools/gen_forever_t05.py).
local _, ns = ...
local BP = ns.BP

local F = {}
BP.Forever = F

F.GONE_INSTANCES = {
	["molten-core"] = true, ["blackwing-lair"] = true, ["zulgurub"] = true,
	["ruins-of-ahnqiraj"] = true, ["ahnqiraj-temple"] = true, ["naxxramas"] = true,
}
-- World bosses: in the client, not spawned (Azuregos, Kazzak, Thunderaan, the Emerald Dragons).
F.GONE_NPCS = { [6109] = true, [12397] = true, [14435] = true, [14887] = true, [14888] = true, [14889] = true, [14890] = true,
	-- Gahz'ranka: Zul'Gurub's fishing boss, which Polestar's data files under
	-- Zul'Farrak (Foror's Eyepatch came up as Zul'Farrak loot).
	[15114] = true }
-- Enchanting materials, which come from disenchanting gear (and the Auction
-- House): never gone, whatever drops Polestar lists for them. Polestar's data
-- has no disenchanting, so a raid drop it lists (Greater Eternal Essence's,
-- from raids Forever lacks) left them looking unobtainable, and The
-- Ectoplasmic Distiller (4 of them) took Tier 0.5's stages 2 to 4 with it.
-- Classic's essences, dusts, shards and the Nexus Crystal.
F.DISENCHANT = {
	[10938] = true, [10939] = true, [10998] = true, [11082] = true, [11134] = true, [11135] = true, [11174] = true, [11175] = true,
	[16202] = true, [16203] = true, -- Lesser and Greater Eternal Essence
	[10940] = true, [11083] = true, [11137] = true, [11176] = true, [16204] = true, -- dusts: Strange .. Illusion
	[10978] = true, [11084] = true, [11138] = true, [11139] = true, [11177] = true, [11178] = true, [14343] = true, [14344] = true, -- shards
	[20725] = true, -- Nexus Crystal
}
-- Quests Forever doesn't have: none confirmed yet. Add one only with a source that checked it in game.
F.GONE_QUESTS = {}
-- Darkmoon Card trinkets: Heroism, Blue Dragon, Maelstrom, Twisting Nether.
F.GONE_ITEMS = { [19287] = true, [19288] = true, [19289] = true, [19290] = true }
-- Reputations whose rewards came from raids Forever lacks: Brood of
-- Nozdormu (Ahn'Qiraj), Zandalar Tribe (Zul'Gurub), Hydraxian Waterlords (Molten Core).
F.GONE_FACTIONS = { [910] = true, [270] = true, [749] = true }
-- Season of Discovery stock still in the client: the Scarlet Quartermaster
-- (all of it: the Scarlet Enclave's Inquisition sets and the rest) and Leonid
-- Barthalomew's new ids (his Argent Dawn wares stay).
F.GONE_VENDORS = { [240248] = "all", [11036] = "new" }
-- Classic's item ids end below this; Season of Discovery's and Forever's start above.
F.CLASSIC_MAX = 200000

-- Forever's Tier 1 sets (Glory, Justice, Grovekeeper, Wildstalker, Manaflare,
-- Conviction, Grimstitch, Spiritcaller, Demonheart; the game's item set table, and
-- the crafted copies of the same name):
-- raid content, crafted ones too, as their recipes and crafts take Malleable
-- Essence of Nature, which only disenchanting Hyjal Summit or Barrow Deeps loot gives.
F.RAID_ITEMS = { [273892] = true, [273893] = true, [273894] = true, [273895] = true, [273900] = true, [273901] = true, [273902] = true, [273903] = true, [273908] = true, [273909] = true, [273910] = true, [273911] = true, [273912] = true, [273913] = true, [273914] = true, [273915] = true, [273916] = true, [273917] = true, [273918] = true, [273919] = true, [273920] = true, [273921] = true, [273922] = true, [273923] = true, [273924] = true, [273925] = true, [273926] = true, [273927] = true, [273932] = true, [273933] = true, [273934] = true, [273935] = true, [273936] = true, [273937] = true, [273938] = true, [273939] = true, [273940] = true, [273941] = true, [273942] = true, [273943] = true, [273944] = true, [273945] = true, [273946] = true, [273947] = true, [273948] = true, [273949] = true, [273950] = true, [273951] = true, [276538] = true, [276539] = true, [276540] = true, [276541] = true, [280882] = true, [280883] = true, [280886] = true, [280887] = true, [280888] = true, [280889] = true, [280893] = true, [280894] = true, [280895] = true, [280896] = true, [280897] = true, [280898] = true, [280899] = true, [280900] = true, [280901] = true, [280902] = true, [280903] = true, [280904] = true, [280905] = true, [280906] = true, [280907] = true, [280908] = true, [280909] = true, [280910] = true, [280912] = true, [280913] = true, [280914] = true, [280915] = true, [280917] = true, [280918] = true, [280919] = true, [280920] = true, [280921] = true, [280922] = true, [280923] = true, [280924] = true, [280925] = true, [280926] = true, [280927] = true, [280928] = true, [280929] = true, [280930] = true, [280931] = true, [280932] = true, [280933] = true, [280934] = true, [280935] = true, [280936] = true, [280937] = true, [280938] = true, [280939] = true, [280940] = true, [280941] = true, [280942] = true, [280944] = true, [280945] = true, [280947] = true, [280949] = true, [280950] = true, [280951] = true, [280952] = true, [280953] = true, [280954] = true, [280955] = true, [280956] = true, [280957] = true, [280958] = true, [280959] = true, [280960] = true, [280961] = true, [280962] = true, [280963] = true, [280965] = true, [280967] = true, [280971] = true, [280974] = true, [280976] = true, [280977] = true, [280986] = true, [280987] = true, [280988] = true, [280989] = true, [280990] = true, [280991] = true, [280992] = true, [280993] = true, [280994] = true, [280995] = true, [280996] = true, [280997] = true, [280998] = true, [280999] = true, [281000] = true, [281001] = true, [281002] = true, [281003] = true }

F.GONE_WHY = {
	instance = "not in Forever (no Molten Core, Blackwing Lair, Zul'Gurub, Ahn'Qiraj or Naxxramas)",
	npc = "not in Forever yet (world bosses aren't spawned)",
	item = "not in Forever yet (Darkmoon decks can't be turned in)",
}

-- Gold a quest takes at its hand-in (Polestar's quest records carry its
-- items, not its gold): Tier 0.5's chain, from the quests' own text.
F.QUEST_GOLD = { [8921] = 400000 } -- The Ectoplasmic Distiller: 40g
for _, q in ipairs({ 84147, 84148, 84149, 84150, 84151, 84152, 84153, 84154, 84155, 84156, 84157,
	84158, 84159, 84160, 84161, 84162, 97411, 97447 }) do
	F.QUEST_GOLD[q] = 200000 -- An Earnest Proposition: 20g
end

-- Keys and attunements: what locks an instance (or its inner part) on
-- Forever, the key, who needs one, and the quest that gives it ({ A, H }:
-- its last quest; Polestar's chain progress has the steps before it).
-- sure = false: Classic needs it, Forever hasn't confirmed it yet.
-- Sources (2026-12-09): warcraftmaps.com/guides/dungeon-keys-and-attunements
-- (Onyxia confirmed by Blizzard; Seal of Ascension and a Scholomance key
-- not confirmed); conquestcapped.com/guides/wow-forever/wow-forever-attunements;
-- bald.gg/wow-forever/blog/wow-forever-attunements (Dalaran's Sewer Key).
F.KEYS = {
	["onyxias-lair"] = { item = 16309, name = "Drakefire Amulet", who = "each", sure = true, quest = { A = 6502, H = 6602 },
		why = "The raid's door: every raider needs a Drakefire Amulet in their bags.",
		note = "Both chains end with General Drakkisath in Upper Blackrock Spire, so a Seal of Ascension comes first." },
	["blackrock-spire"] = { item = 12344, name = "Seal of Ascension", who = "group", sure = false, quest = { A = 4743, H = 4743 },
		part = "Upper Blackrock Spire",
		bosses = { ["Pyroguard Emberseer"] = true, ["Solakar Flamewreath"] = true, ["Jed Runewatcher"] = true, ["Goraluk Anvilcrack"] = true,
			["Warchief Rend Blackhand"] = true, ["Gyth"] = true, ["The Beast"] = true, ["Lord Valthalak"] = true, ["General Drakkisath"] = true },
		why = "Opens the door to Upper Blackrock Spire. One player with it opens it for the group.",
		note = "Made from three gemstones from Lower Blackrock Spire's bosses, then forged at Wyrmbog in Dustwallow Marsh." },
	["scholomance"] = { item = 13704, name = "Skeleton Key", who = "group", sure = false, quest = { A = 5505, H = 5511 }, pick = 280,
		why = "Opens Scholomance's gate. One player with it opens it for the group.",
		note = "A rogue with 280 Lockpicking or a Powerful Seaforium Charge opens it too." },
	["city-of-dalaran"] = { item = 277507, name = "Dalaran Sewer Key", who = "group", sure = true, quest = { A = 92458, H = 96984 },
		why = "Opens the way into the city. One player with it opens it for the group." },
	["dire-maul"] = { item = 18249, name = "Crescent Key", who = "group", sure = true, wings = { west = true, north = true }, part = "West and North wings", pick = 275,
		why = "Opens Dire Maul's West and North wings. One player with it opens them for the group.",
		drop = "Drops from Pusillin, in the East wing: run the East wing first.",
		note = "A rogue with 275 Lockpicking or an Arcanite Skeleton Key opens them too." },
}

-- Bosses you summon, not just reach: their drops wait on what the summon
-- takes. Lord Valthalak (Upper Blackrock Spire): the Brazier of Beckoning,
-- late in the Tier 0.5 chain, after Bodley's amulet pieces (Isalien, Mor
-- Grayhoof, Kormok, Jarien and Sothos); then a hard fight for a full group.
-- step: the chain step that summons him (its title); guess: the time when
-- the chain can't be read.
F.SUMMONED = {
	["Lord Valthalak"] = { key = "summon-valthalak", name = "Lord Valthalak's summon", step = "Lord Valthalak", guess = 10 * 3600,
		have = { 22048, 22049, 22050, 22056 }, -- Lord Valthalak's Amulet, the Brazier of Beckoning: the summon is yours
		why = "Summoned in Upper Blackrock Spire with the Brazier of Beckoning, late in the Tier 0.5 chain (Bodley's amulet pieces first). A hard fight: bring a full, geared group." },
}

-- Reputation gates: item -> { faction, standing, npc }. Darkspear Raiders by
-- slot as the rest of its stock (Friendly trinkets, Honored neck/ring/cloak,
-- Revered weapons and off-hands, Exalted shoulders and gloves); Barkskin
-- Burrow's from Wowhead's vendor data (Revered weapons and off-hands, Exalted trinket).
F.GATES = {
	[272078] = { 2798, 6, 263570 }, [272082] = { 2798, 7, 263570 }, [272086] = { 2798, 7, 263570 },
	[272090] = { 2798, 7, 263570 }, [272094] = { 2798, 7, 263570 }, [272958] = { 2798, 8, 263570 },
	[274417] = { 2747, 7, 256629 }, [274418] = { 2747, 7, 256629 }, [274419] = { 2747, 7, 256629 },
	[274420] = { 2747, 7, 256629 }, [268873] = { 2747, 8, 256629 },
}

-- Quests to do with a group that the data doesn't mark elite (the game tags
-- some itself: BP.QuestElite reads that too). Paying Back the Pact and
-- Ve'han's Fall: Wowhead and warcraft.wiki.gg list them as Elite quests
-- (Blackthorne Pact elites, Ve'han Talongrasp). Heroes of Darrowshire and In
-- Dreams: the game's Elite tag (forever-db quest type 1; the quest log shows
-- ELITE on Heroes of Darrowshire, seen in play 2026-12-10).
F.ELITE_QUESTS = { [92169] = true, [92833] = true, [5168] = true, [5944] = true }

-- Quests with an elite the data calls a group's that a character of this
-- level solos: no group time. It's Dangerous to Go Alone (Blazerunner, with
-- the Silver Totem of Aquementas): soloed at 60, seen in play 2026-12-20.
F.SOLO_QUESTS = { [3962] = 58 }

-- Standings quests name in their title but the data leaves out: the Argent
-- Dawn's Armaments of Battle (Friend of the Dawn, Honored, Revered and
-- Exalted Amongst the Dawn; Quartermaster Miranda Breechlock offers none
-- below Friendly, seen in play 2026-12-10). quest -> { faction, standing }.
F.QUEST_REP = {
	[9221] = { 529, 5 }, [9222] = { 529, 5 }, [9223] = { 529, 6 }, [9224] = { 529, 6 },
	[9225] = { 529, 7 }, [9226] = { 529, 7 }, [9227] = { 529, 8 }, [9228] = { 529, 8 },
}

-- Dungeons in wings, by boss: boss NPC -> { order, wing, how you get in }.
-- From warcraft.wiki.gg (Stratholme Main Gate and Service Entrance, Dire
-- Maul, and the Scarlet Monastery Graveyard, Library, Armory and Cathedral
-- pages, read 2026-12-10), matched by NPC id since the wiki now uses newer
-- names (Willey Hopebreaker, Instructor Galford, Lord Aurius Rivendare).
-- Jarien and Sothos: Polestar's Tier 0.5 guide calls them to Balnazzar's
-- chamber, on the main gate's side.
local STRAT_LIVE = { 1, "Living side", "Main Gate: Balnazzar's" }
local STRAT_DEAD = { 2, "Undead side", "Service Entrance: the Baron's" }
local DM_E, DM_W, DM_N = { 1, "East", "Warpwood Quarter" }, { 2, "West", "Capital Gardens" }, { 3, "North", "Gordok Commons" }
local SM_G, SM_L, SM_A, SM_C = { 1, "Graveyard" }, { 2, "Library" }, { 3, "Armory" }, { 4, "Cathedral" }
F.WINGS = {
	[10393] = STRAT_LIVE, [10558] = STRAT_LIVE, [11143] = STRAT_LIVE, [10808] = STRAT_LIVE, [11032] = STRAT_LIVE,
	[10997] = STRAT_LIVE, [10811] = STRAT_LIVE, [10813] = STRAT_LIVE, [11082] = STRAT_LIVE, [11120] = STRAT_LIVE,
	[11058] = STRAT_LIVE, [10516] = STRAT_LIVE, [16101] = STRAT_LIVE, [16102] = STRAT_LIVE,
	[10436] = STRAT_DEAD, [10809] = STRAT_DEAD, [10437] = STRAT_DEAD, [10438] = STRAT_DEAD, [10435] = STRAT_DEAD,
	[10439] = STRAT_DEAD, [10440] = STRAT_DEAD, [11121] = STRAT_DEAD,
	[14354] = DM_E, [14327] = DM_E, [14349] = DM_E, [13280] = DM_E, [11490] = DM_E, [11492] = DM_E,
	[11489] = DM_W, [11467] = DM_W, [11487] = DM_W, [11488] = DM_W, [11496] = DM_W, [11486] = DM_W,
	[14326] = DM_N, [14322] = DM_N, [14321] = DM_N, [14323] = DM_N, [14325] = DM_N, [14324] = DM_N, [11501] = DM_N,
	[3983] = SM_G, [6490] = SM_G, [6488] = SM_G, [6489] = SM_G, [4543] = SM_G,
	[3974] = SM_L, [6487] = SM_L,
	[3975] = SM_A,
	[4542] = SM_C, [3976] = SM_C, [3977] = SM_C,
}

-- Dungeons in two parts by a key (F.KEYS' bosses: the ones behind its door):
-- the bosses behind it are one part, the rest the other. Blackrock Spire's
-- Upper half is behind the Seal of Ascension; Lower needs no key.
F.KEY_PARTS = {
	["blackrock-spire"] = { outside = { 1, "Lower", "no key" }, inside = { 2, "Upper", "behind the Seal of Ascension" } },
}

-- The areas inside a place in parts (the game's subzone names, as the
-- minimap shows them) -> the part's name (KEY_PARTS' and WINGS' names), only
-- counted for a part of the place you're in. Moments.PartHere reads them
-- after a floor it has learned; a name not listed falls back to the bosses
-- down. From the Classic client's area names, not yet checked on Forever;
-- names shared across a place's parts (a courtyard both sides cross) are left
-- out.
F.PART_AREAS = {
	-- Blackrock Spire
	["Hordemar City"] = "Lower", ["Mok'Doom"] = "Lower", ["Tazz'Alaor"] = "Lower", ["Skitterweb Tunnels"] = "Lower",
	["The Storehouse"] = "Lower", ["Chamber of Battle"] = "Lower",
	["Dragonspire Hall"] = "Upper", ["Hall of Binding"] = "Upper", ["The Rookery"] = "Upper", ["Hall of Blackhand"] = "Upper",
	["Blackrock Stadium"] = "Upper", ["Spire Throne"] = "Upper",
	-- Dire Maul: each wing's quarter
	["Warpwood Quarter"] = "East", ["Capital Gardens"] = "West", ["Gordok Commons"] = "North",
	-- Stratholme
	["Crusaders' Square"] = "Living side", ["The Hoard"] = "Living side", ["The Hall of Lights"] = "Living side",
	["The Scarlet Bastion"] = "Living side", ["The Crimson Throne"] = "Living side",
	["Elders' Square"] = "Undead side", ["The Gauntlet"] = "Undead side", ["Slaughter Square"] = "Undead side",
	-- Scarlet Monastery
	["Chamber of Atonement"] = "Graveyard", ["Forlorn Cloister"] = "Graveyard", ["Honor's Tomb"] = "Graveyard",
	["Huntsman's Cloister"] = "Library", ["Gallery of Treasures"] = "Library", ["Athenaeum"] = "Library",
	["Training Grounds"] = "Armory", ["Footman's Armory"] = "Armory", ["Crusader's Armory"] = "Armory", ["Hall of Champions"] = "Armory",
	["Chapel Gardens"] = "Cathedral", ["Crusader's Chapel"] = "Cathedral",
}

-- GENERATED by tools/gen_forever_t05.py from Polestar's quest data. Do not edit by hand.
BP.Forever.T05 = {
	[226772] = { A = 84163, H = 84171 },
	[226773] = { A = 84195, H = 84203 },
	[226774] = { A = 84179, H = 84187 },
	[226775] = { A = 84147, H = 84155 },
	[226776] = { A = 84195, H = 84203 },
	[226777] = { A = 84163, H = 84171 },
	[226778] = { A = 84179, H = 84187 },
	[226779] = { A = 84179, H = 84187 },
	[226780] = { A = 84163, H = 84171 },
	[226781] = { A = 84179, H = 84187 },
	[226782] = { A = 84147, H = 84155 },
	[226783] = { A = 84195, H = 84203 },
	[226784] = { A = 84163, H = 84171 },
	[226785] = { A = 84179, H = 84187 },
	[226786] = { A = 84195, H = 84203 },
	[226787] = { A = 84179, H = 84187 },
	[226788] = { A = 84147, H = 84155 },
	[226789] = { A = 84163, H = 84171 },
	[226790] = { A = 84179, H = 84187 },
	[226791] = { A = 84179, H = 84187 },
	[226792] = { A = 84195, H = 84203 },
	[226793] = { A = 84163, H = 84171 },
	[226794] = { A = 84179, H = 84187 },
	[226795] = { A = 84195, H = 84203 },
	[226796] = { A = 84147, H = 84155 },
	[226797] = { A = 84163, H = 84171 },
	[226798] = { A = 84179, H = 84187 },
	[226799] = { A = 84179, H = 84187 },
	[226801] = { A = 84195, H = 84203 },
	[226802] = { A = 84163, H = 84171 },
	[226803] = { A = 84179, H = 84187 },
	[226804] = { A = 84195, H = 84203 },
	[226825] = { A = 84200, H = 84207 },
	[226826] = { A = 84184, H = 84191 },
	[226827] = { A = 84184, H = 84191 },
	[226828] = { A = 84168, H = 84175 },
	[226829] = { A = 84200, H = 84207 },
	[226830] = { A = 84152, H = 84159 },
	[226831] = { A = 84184, H = 84191 },
	[226832] = { A = 84168, H = 84175 },
	[226857] = { A = 84186, H = 84194 },
	[226858] = { A = 84186, H = 84194 },
	[226859] = { A = 84186, H = 84194 },
	[226860] = { A = 84202, H = 84210 },
	[226861] = { A = 84170, H = 84178 },
	[226862] = { A = 84202, H = 84210 },
	[226863] = { A = 84154, H = 84162 },
	[226864] = { A = 84170, H = 84178 },
	[226865] = { A = 84154, H = 84162 },
	[226866] = { A = 84170, H = 84178 },
	[226867] = { A = 84186, H = 84194 },
	[226868] = { A = 84186, H = 84194 },
	[226869] = { A = 84202, H = 84210 },
	[226870] = { A = 84170, H = 84178 },
	[226871] = { A = 84186, H = 84194 },
	[226872] = { A = 84202, H = 84210 },
	[226881] = { A = 84180, H = 84188 },
	[226882] = { A = 84180, H = 84188 },
	[226883] = { A = 84164, H = 84172 },
	[226884] = { A = 84180, H = 84188 },
	[226885] = { A = 84148, H = 84156 },
	[226886] = { A = 84196, H = 84204 },
	[226887] = { A = 84196, H = 84204 },
	[226888] = { A = 84164, H = 84172 },
	[226905] = { A = 84169, H = 84177 },
	[226906] = { A = 84201, H = 84209 },
	[226907] = { A = 84153, H = 84161 },
	[226908] = { A = 84185, H = 84193 },
	[226909] = { A = 84201, H = 84209 },
	[226910] = { A = 84185, H = 84193 },
	[226911] = { A = 84169, H = 84177 },
	[226912] = { A = 84185, H = 84193 },
	[226929] = { A = 84149, H = 84157 },
	[226930] = { A = 84165, H = 84173 },
	[226931] = { A = 84181, H = 84189 },
	[226932] = { A = 84197, H = 84205 },
	[226933] = { A = 84181, H = 84189 },
	[226934] = { A = 84165, H = 84173 },
	[226935] = { A = 84197, H = 84205 },
	[226936] = { A = 84181, H = 84189 },
	[226945] = { A = 84199, H = 84206 },
	[226946] = { A = 84183, H = 84190 },
	[226947] = { A = 84199, H = 84206 },
	[226948] = { A = 84167, H = 84174 },
	[226949] = { A = 84151, H = 84158 },
	[226950] = { A = 84167, H = 84174 },
	[226951] = { A = 84183, H = 84190 },
	[226952] = { A = 84183, H = 84190 },
	[226953] = { A = 84151, H = 84158 },
	[226954] = { A = 84167, H = 84174 },
	[226955] = { A = 84183, H = 84190 },
	[226956] = { A = 84183, H = 84190 },
	[226957] = { A = 84199, H = 84206 },
	[226958] = { A = 84167, H = 84174 },
	[226959] = { A = 84183, H = 84190 },
	[226960] = { A = 84199, H = 84206 },
	[226969] = { A = 84182, H = 97413 },
	[226970] = { A = 84150, H = 97411 },
	[226971] = { A = 84166, H = 97412 },
	[226972] = { A = 84182, H = 97413 },
	[226973] = { A = 84198, H = 97414 },
	[226974] = { A = 84182, H = 97413 },
	[226975] = { A = 84166, H = 97412 },
	[226976] = { A = 84198, H = 97414 },
	[226977] = { A = 84150, H = 97411 },
	[226978] = { A = 84166, H = 97412 },
	[226979] = { A = 84182, H = 97413 },
	[226980] = { A = 84182, H = 97413 },
	[226981] = { A = 84198, H = 97414 },
	[226982] = { A = 84166, H = 97412 },
	[226983] = { A = 84182, H = 97413 },
	[226984] = { A = 84198, H = 97414 },
	[226985] = { A = 84150, H = 97411 },
	[226986] = { A = 84166, H = 97412 },
	[226987] = { A = 84182, H = 97413 },
	[226988] = { A = 84182, H = 97413 },
	[226989] = { A = 84198, H = 97414 },
	[226990] = { A = 84166, H = 97412 },
	[226991] = { A = 84182, H = 97413 },
	[226992] = { A = 84198, H = 97414 },
	[227001] = { A = 97447, H = 84160 },
	[227002] = { A = 97450, H = 84208 },
	[227003] = { A = 97449, H = 84192 },
	[227004] = { A = 97450, H = 84208 },
	[227005] = { A = 97449, H = 84192 },
	[227006] = { A = 97448, H = 84176 },
	[227007] = { A = 97449, H = 84192 },
	[227008] = { A = 97448, H = 84176 },
	[227009] = { A = 97447, H = 84160 },
	[227010] = { A = 97448, H = 84176 },
	[227011] = { A = 97449, H = 84192 },
	[227012] = { A = 97449, H = 84192 },
	[227013] = { A = 97450, H = 84208 },
	[227014] = { A = 97448, H = 84176 },
	[227015] = { A = 97449, H = 84192 },
	[227016] = { A = 97450, H = 84208 },
	[227017] = { A = 97447, H = 84160 },
	[227018] = { A = 97448, H = 84176 },
	[227019] = { A = 97449, H = 84192 },
	[227020] = { A = 97449, H = 84192 },
	[227021] = { A = 97450, H = 84208 },
	[227022] = { A = 97448, H = 84176 },
	[227023] = { A = 97449, H = 84192 },
	[227024] = { A = 97450, H = 84208 },
	[227359] = { A = 84179, H = 84187 },
	[227360] = { A = 84179, H = 84187 },
	[227361] = { A = 84179, H = 84187 },
	[227365] = { A = 84179, H = 84187 },
	[227368] = { A = 84182, H = 97413 },
	[227369] = { A = 84182, H = 97413 },
	[227370] = { A = 84182, H = 97413 },
	[227371] = { A = 84183, H = 84190 },
	[227372] = { A = 84183, H = 84190 },
	[227375] = { A = 97449, H = 84192 },
	[227376] = { A = 97449, H = 84192 },
	[227377] = { A = 97449, H = 84192 },
	[227381] = { A = 84186, H = 84194 },
	[227382] = { A = 84186, H = 84194 },
	[227383] = { A = 84195, H = 84203 },
	[227384] = { A = 84195, H = 84203 },
	[227385] = { A = 84195, H = 84203 },
	[227387] = { A = 84195, H = 84203 },
	[227390] = { A = 84198, H = 97414 },
	[227391] = { A = 84198, H = 97414 },
	[227392] = { A = 84198, H = 97414 },
	[227393] = { A = 84199, H = 84206 },
	[227394] = { A = 84199, H = 84206 },
	[227397] = { A = 97450, H = 84208 },
	[227398] = { A = 97450, H = 84208 },
	[227399] = { A = 97450, H = 84208 },
	[227403] = { A = 84202, H = 84210 },
	[227404] = { A = 84202, H = 84210 },
}

local held = {} -- patched records, held so Polestar's weak cache keeps them

local function codex() return Polestar and Polestar.Codex end

-- A source Forever doesn't have: which of GONE_WHY, or nil.
function F.Gone(src)
	if type(src) ~= "table" then return nil end
	if src.instance and F.GONE_INSTANCES[src.instance] then return "instance" end
	if src.npc then
		if F.GONE_NPCS[src.npc] then return "npc" end
		local C = codex()
		local ok, n = pcall(function() return C and C.Npc(src.npc) end)
		if ok and n and n.instance and F.GONE_INSTANCES[n.instance] then return "instance" end
	end
	-- A chest in a raid Forever lacks (the Four Horsemen's, the Cache of the
	-- Firelord): its loot is that raid's.
	if src.object then
		local C = codex()
		local ok, o = pcall(function() return C and C.Object and C.Object(src.object) end)
		if ok and o and o.instance and F.GONE_INSTANCES[o.instance] then return "instance" end
	end
	return nil
end

function F.InstanceGone(key) return key ~= nil and F.GONE_INSTANCES[key] or false end

local function itemLevel(id)
	local IDB = Polestar and Polestar.ItemDB
	local ok, it = pcall(function() return IDB and IDB.Get and IDB.Get(id) end)
	return ok and it and it.ilvl or 0
end

-- A source of this item Forever doesn't have, beyond F.Gone's places:
-- Season of Discovery stock, a raid's reputation, Classic's PvP rank gear
-- (Forever sells its own Premier gear, ids 270000 and up).
local function goneFor(id, s)
	if F.Gone(s) then return true end
	local classic = id < F.CLASSIC_MAX
	if s.type == "vendor" then
		local v = F.GONE_VENDORS[s.npc]
		if v == "all" or (v == "new" and not classic) then return true end
		if classic and BP.PVP_VENDORS and BP.PVP_VENDORS[s.npc] then return true end
	elseif s.type == "rep" then
		if F.GONE_FACTIONS[s.faction] then return true end
		local lv = itemLevel(id)
		if s.faction == 529 and lv >= 80 then return true end -- Argent Dawn: Naxxramas's Tier 3
		if s.faction == 609 and classic and lv >= 70 then return true end -- Cenarion Circle: Ahn'Qiraj's
	elseif s.type == "pvp" and classic then
		return true
	elseif s.type == "craft" and s.spell and F.CraftGone(s.spell) then
		return true
	elseif s.type == "quest" and s.quest and F.GONE_QUESTS[s.quest] then
		return true
	end
	return false
end
F.GoneFor = goneFor

-- A craft no one can learn on Forever: no trainer teaches it, and every
-- pattern for it comes from content Forever lacks (Bloodvine Vest: the
-- Zandalar Tribe's, from Zul'Gurub). Unknown either way: not gone.
local craftCache = {}
function F.CraftGone(spell)
	if craftCache[spell] ~= nil then return craftCache[spell] end
	craftCache[spell] = false -- (a loop back to it: not gone on that account)
	local C = codex()
	local okT, trainers = pcall(function() return C and C.RecipeTrainers and C.RecipeTrainers(spell) end)
	local okI, items = pcall(function() return C and C.RecipeItems and C.RecipeItems(spell) end)
	local gone = false
	if not (okT and trainers and #trainers > 0) and okI and items and #items > 0 then
		gone = true
		for _, it in ipairs(items) do
			if not F.ItemGone(it) then gone = false; break end
		end
	end
	craftCache[spell] = gone
	return gone
end

-- The item's Codex record, Forever's truth put in (once; kept): sources
-- Forever lacks out, the T0.5 chain quests in for the "vendors", missing
-- reputation gates added. Returns the record (nil: the Codex has none).
function F.Patch(id)
	local C = codex()
	if not (C and C.Item and id) then return nil end
	local ok, rec = pcall(C.Item, id)
	if not (ok and type(rec) == "table") then return nil end
	if rec.bpForever then return rec end
	local out, removed = {}, 0
	if not F.GONE_ITEMS[id] then
		local t05 = F.T05[id]
		-- A faction Forever lacks: its quartermaster's plain vendor row for the
		-- item goes too (Rin'wosho sells Zandalar patterns both ways).
		local goneNpc = {}
		for _, s in ipairs(rec.sources or {}) do
			if s.type == "rep" and s.npc and F.GONE_FACTIONS[s.faction] then goneNpc[s.npc] = true end
		end
		for _, s in ipairs(rec.sources or {}) do
			if goneFor(id, s) or (s.type == "vendor" and goneNpc[s.npc]) then removed = removed + 1
			elseif not (t05 and s.type == "vendor") then out[#out + 1] = s end
		end
		if t05 then
			if t05.A then out[#out + 1] = { type = "quest", quest = t05.A } end
			if t05.H then out[#out + 1] = { type = "quest", quest = t05.H } end
		end
		local gate = F.GATES[id]
		if gate then
			local has = false
			for _, s in ipairs(out) do if s.type == "rep" and s.faction == gate[1] then has = true end end
			if not has then out[#out + 1] = { type = "rep", faction = gate[1], standing = gate[2], npc = gate[3] } end
		end
	end
	rec.bpRemoved = removed
	rec.sources, rec.bpForever = out, true
	rec.bpGone = F.GONE_ITEMS[id] and "item" or nil
	held[id] = rec
	return rec
end

-- An NPC only content Forever lacks has (a raid boss of Molten Core).
function F.NpcGone(npc) return F.Gone({ npc = npc }) ~= nil end

-- An item Forever doesn't give: left out (a Darkmoon Card), every source it
-- had was content Forever lacks (the Head of Nefarian), or all it has left
-- are quests that need such an item (the Bronze Dragonflight signets, each
-- the last one's upgrade, back to Ahn'Qiraj). A few steps back at most.
local goneCache = {}
local questGone
local function itemGone(id, depth)
	if F.DISENCHANT[id] then return false end
	local rec = F.Patch(id)
	if not rec then return false end
	if rec.bpGone ~= nil then return true end
	if #rec.sources == 0 then return (rec.bpRemoved or 0) > 0 end
	if depth >= 4 then return false end
	for _, s in ipairs(rec.sources) do
		if s.type ~= "quest" or not questGone(s.quest, depth + 1) then return false end
	end
	return true
end
-- A quest that starts from, asks for, or kills something Forever lacks, or
-- wants a reputation it lacks.
questGone = function(q, depth)
	local key = tostring(q)
	if goneCache[key] ~= nil then return goneCache[key] end
	goneCache[key] = false -- (a loop back to it: not gone on that account)
	local C = codex()
	local ok, rec = pcall(function() return C and C.Quest(q) end)
	local gone = false
	if F.GONE_QUESTS[tonumber(q) or q] then gone = true end
	if ok and rec then
		-- Gated on a reputation Forever lacks (Brood of Nozdormu's signet quests).
		if rec.repFaction and F.GONE_FACTIONS[rec.repFaction] then gone = true end
		for _, it in ipairs(type(rec.start) == "table" and rec.start.item or {}) do
			if itemGone(it, depth) then gone = true end
		end
		for _, o in ipairs(rec.objectives or {}) do
			if (o.type == "kill" and F.NpcGone(o.id)) or (o.type == "item" and itemGone(o.id, depth)) then gone = true end
		end
	end
	goneCache[key] = gone
	return gone
end
function F.ItemGone(id) return itemGone(id, 0) end
function F.QuestGone(q) return questGone(q, 0) end

-- Polestar's sources for an item with Forever's fixes in: the one way BiS
-- Path asks (the optimizer, the route, the tracker).
function BP.ItemSources(id, direct)
	-- Raid loot Polestar lacks, from FLBiS's answers (RaidLoot.lua).
	if BP.RaidLoot and BP.RaidLoot.Has(id) then return BP.RaidLoot.Rows(id) end
	local L = Polestar and Polestar.Lookup
	if not (L and L.Sources) then return {} end
	F.Patch(id)
	local ok, rows = pcall(L.Sources, "item", id, direct)
	rows = ok and rows or {}
	-- Bind on equip and seen at the Auction House (Polestar's searches or
	-- Auctionator's scans): a buy, a raid's or world drop's BoE too.
	local K, M = Polestar and Polestar.Compat, Polestar and Polestar.Materials
	local okB, bind = pcall(K and K.ItemBinding or function() end, id)
	local okP, price = false, nil
	if okB and bind == 2 then okP, price = pcall(M and M.Price or function() end, id, 1) end
	if okP and type(price) == "number" and price > 0 then
		local out = {}
		for i, r in ipairs(rows) do out[i] = r end
		out[#out + 1] = { type = "auction", label = "Auction House", effort = BP.AUCTION_SECONDS or 600, price = price, src = {}, guideable = false }
		rows = out
	end
	return rows
end

-- Codex has been reloaded (a record decoded anew): patch again on next ask.
function F.Forget() wipe(held); wipe(goneCache); wipe(craftCache) end
