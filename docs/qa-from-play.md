# QA from play: questions BiS Path couldn't answer

Questions a level 60 Holy/Shadow priest asked while gearing up on Forever (December 2026). Each one had to be answered outside the add-on, from Polestar's guides, Forever Leveling BiS's data or the web. Each is a gap: if BiS Path had answered it, the player would have relied on it, so every answer it gives must be right.

Each entry lists what the player asked, what the answer was and where it came from, what BiS Path should do about it, and what went wrong while answering it.

## 1. "Can I buy it on the auction house?" (bind type)

- **Asked:** whether the Devout Crown (the T0 helm the T0.5 chain wants) can be bought.
- **Answer:** no. The Crown, Robe, Skirt, Mantle and Sandals bind on pickup (boss drops). The Bracers, Belt and Gloves bind on equip and are sold on the auction house.
- **Source:** Forever Leveling BiS marks drops as `boe` at runtime.
- **What went wrong:** the first answer said "or buy it on the AH" for every piece, which was wrong. The Polestar T0.5 guide says the same for the Devout Gloves, which is correct; nothing wrong was found there.
- **Idea:** anywhere BiS Path suggests the auction house (the AH list, Checklist, item tooltips), only offer it for items that bind on equip. Say "soulbound: farm it" for the rest. Check `GetItemInfo`'s bind type (its 14th return) live rather than a table.

## 2. "Dungeon or quest?" for a vendor item paid in currency

- **Asked:** where the Drape of Recovery comes from.
- **Answer:** neither. Pix Xizzix, Undermine Trader, in Booty Bay sells it for 75 of a currency (id 3469). Neither FLBiS nor Polestar's data names the currency.
- **Found later (December 2026, from web guides; sources disagree on details):** the currency is the Tarnished Undermine Real. It drops from level 55+ dungeon bosses (not rares), once a day per boss: 3 from a dungeon's last boss, 1 from each other boss, each player loots their own. Pix's one-time "Show Me the Money!" (level 55) asks for one Real; guides say Reals looted before you take it don't count. The weekly "In Demand" satchel can also hold some. So the Pix items (Serenity Field: 75 Reals) are a dungeon grind, not a solo vendor buy.
- **Asked in play:** "are there any trinkets I can get solo?" Serenity Field (best on the Holy list) looked solo as a vendor item, but the player had about 30 of 75 Reals, and the rest only come from dungeon bosses.
- **Idea:** the vendor row should name the currency and show its icon (`C_CurrencyInfo.GetCurrencyInfo`). It should also say how to earn that currency: which quest or activity awards it, starting with Pix's own "Show Me the Money!". Group the four Pix items (Drape of Recovery, Blessed Band of Light, Serenity Field, Weakness Analyzer) as one "earn this currency" errand.

## 3. "What can I get easily, or is it all dungeons?"

- **Asked:** with the plan open, which upgrades don't need a dungeon group.
- **Answer:** scoring with the spec's weights and filtering the sources by kind, then grouped:
  - auction house (gold only)
  - vendor currency
  - PvP reputation vendors (Silverwing Sentinels / Frostwolf)
  - outdoor quest chains
  - dungeon-only
- **Idea:** a "no group needed" filter or view: upgrades per slot whose path has no dungeon or raid step. Label each with its kind (buy / vendor currency / reputation / solo quest chain) and how much it gains. That covers "what's next that I can do tonight solo".

## 4. "No money right now"

- **Asked:** what's left to do with no gold.
- **Answer:** the free upgrades from question 3, plus quests that pay gold at the level cap: quest XP turns into extra gold at 60. The reputation still needed later (Argent Dawn Honored for the Hallowed Brazier) is farmed by the same Eastern Plaguelands quests.
- **Idea:** the optimizer already has a gold budget. With the budget at 0, say "free now" and show what gold is still needed for later and what for. Running out of gold partway through a quest chain should be a visible state.

## 5. "Is that quest soloable?" (hidden group steps in quest chains)

- **Asked:** whether the Cleansed Vilebranch Icon ("Saving Sharpbeak") and the Mount Hyjal rings could be done solo, today.
- **Answer:**
  - **Saving Sharpbeak:** the end of a 7-quest chain:
    1. Witherbark Cages
    2. The Altar of Zul
    3. Thadius Grimshade
    4. Nekrum's Medallion
    5. The Divination
    6. Return to the Hinterlands
    7. Saving Sharpbeak
  - Step 4 is a Zul'Farrak dungeon drop (Nekrum Gutchewer, during the pyramid stairs event).
  - **Hyjal rings** (Work Well Done → Ring of Nature's Cycles, Return to Jereman → Jereman's Bauble): about 17 outdoor quests from "The Dying God". The Staff of the Mountain needs three branches done first.
  - The hard part is the Blackthorne camps. Paying Back the Pact and Ve'han's Fall are elite quests, the camps hold elite Outrunners, Priests and a Courier, and Ghansurok (61 elite) roams the ridge. Using the Staff of the Mountain on Ve'han makes him a normal mob (Wowhead; a user comment says it isn't a group quest).
- **What went wrong:** Sharpbeak was first called "solo, today" before its prerequisite chain was checked. Every step of a quest-reward item's chain has to be walked before calling it solo.
- **Idea:** for a quest-reward item, walk the whole prerequisite chain (Polestar/forever-db `quest_prereq` has it) and flag:
  - any step that needs a dungeon drop
  - any step marked elite or group
  - how many quests it takes
  - which steps are already done (`C_QuestLog.IsQuestFlaggedCompleted`)

### Data gap found in play

- The Quests tab showed Return to Jereman as "Solo", with "Paying Back the Pact" next.
- Polestar's data doesn't mark the Blackthorne Pact mobs or Ve'han Talongrasp as elite, so the elite check can't see them.
- Needs a Forever correction: either Polestar's forever-db, or a short BiS Path table of elite steps with a source.

### "Miranda has no quests for me" (Superior Armaments of Battle)

- **What the Quests tab showed:** "Superior Armaments of Battle – Friend of the Dawn": Band of Piety, ~10 h, Solo.
- **What was missed, part 1:** the quest's title names its gate. Friend / Honored / Revered / Exalted Amongst the Dawn mean that Argent Dawn standing. Below Friendly, Quartermaster Miranda Breechlock offers nothing.
- **What was missed, part 2:** it's a repeatable turn-in of 30 Insignia of the Dawn and 30 Insignia of the Crusade (forever-db `quest_objective`). The insignia aren't drops. Each comes from one Argent Dawn resource turn-in (forever-db `quest_reward`): 30 Crypt Fiend Parts, Bone Fragments, Core of Elements, Dark Iron Scraps or Savage Fronds, a Craftsman's Writ, or a Writ of Safe Passage. The parts drop from level 55+ mobs of their kind (forever-db `item_source`). So the Friendly version is 60 turn-ins, about 1,800 parts, not a solo ~10 h. Honored, Revered and Exalted standing cut it to 20, 7 and 6 of each.
- **Asked again in play:** "If I'm Friendly with the Argent Dawn, can I get the Friend of the Dawn ring?" Yes, Friendly opens the quest. The insignia are the real cost.
- **Fix ideas:**
  - read the Armaments quests' standing from their title, or from a hand table with a source
  - when an objective item has no drop source in the data, say "unknown source", not a solo time

## 6. "I dropped a quest, why has the giver nothing?"

- **Asked:** Gryphon Master Talonaxe offered nothing. The player had dropped Nekrum's Medallion, so the chain was waiting at Thadius Grimshade in Nethergarde Keep.
- **Two causes:**
  - a dropped quest moves the next pick-up to a different NPC
  - at 60, low-level quests have no "!" unless low-level quest tracking is on
- **Idea:** for a chain in progress, show the next quest to pick up and its giver from the completed-quest flags. Note when it's below the player's level ("talk to them: low-level quests have no !").

## 7. Tier 0.5 chain questions (Polestar's guide covers most; BiS Path could point at it)

- "Which Virtuous bracer do I take?" Healer vs Shadow variant: Forever counts both toward one set, per slot.
- "Will I need more than one Arcanite Converter?" / "What's still to buy?"
- "Are we almost done spending money?" Gold steps:
  - 20g (An Earnest Proposition)
  - 40g (the Distiller)
  - 40g (Fel Elemental Rod)
  - ~120–133g Hallowed Brazier at Argent Dawn Honored
  - Materials for Anthion and Falrin. The Flask of Supreme Power comes near the end.
- "Is the Ghost Revealer step inside Stratholme?" No: Bokk, Mux, Deliana and Anthion's bridge are all outside. The first dungeon step is Dead Man's Plea (Baron run, 45-minute timer).
- "How do I get the Virtuous head?" Saving the Best for Last, the last turn-in, which needs the soulbound Devout Crown (Gandling, ~12%) and Robe (Drakkisath, ~11%).
- "Do I need the gold quests before I can get the Devout helm, chest, boots and pants?" No. The Devout pieces are plain boss drops at any time: Crown from Gandling, Robe from Drakkisath, Sandals from Maleki the Pallid, Skirt from Baron Rivendare, Mantle from Solakar Flamewreath. The gold chain only upgrades them at Deliana: Anthion's Parting Words takes the Sandals, Skirt and Mantle together, and Saving the Best for Last takes the Crown and Robe. Polestar's Forever data leaves those quests' prerequisites empty, so the chain order comes from the guides.
- **Idea:** a Devout piece in a dungeon's loot list should say "base for Virtuous X: keep it", and that the drop doesn't need the chain started.
- **Idea:** when a plan pick is a T0.5 piece, show where the player is in the chain and the next step: inside or outside a dungeon, gold due, materials. Link Polestar's `forever/class/<class>/dungeon-set-2` guide.

## 8. Already shipped from this session (0.2.29-alpha and after)

- Set bonuses counted in scores (the Virtuous Mitts ranked 5th, but are 1st for this player with the set).
- Near-ties shown as "2=".
- A pinned "Plan for" spec.
- Cenarion badges listed as quest rewards, not AH buys.
- The T0.5 shared chain time counted once.
- Unreleased:
  - gold frame on a BiS slot you already wear at its best or plan pick
  - the window reopens on the tab you last had open, after a /reload too (first built backwards, as "always Plan": the request was misread)
  - Quests tab (questions 3, 5, 7), with time, gold, dungeon and elite steps by name, chain progress, Solo and No gold filters, and Guide me for just that chain
  - dungeon and elite steps found anywhere in a quest chain (question 5)
  - zone alerts and the tracker's Here tab show chains whose next step is in the zone, with how far along they are and the time left

## 9. "Why wasn't I offered In Dreams?" (escort NPC busy)

- **Asked:** after handing in Scarlet Subterfuge to Highlord Taelan Fordring in Hearthglen, In Dreams wasn't offered. Another group was escorting Taelan at the time.
- **Answer:** the forever-db data shows In Dreams needs only Scarlet Subterfuge. What players report: the Scarlet Illusion disguise has to be active to talk to Taelan, and it breaks easily. While another group's escort is running, Taelan isn't available to anyone else. One 2019 Classic forum post says it took "at least 30 minutes" for him to come back. The level gate is unclear: a WoW Forever guide says 52, warcraft.wiki.gg says 56.
- **Sources:** warcraft.wiki.gg (In Dreams, Scarlet Subterfuge), the Blizzard forum thread "In Dreams Completion Bug", and an izoate.com WoW Forever walkthrough (December 2026, unsourced).
- **Idea:** when a chain's next step is an escort or event quest (forever-db objective kind `event`), the Quests tab and zone alerts should say "escort: the NPC may be busy with another group; wait for them to respawn" and "keep the disguise up" where a step needs a buff.

## 10. AH upgrades: random-suffix rows rated higher than the listing you hover

- **Seen:** in BiS Path's Auction House upgrades, a Holy priest's list showed Dragon Finger at +13% and Jasper Link at +31% (sorted by Upgrade). Hovering the listings showed a Dragon Finger "of the Hierophant", worth the same as the Lunar Wand's +7%, and a Jasper Link with only +5 healing, no upgrade over a 12.2-point ring.
- **Cause:** Forever's random suffixes are bonus lists in the link. The Auction House lists every roll under one bare name, and Forever Leveling BiS scores an item asked about without its roll as its best roll (its Scoring.lua). So the row's gain was the best roll's.
- **Fixed (unreleased):** such rows say "best roll: click to rate the listings" in amber; a click searches the item and each listing's roll is rated, the best real one shown with its price. Next step: search each roll (the item search results carry each listing's link) and rate the real listings.
- **Also:** the rows show only the percent, so a 1-point wand gain reads as "+13%".
- **Idea:** name each row with its suffix ("Jasper Link of Healing"), show points first ("+1.0 · 13%"), and check that the gain is judged from the listing the click opens.

## 11. Quest-only drops: "15 kills and no sword"

- **Asked:** whether the Scarlet Praetorians at Tyr's Hand drop the Brilliant Sword of Zealotry; Polestar showed 100% and 15 kills gave nothing. Later the same for the 40 Blackrock Bracers (Final Preparations): Polestar lists 80% for every Blackrock orc.
- **Answer:** both are quest items. They drop only while their quest is in your log (More Components of Importance, 8987; Final Preparations, 8994). The 100% and 80% are database placeholders. Polestar's own guide calls the sword rare, up to about 50 kills.
- **What went wrong:** the first answer assumed the player wasn't on the quest yet; they were.
- **Shipped (unreleased):** the Checklist's Tier 0.5 chain flags a quest item off its quest ("drops only while ... is in your log").
- **Idea:** a quest item's source row should say "only while on <quest>" and that the listed rate is not a real rate (Polestar marks them `quest_item`). The Dungeons tab and zone alerts should flag "you're not on the quest: it won't drop" when the quest isn't in the log.

## 12. Forever changed a chain step that the guides still list

- **Asked:** how to kill Executor Asharell for Three Kings of Flame.
- **Answer:** on Forever, Executor Asharell (summoned with the Forgotten Brazier in a Burning Steppes cave, level 62 elite, group of 5) replaces the Duke of Cynders; his Ash of Asharell replaces the Cinder of Cynders. Polestar's priest T0.5 guide still lists the Duke; its data has the NPC and item but links them to nothing (Wowhead, Forever Wiki, December 2026).
- **Idea:** when a chain step's objective item isn't in Polestar's quest data but a Forever item with a similar role is, say so. At least, BiS Path shouldn't repeat a step's text as fact when Forever data disagrees.

## 13. "Is it better than Virtuous?" (a set piece against a stronger single item)

- **Asked:** whether Desert Bloom Gloves (Armaments of War) and Robes of the Exalted (owned) beat the Virtuous Mitts and Robe.
- **Answer:** on stats, yes: +51 and +68 healing against +11 and +14. What decides it is the Virtuous set bonus lost by wearing 7 or 6 of 8. The plan couldn't show this: the Chest slot was pinned to the Virtuous Robe, so it said "nothing beats it".
- **Shipped (unreleased):** a pick that replaces a worn set piece says what it leaves; a pinned slot says "Pinned: right-click to unpin".
- **Idea:** where a non-set item beats a set piece on its own, show both sides in one line: "+54 healing, loses Virtuous (8)". A pinned slot should say "pinned" in place of "nothing beats it", with Unpin on the row.

## 14. "Pre-raid is done: what next?"

- **Asked:** with T0.5 and pre-raid BiS complete, what the tool should plan next.
- **Answer (shipped, unreleased):** an Auction content switch (BoEs seen at the AH, raid and world drops too). With Raids on, the Gear tab's target is the raid BiS.
- **Found:** Forever has no Molten Core, Blackwing Lair, Zul'Gurub, Ahn'Qiraj or Naxxramas (Forever.lua's GONE_INSTANCES): its raids are Onyxia's Lair, Hyjal Summit and Barrow Deeps, so a tier picker would offer raids that aren't there. Not built.
- **Idea (for when Forever adds them):** raids by tier (MC, Onyxia, ZG, AQ20 first; then BWL, AQ40, Naxxramas) so the first raid step isn't Naxxramas gear; attunements (Onyxia, MC, BWL) as grind-first lines like reputation.

## 15. "Eye of the Beast is BiS and I have it, so why Briarwood Reed?"

- **Asked:** for Shadow, FLBiS rates Eye of the Beast as BiS. The player owns it, but the plan's trinket was Briarwood Reed.
- **Found:** the plan picked only items whose quickest source fit the slot's effort, even ones you already own. Eye's source (the Drakkisath chain) was over Medium, so a quicker Briarwood Reed won. In the saved Shadow plan, Eye scored 23.02 and the Reed 15.
- **Shipped (unreleased):** gear you own (worn, bags, bank, gear set) counts as a source that takes no time. It's picked at any effort and marked have.
- **Asked too:** to be able to swap to any item FLBiS lists for a slot, not just the two the Gear tab shows.
- **Shipped (unreleased):** Gear's "Swap to" (right-click what you wear, or the pill in the middle). It shows the best five of each source side by side, as FLBiS lists them. A click pins one.

## 16. "Rockfury is raid gear, preraid is selected"

- **Asked:** why a pre-raid plan picked Rockfury Bracers for Shadow wrist, and Belt of the Archmage for waist.
- **Found:** Polestar has Rockfury from a Silithus quest ("Stalwart's Battlegear"), not a raid. It needs Revered with Cenarion Circle, Cenarion badges and a Mark of Remulos. The slots were on High effort, which has no time cap, so a ~55 h reputation grind was allowed. The player's experience: weeks of Western Plaguelands dungeons got them only to Revered with Argent Dawn. Reputation is much slower than a dungeon drop.
- **Shipped (unreleased):** a Rep grinds content switch, off by default. Off, anything behind Revered or higher, or more than 10 h of reputation, is left out at any effort.
- **Idea:** the reputation-time estimates look low next to "weeks for Revered with AD". Calibrate them from the player's real rep gains (the way Pace calibrates quest times).

## 17. "Is it possible to solo It's Dangerous to Go Alone?"

- **Asked:** whether the end of the Spirit of Aquementas chain needs a group. BiS Path tagged it Group because Polestar marks Blazerunner elite.
- **Answer from play:** a level 60 Shadow priest killed Blazerunner (Silver Totem of Aquementas first), with a passer-by doing about 25%.
- **Shipped (unreleased):** Forever.lua's F.SOLO_QUESTS. A quest there needs no group at or above its level (3962 at 58).
- **Idea:** let the player mark a quest "I soloed it" from the quest row, and learn from it like pace does.

## 18. "Check that this gives a good raid experience all around"

- **Found:** Forever's own raids were invisible to BiS Path. Of FLBiS's raid drops, Polestar's item data had 3 of 275 for Hyjal Summit and 1 of 116 for the Barrow Deeps. With Raids on the plan could only use Onyxia and crafts needing raid materials. Raid timing also assumed you win every drop, and the plan ignored lockouts.
- **Shipped (unreleased):** RaidLoot.lua asks FLBiS's GetSources about item IDs 220000 to 300000 once a session (by link, so FLBiS never asks the server) and plans the raid drops it knows. Also a Raid loot setting (Mine, Roll, DKP), and lockout awareness: the plan shows "saved: resets in…" and the tracker skips that raid.
- **Gaps:** FLBiS has no drop chances for these raids (10% is assumed), and its API can't list items (hence the ID probe). Below 60, raid items aren't scored (FLBiS scores exactly only at your level, and the game gives no stats to fall back on). Reputation time for raid factions uses BiS Path's generic rate, not "a raid's worth a week".
- **Idea:** ask FLBiS's author for an API that lists items (by instance or slot) and gives drop chances. The probe could then go.

## 19. "Why 97% bracers when I have BiS?" and "You're here: Dungeon blues"

- **Asked:** why the plan picked Bracers of Hope over the worn Virtuous Bracers, which FLBiS marks Best in Slot. Also why the stage strip said "You're here: Dungeon blues" with 7 of 8 Tier 0.5 pieces worn. And why the Tier 0.5 chain showed 51 of 54 steps when it was done.
- **Found:**
  - The "96% of best, #5 Wrist" was FLBiS's own tooltip line. FLBiS's BiS ranking counts the set; its gain doesn't.
  - BiS Path guessed the counts of active set bonuses upward from 2, which put Virtuous's +23 at 6 pieces, so losing the 7th looked free.
  - "You're here" took the middle worn piece.
  - The chain's Mux side steps read 0/12 because their items were handed in.
- **Shipped (unreleased):**
  - With every bonus line active, the top bonus sits at the worn count.
  - "You're here" is the highest stage 40% of worn gear has reached.
  - A chain step before a finished one counts as done, and owning a set piece in every slot finishes the chain.

## 20. "Raid 60 doesn't show the Tier 1 sets"

- **Asked:** with Raid BiS 60, the Tier 1 sets (a priest's Vestments and Raiments of Conviction) don't show.
- **Found:**
  - Forever's Tier 1 comes in two forms. Four pieces are crafted (Tailoring 300, Malleable Essence from raid loot). Six drop in Hyjal Summit, the Barrow Deeps and Onyxia's Lair.
  - The Sets tab builds its list once. A raid piece the game hadn't loaded yet had no record and was left out for good, never retried.
  - Not confirmed in game yet: whether the game gives these pieces a set id. The Sets tab needs one to group them.
- **Shipped (unreleased):**
  - A late-loading raid piece joins its set when the game loads it.
  - `/bpath sets why` reports what the Sets tab sees (records, loaded, set ids, raid sets shown). It's saved as BiSPathChar.setsCheck.
- **Asked next:** a planner for Tier 1: the item it needs first, the materials and the all-in cost.
- **Shipped (unreleased):** the Craft Tier 1 card in the Sets tab (Tier1.lua). It covers the pattern and its vendor (from Polestar), Malleable Essence of Nature and the materials (read from the pattern's tooltip), your counts, Auction House prices, the all-in gold and each piece's share. Not checked in game yet: whether the pattern tooltip on Forever has the "Requires A (n), B (n)" line the reagents are read from.
