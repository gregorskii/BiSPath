# Changelog

All notable changes to BiS Path. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [0.2.41-alpha] - 2026-12-28

### Fixed
- A plan row's right-click menu listed nothing better when the row showed an
  item you keep (your Royal Seal) while the plan's pick was another you own
  (Serenity Field from your other trinket slot). Better options are now
  measured against what the row shows, with the gain as a percent over it,
  and include that pick when it beats it.
- The Gear tab's Swap to list wasn't sorted by gain. It now opens with Best
  upgrades: the biggest gains over what you wear from every source, each
  with its source. Each source lists its best gain first, and gains show as
  a percent.
- Raid BiS 60 kept your Tier 0.5 (Virtuous) over better raid gear (Vestments
  of Conviction). Wearing 7 of 8, each Virtuous piece was credited the whole
  8-piece bonus, as if it were the only piece swapped, so every slot kept
  it. Raid BiS now credits every set the same way, its bonuses shared by its
  pieces, whatever you wear. Other plans still count what you'd lose by
  swapping one piece.
- A set's bonuses kept without their text (Vestments of Conviction kept as
  a bare "(2)", read while its pieces were half loaded, or by an older
  version) are read again. Until then the set counted no bonus at all, so a
  set with its bonuses (your Virtuous) won its slots.
- Swapping to an item didn't swap it. A pinned item you don't have showed
  as what you wear when FLBiS's gain said there was no gain (losing a worn
  set piece). It's what you chose, so it now shows as the pick to go and
  get. A pin is also planned when none of the item's sources are ones BiS
  Path uses; before, the pin was dropped without a word.
- Raid BiS marked raid picks "You have it" (Legion Commander Mantle over
  your Virtuous Mantle) because FLBiS's gain for one swap counts breaking
  your worn set. Raid BiS now compares the pick's score with your worn
  piece's, set bonuses counted the same way for both.
- Forever's Tier 1 set bonuses counted for nothing: their wording ("Increases
  Spirit by 10.", "Increases healing done by up to 26 and damage done by up
  to 9") and decimal percents ("by 1.0%") weren't read as stats. They are
  now, and bonuses kept from before are read again from their text.
- Forever's raid sets (Tier 1: Vestments of Conviction and the rest) could
  be missing from the Sets tab: a raid piece the game hadn't loaded yet when
  the list was made was left out for good. It now joins its set when the
  game loads it.

### Changed
- A Plan row's right-click menu lists every item better than the pick, up
  to six, whatever it takes (a Hyjal Summit drop weeks of runs away too),
  each with its score, how long and where. Choosing one pins it, and a pin
  is planned whatever your effort. Before, it offered only options within
  your effort, so a strong raid weapon never showed.
- A raid drop no longer reads as "~30 weeks": it's luck, shared with the
  raid. Plan rows say "raid drop · luck". The right-click menu says
  "raid drop · 12% a kill", or "chance unknown" when no data has the chance
  (most of Hyjal Summit and the Barrow Deeps). The tooltip says how the raid
  shares it (Settings > Raid loot: Mine, Roll or DKP) and the average number
  of weekly runs, noting it could drop on the first.
- "Back to the plan" in the Plan tab's view of every slot at each effort is
  a proper button now, not small text that was easy to miss.

### Added
- Craft Tier 1: a Tier 1 set in the Sets tab shows what crafting its pieces
  takes. Four pieces of each set have a crafted copy (item level 60, the
  drop is 70). The card lists the Malleable Essence of Nature and the
  profession's materials, how many you have and how many to buy, the
  patterns and their vendor, and the all-in gold from Auction House prices.
  It also shows each piece's share and whether your profession can craft
  them. The reagents are read from the pattern's tooltip in game and kept.
  The pattern's price shows once you've opened its vendor's window. The
  plan and the shopping list price crafted Tier 1 the same way.
- `/bpath why`: every slot's best candidates in the plan, each with its
  score, the set bonus share in it and where it comes from. Chat shows each
  slot's top three, and the whole list is kept with your settings for a bug
  report. `/bpath why <slot>` shows one slot.
- `/bpath sets why`: what the Sets tab knows of Forever's raid sets, in chat
  and kept with your settings, for a bug report.

## [0.2.40-alpha] - 2026-12-27

### Added
- A Daylight look, for players with Daylight UI: BiS Path's window, tracker
  and Auction House panel take Daylight UI's colours, accent, font and window
  shell, as you've set them there. With Daylight UI installed it's the look
  unless you've picked another under Settings > Look; without Daylight UI it
  isn't offered, and BiS Path draws in Dusk.

### Fixed
- In the Gear tab, a slot's BiS line could spill out under the words' box,
  over the weapon slots, when an enchant or raid line sat above it. The box
  now grows to fit.
- Random-roll gear ("of Shadow Wrath", "of the Owl") was scored as only its
  armor: Forever Leveling BiS scores an item asked about without its roll
  that way, so Tearfall Bracers on your wish list "of Shadow Wrath" counted
  for almost nothing and never made the plan or Swap to. A wish-listed item
  is now scored as the roll on your wish list, everywhere (the plan, Swap
  to, gains), and the list shows that roll's name. Only some drops are that
  roll, so the plan counts about 1 drop in 10, marked as an estimate. A
  random-roll item not on your wish list still counts only its armor: FLBiS
  has no way to ask for its best roll.

### Changed
- Swap to is a list in the Gear tab's middle, in place of your character:
  what you wear, then each source's best ten (quests, dungeons, crafted,
  raids...), each with where it comes from, its upgrade over what you wear
  and its score. Click one to pin it; Back returns to your character. The
  options are scored by Forever Leveling BiS when you open it, from up to 40
  an item slot and source, not only the few the plan itself looked at.
  (With two spec lines planned at once, it lists the plan's own options.)
- The Plan tab's right-click menu has "All options for <slot>…", which
  opens that list.
- Swapping out a worn set piece (your Tier 0.5) names the set bonus you'd
  lose, and its upgrade counts that bonus as lost.
- Release zips are named `BiSPath-<version>-forever.zip`, as other Forever
  add-ons name theirs. The folder inside is still `BiSPath`.

## [0.2.39-alpha] - 2026-12-22

### Changed
- The Auction House panel no longer opens by itself over the Auction House.
  A "BiS Path" button at the Auction House window's top-right corner opens
  it, and comes back when you close the panel. To have it open by itself
  again, choose "Opens itself" for Auction House in Settings.

### Fixed
- An error at login ("attempt to index field 'go'") when BiS Path follows
  Forever Leveling BiS's spec and that spec had changed: it planned again
  before the window was ever opened, and reached for the window's Optimize
  button. It now plans without the window.
- The Auction House panel showed gear you can't use. It checked only your
  class and armor type, so items needing a profession, a reputation or
  another class ("Classes: Mage") still showed, and so did items above your
  level. It now hides anything the game marks red on the item's tooltip:
  a level, profession, reputation or class you don't have, or an armor or
  weapon type you can't wear. Gear for the next five levels may still need
  a higher level or armor that level brings.
- The Auction House panel searched the next five levels by default, behind
  a button whose label ("+ next 5 levels") read like an action when it was
  the setting in use. It now searches your level only unless you choose
  otherwise, and the choice is two side-by-side buttons, "Your level" and
  "+ next 5 levels", with the one in use lit.

## [0.2.38-alpha] - 2026-12-21

### Added
- Forever's own raids. Hyjal Summit and the Barrow Deeps (and Onyxia's new
  loot) weren't in Polestar's item data, so BiS Path never planned them: of
  about 400 raid drops, it knew 4. Once a session it now asks Forever
  Leveling BiS about Forever's items, in the background, and plans the raid
  drops it knows: picks with Raids on, "Next, from a raid" with Raids off,
  in Swap to, in the Sets view (Forever's raid sets), and their raids'
  reputation vendors. A drop chance no data has counts as 10% a kill,
  marked as a rough estimate. Planning a spec FLBiS isn't set to (Shadow
  while FLBiS is on Holy), their stats come from the game's tooltips.
- A Raids tab (`/bpath raids`): every raid Forever has, Onyxia's Lair with its new loot, Hyjal Summit and
  the Barrow Deeps, boss by boss, with the drops that are upgrades for you
  (or only your plan's), as the dungeons show them.
- Your plan's spec against Forever Leveling BiS's: when they differ, an
  amber chip in the header ("Shadow · FLBiS on Holy"). Its tooltip says
  what that means (FLBiS scores exactly only its own spec and spec lines;
  BiS Path scores the rest by FLBiS's weights), and a click offers: plan
  for FLBiS's spec and follow it from now on, how to score yours exactly
  (add it to FLBiS's spec lines), or Optimize when the plan on show is for
  another spec. Spec's first choice is now "As FLBiS (Holy)", and a plan
  that follows FLBiS optimizes again when you change FLBiS's spec.
- Dungeons and Raids tabs: a gold BiS badge on the icon of a drop that's your BiS for
  its slot, and with Raids off, on the best raid item for a slot ("Raid
  BiS": what comes next once you raid).
- Settings: Raid loot (Mine, Roll, DKP; DKP by default). A raid drop is
  shared with the raid: of the drops you want you can count on all, about 1
  in 2, or about 1 in 3, and raid picks' weeks count that.
- Raid lockouts: a raid pick you're saved for this week says "saved: resets
  in 3 d", and the tracker moves on to something you can do now.
- Pre-raid plans show what comes next: a slot whose pre-raid best you have
  says "Next, from a raid:" with the slot's best raid item, its raid and how
  much more it gives, on the Gear tab. Swap to gets a "Raids: next" column
  with the best few. They're never picks or the BiS while Raids is off;
  pinning one plans it.

### Fixed
- Set pieces with every bonus active: the bonus counts were guessed up from
  2, so wearing 7 of 8 Virtuous put the +23 spell power bonus at 6 and
  taking the bracers off looked free; Bracers of Hope (+1.9) was suggested
  over them though FLBiS calls them BiS. The top active bonus now sits at
  the pieces you wear, so a piece of a set you're building keeps its share.
- "You're here" on the Plan's stages: the highest stage 40% of your worn
  gear has reached, not the middle piece's. Seven Tier 0.5 pieces with
  blue rings, trinkets and weapons said Dungeon blues.
- Tier 0.5 chain: a step before one that's done counts as done (Mux's
  Frozen Ectoplasm and Fel Elemental Rod, their items handed in, read
  0/12), and holding a piece of your set in every slot finishes the chain.
- "Of best" with Raids off isn't measured against raid gear.
- Quests tab: rewards that gain under 2% of what you wear are left out
  (+0.5 on a main hand), whatever Smallest upgrade is set to.
- The Plan's Raid gear step opens the Raids tab on the raid
  your raid gear drops in, not the dungeons list.

### Changed
- Dungeons, Raids and Sets are the window's own tabs, across the top,
  instead of buttons inside the Dungeons tab (`/bpath raids`, `/bpath sets`).
- The Tier 0.5 card calls the chain what it is: a long chain over days of
  play, not "a short quest chain".

## [0.2.37-alpha] - 2026-12-20

### Added
- Enchants. The Gear tab marks what you wear in each slot that takes an
  enchant: a violet sparkle when it has none, green when it's enchanted. The
  middle and the tooltip say what's on it, else the best one for your spec
  and what its scroll costs. The best comes from Forever's enchant scrolls
  (Polestar's catalogue), each scored by Forever Leveling BiS. The Checklist
  gets an Enchants section: the slots you'll keep (you have the plan's pick)
  with no enchant, the scroll for each, its Auction House price and a
  Search button while the Auction House is open.
- A path meter in the window's header: your plan's slots done, as a bar
  ("Path 9/16"). Its tooltip has this session's progress; a click opens the
  Gear tab.
- A cheer (a chat line and a sound) when a slot gets done, when the whole
  path does, and when a Tier 0.5 step is handed in (with the next step).
- /bpath recap: what this session brought (slots done, Tier 0.5 steps,
  picks got, gear gained).
- Plan: Tonight pills beside Optimize (Any, 1 h, 2 h, 4 h): one click plans
  the most gain into the time you have, as Edit's Session did.
- Gear: Swap to. Right-click what you wear in a slot (or click Swap to in
  the middle) for every item on the slot's list: the best five of each
  source side by side (Quests, Dungeons, Crafted, Vendors...), as FLBiS
  lists them, with a tick on the ones you have. A click pins one.
- Export and Import (Plan tab's Export button, `/bpath export`, `/bpath import`).
  Export copies your plan as text (slot, item, where from, time, gain; with
  Wowhead links, the slot's BiS and done slots if you like), or as a BiS
  Path string (!BP1!...) to keep in a file or send a friend. Import reads a
  string back: its items become your pins (every slot, or only the ones it
  had pinned), its spec and level are set, and the plan is optimized and
  kept under Saved plans with its name. Add-ons can't touch files, so both
  go through the clipboard (Ctrl+C out, Ctrl+V in).
- Settings: a Rep grinds switch with the content switches, off by default.
  Off, gear behind Revered or Exalted (or more than 10 hours of reputation
  to earn) is left out at any effort, from picks, the BiS list and Swap to:
  Rockfury Bracers (Revered with Cenarion Circle) no longer tops a pre-raid
  wrist list, and the other items' percentages aren't measured against it.
  Gear you own or pin stays in.
- Summoned bosses: Lord Valthalak's drops (Leggings of Torment) wait on his
  summon. The Tier 0.5 steps still before it are a grind chip ("Lord
  Valthalak's summon", earned once like a key), and the pick says
  "summoned: a hard fight, full group". Holding the Brazier of Beckoning or
  his Amulet counts as having the summon.

### Fixed
- It's Dangerous to Go Alone (Spirit of Aquementas, Linken's Sword of
  Mastery) no longer counts group time at level 58 and up: Blazerunner,
  with the Silver Totem of Aquementas, is a solo kill at 60.
- Gear you own (worn, bags, bank, your spec's gear set) is always a pick
  when it's the best, whatever its source takes: Eye of the Beast in your
  bags lost to a quicker Briarwood Reed because the Drakkisath chain was
  over the slot's effort. It's marked have, with nothing to get. A ring in
  your bags no longer shows as one to go and get.
- A pin beats a skip: an item skipped once and pinned later is planned
  (Don Mauricio's Band stayed out). Pinning clears its skip, and Swap to
  lists skipped items for the slot so you can bring them back.

### Changed
- Plan: your slots come first. The effort cards (Low, Medium, High) move
  under the slot rows, the grinds (reputation, skill, keys) are chips three
  to a row instead of a line each, and "Done in" loses the log hint.
- Plan: effort times are calmer: quick ones green, most plain, long ones
  amber (red read as an error).
- Checklist: the Tier 0.5 chain sits under the totals, a progress bar in
  place of a dot a step, and the guide's note cut to its first sentences.
- Quests: "Source unknown" is a quiet note on the time, not a warning.
- Gear: the legend fits the window.
- Tracker: a solid background (the quest tracker under it showed through),
  and Guide me, Details and Link fit its width (Link was cut off).

## [0.2.36-alpha] - 2026-12-18

### Added
- Plan: a Weapons choice beside Spec: As FLBiS (its Weapons box, as
  before), Two-hand, or a one-hander with an off-hand item (and dual wield
  or a shield for the classes that use them). Optimize plans the hands
  that way; a spec that can't use the choice keeps FLBiS's. The Gear tab
  names the setup in use, and its legend explains the blue frame.
- Plan: right-click a slot you have the pick for (or one under your
  Upgrade at least setting) and choose Look for an upgrade: the slot
  leaves what you own out and plans the best upgrade your content allows,
  at any effort. The slot says Upgrade under its name; right-click again
  to stop looking.
- Plan: an Auction content switch. With it on, bind-on-equip gear seen at
  the Auction House (Polestar's searches or Auctionator's scans) is a way to
  get a pick, at its last seen price: raid and world-drop BoEs too, not
  only crafts. The route sends you to the auctioneer.
- Checklist: your class's Tier 0.5 chain, step by step, while you're in it
  (or the plan picks a piece of it), from Polestar's guide for it: a dot a
  step, the next one in full (what to take, kill, collect or hand in, with
  counts from your quest log, the zone and group size), the next few by
  name, every step on demand, and a button to open Polestar's guide. A
  quest item off its quest says it drops only while the quest is in your
  log.
- Plan: a pick that replaces a set piece you wear says what it leaves
  (the set, pieces before and after, and the bonus given up).
- Auction House upgrades: an item with random rolls is rated by its real
  listings once searched (a click on its row): the best roll for sale, its
  price and name. If none is an upgrade, the row goes.
- Quests: a chain with an escort or event step says so ("Escort: In
  Dreams, may be busy"): its NPC may be out with another group.

### Changed
- Plan: a pinned slot says "Pinned: right-click to unpin" in place of
  "nothing in your settings beats it".
- Plan: a slot you wear the pick for shows it as yours, without a source,
  share or effort (those were for getting it).
- Plan: every slot is always on the list. Slots you have the pick for are
  dimmed, not hidden, and picks under Upgrade at least stay in place
  (dimmed) instead of folding into a "left out" line, so any slot can be
  right-clicked. The Only show upgrades option is gone.
- Plan: an item you already own (bags, bank, or your spec's gear set,
  say Holy gear while you wear Shadow) is no longer planned as something
  to get. Its row says owned: equip it.
- Plan: a slot where nothing your settings allow beats what you have (raid
  gear with raids off, say) shows your item, not the plan's lesser pick.
  Right-click still lets you look for an upgrade or pick another item.

### Fixed
- Sets: only your class's Tier 0.5 set is yours (the Mage's and Warlock's
  cloth showed for a priest: Forever's pieces name no class). Tier 0.5
  sets come first, under their own heading.
- Optimize keeps you on the Plan tab. It used to jump to whichever tab
  you used last (Checklist, Quests, Dungeons or Gear) when the plan was
  done.
- Entering a dungeon where one of your picks ranks 3rd or lower in its
  slot (a trinket, say) no longer throws a Lua error.

## [0.2.35-alpha] - 2026-12-14

### Added
- Settings: a Look, five to choose from, each with its own colours and
  band: Dusk (the night sky, as before), Arcane, Forge, Verdant and
  Classic (the game's own dark stone and gold). It shows after a reload,
  which it offers.
- Gear: when a slot's best isn't your plan's pick, its tooltip says why:
  you pinned another item, your wish list goes first, it costs gold and
  your gold is None, its kind of content is off in Settings, it takes
  longer than the slot's effort, your other ring or trinket slot has it,
  or there's no way to get it the plan can use.

- Tracker: the current pick folds to its name and slot line from the
  chevron at its right, and back; it stays as you left it.
- Gear: a slot whose base piece you already have (the Devout Crown, for
  the Virtuous Crown) counts as done but the upgrade: framed in blue (gold
  is for a slot where you have the best), its tooltip saying a lower-rank
  item is in your bags or bank, the Tier 0.5 piece still shown, and it says which other pieces its quest
  takes that you don't have yet (the Robe goes in with the Crown).

### Changed
- BiS Path draws its own look: its own icons and night-sky band (drawn
  from scratch by tools/gen_media.py), its own colours, the game's font at
  fixed sizes, and its own borders and washes. A Polestar update no longer
  changes how BiS Path looks, and can't leave its icons blank. Polestar is
  still needed for its data.
- The tracker's height can be dragged smaller (or taller) from its corner
  grip: it grows no taller than that, then scrolls. A drag that leaves the
  height alone only changes the width; right-click the grip for the
  automatic height again.
- Dungeons: a place in parts lists each part your picks come from on its
  own: Blackrock Spire's Lower and Upper, Stratholme's living and undead
  sides, Dire Maul's East, West and North, Scarlet Monastery's wings. Each
  shows its own bosses and pick count. A key card only shows on the part it
  locks (the Seal of Ascension on Upper Blackrock Spire, not Lower). Picks
  from somewhere in the place (a quest chain's step, trash) keep the whole.
- In a place in parts, BiS Path works out which part you're in: from the
  floor where a part's boss died on an earlier visit, else the area you
  stand in (Blackrock Spire's, Dire Maul's, Stratholme's and Scarlet
  Monastery's area names), else the last boss down. The tracker's Here tab
  shows the part you're in first (the tab names it), then the trash, then
  each other part folded at the bottom with its upgrade count; when it
  can't tell, every part is open under its own header. The Dungeons tab lists that part as "You're here" and
  follows you into the other part.

### Fixed
- A base piece you have no longer costs drop time in your plan (re-run
  Optimize), and its boss's run no longer lists it as for your plan; its
  drop row says "yours" instead.
- Checklist: a buy two picks share through one chain is counted once (one
  Hallowed Brazier for the Virtuous Crown and Robe, not two).
- The tracker's tooltips open beside it, on the side of the screen with
  room, instead of over the list where you couldn't click.

## [0.2.34-alpha] - 2026-12-11

### Added
- Checklist: a section for each currency your plan's vendor picks take
  (Pix Xizzix's Tarnished Undermine Reals): how many in all against what
  you hold, which picks they're for, how they're earned, a click for
  Polestar's arrow to the vendor and Guide me to him.

### Fixed
- Gear: the band under your character's backdrop. The Dressing Room's
  bottom pictures fill only the top half of their files, so they're now
  cropped the way the game's Dressing Room crops them.

## [0.2.33-alpha] - 2026-12-11

### Changed
- BiS Path now leaves browsing every item to Forever Leveling BiS and keeps
  to your plan:
  - Gear: each slot shows what you wear, your plan's pick, and the slot's
    best when that's another item, instead of the best to 5th. A done slot
    shows only what you wear, framed in gold. The header counts the slots
    done. The stage, spec and class look-ups are gone. Try on wears the
    plan's picks.
  - Dungeons: the list is your plan's runs (a pick drops there, a pick's
    quest chain has a step inside, or a pick's quest asks for something that
    drops there), the dungeon you're in, and one opened from the Plan tab.
    Each shows your picks first, then the other upgrades; switch to Your
    plan for only your picks and hand-ins. All drops, For you and the drops
    that are no gain or not for you are gone, and so is the Raids list.
    Search covers your runs. The tracker's in-dungeon Here tab is unchanged.
  - Both tabs have an Open FLBiS button for the full lists.
  - Gear: your character, in the plan's picks, is always in the middle,
    with the chosen slot's pick and best under it. The Try on button is gone
    and the weapons sit along the bottom. On a wide window the slot columns
    move in beside the character, and the backdrop fills its area.

### Added
- A trinket (or any item) whose gain is over a worn piece that scores 0 only
  because its use or proc effect isn't counted (Chained Essence of Eranikus,
  Guardian Talisman) says so in its Quests, Gear and Dungeons tooltip: the
  "+7.7" is the whole new item, not a gain over a good one.

### Fixed
- Dungeons: after the Sets view, the Tier 0.5 path's stages and cards stayed
  on screen over a dungeon's bosses (Blackrock Spire, under its key).
- Gear: an item's source lists its quest before any container that also
  holds it (the Virtuous Crown: Saving the Best for Last).
- Gear: a slot where the plan finds nothing better than what you wear, set
  bonuses counted, is done (gold) and no longer offers the plan's pick as
  something to get. The Virtuous Mitts with their set showed "not on the
  list" next to the Hands of the Exalted Herald, which score higher alone.

## [0.2.32-alpha] - 2026-12-10

### Added
- Link in chat next to Guide me on the tracker's pick, its opened list rows,
  and the Plan and Gear details panel.

### Changed
- Gear: a slot where you wear the best has a thicker gold frame (3 px), so it
  stands out from the item colours around it.

### Fixed
- Inside a dungeon, BiS Path stopped with an error over and over ("attempt to
  index a secret string value", Events.lua): the game keeps the calendar's
  text secret in instances, and the Darkmoon Faire check read it. It now
  skips it there and keeps the Faire dates it read outside.
- Link in chat buttons and shift-click linking did nothing: they used a
  function this client no longer has. They work again, and open a chat box
  with the link when none is open.
- Gear: an item you own stays on its slot's list even when its quest is done
  (Fordring's Seal, the Virtuous Mitts), so a slot where you wear the best is
  framed in gold.
- Clicking an item in BiS Path's chat notes did nothing when the game hadn't
  loaded that item yet: the link BiS Path built had trailing empty fields,
  which this client won't open. It now builds the bare item link, which does.
- Item links in BiS Path's chat notes show their tooltip on hover in the
  chat window BiS Path prints to, also when a chat add-on made it.

## [0.2.31-alpha] - 2026-12-10

### Fixed
- Auction House upgrades: an item with random rolls listed under its bare
  name (Dragon Finger, Jasper Link) was rated as its best roll, while the
  listings for sale could be other rolls worth less or nothing. Such a row
  now says "best roll: hover the listings", its gain shows in amber, and its
  tooltip explains. Gains in the list show points first ("+1.0 · 13%").

## [0.2.30-alpha] - 2026-12-10

### Added
- Quests tab: every quest whose reward beats what you wear, from your last
  Optimize, whatever your effort setting. Each row shows the rewards (you take
  one), the time, the gold, a dungeon or elite anywhere in the chain (by name:
  "Dungeon: Zul'Farrak (Nekrum's Medallion)"), and how far along the chain you
  are. Sort by most gain, quickest or gain per hour; filter to Solo or No
  gold. Guide me opens Polestar's guide to just that quest and its chain.
  The list comes in sections by where each chain's next step is: Open world
  (do these now), then each dungeon with the quests to pick up before you go
  in, their givers, and which you already hold.
- Zone alerts and the tracker's Here tab list quest chains for an upgrade
  whose next step is in the zone you're in, with how far along you are, the
  time left and any dungeon or elite on the way.
- Dungeons in wings show each wing's bosses under its own heading, with
  its upgrades: Stratholme's Living side (Main Gate) and Undead side (Service
  Entrance), Dire Maul's East, West and North, Scarlet Monastery's Graveyard,
  Library, Armory and Cathedral.
- Items in BiS Path's chat notes are links: hover one for its tooltip (any
  item link in chat now shows its tooltip on hover), click it as usual. No
  more "item 276336" before the game has loaded an item.
- Gear tab: a slot you already wear at its best, or at your plan's pick, is
  framed in gold.

### Changed
- Gains are measured against the best you hold for the slot: worn, in your
  bags, or in the gear set of the spec you plan for. Planning Holy while you
  quest in Shadow gear no longer offers staves that are worse than the
  Redemption in your bags.
- The tabs read as the way you use BiS Path: Plan, then Checklist, Quests,
  Dungeons and Gear (was BiS), each with its count (picks to get, quests with an
  upgrade, dungeons to run); Settings at the right. The header adds what's
  left to get and its time. Optimize takes you on to the tab you last worked
  in, and so does Work through it, next to Build Polestar route. With no plan
  yet the window opens on Plan; after that, on the tab you last had open,
  after a /reload too.
- A quest chain with a step inside a dungeon now counts as a dungeon's
  (Saving Sharpbeak needs Nekrum's Medallion from Zul'Farrak), and one with an
  elite to kill on the way as needing a group. A step whose giver or turn-in
  stands inside a dungeon counts too (Holy Bologna's Lorekeeper, in Dire
  Maul), as does one that starts from a dungeon drop you can't buy. Items the
  auction house sells don't make a step a dungeon's.
- Quests that give the very same rewards at each standing (Superior Armaments
  of Battle) are listed once: the quickest.
- Elite quests the data didn't mark are known (Paying Back the Pact, Ve'han's
  Fall, Heroes of Darrowshire, In Dreams), and the game's own Elite tag is
  read too: they show "Elite" and aren't counted solo. The Armaments of
  Battle ask for their Argent Dawn standing, and a step whose item comes from
  nowhere the data knows says "Source unknown" instead of a solo time.
- Bosses show all their drops: Polestar's Codex lists 30 a boss, and the rest
  (Ramstein the Gorger's Animated Chain Necklace, its chance unknown) were
  missing from the Dungeons tab and the alerts inside a dungeon. They come
  from the items' own sources now (1% or better, or chance unknown).
- An item a pick's quest asks for (the Devout Skirt, for your Virtuous
  Skirt) says "for your plan's Virtuous Skirt" in the Dungeons tab, and shows
  under Upgrades even when it's no upgrade itself.
- A gain shows its points before its percent ("+7.8 · 64%"): with a weak
  ring worn, any ring is a big percent. A drop worse than what your plan
  already goes for in that slot is dimmed in the Dungeons tab ("below your
  plan's Fordring's Seal"), and left out of the "more upgrades" line when you
  enter a dungeon. The plan's own Gain column keeps the percent.
- Zone alerts, the Dungeons tab, Here and the Auction House upgrades measure
  against the best you own too, as the plan does. Weapons count as your
  hands: an off-hand with your best one-hander, against your best two-hander
  (no more "+176% Off hand" while you hold a better staff).

## [0.2.29-alpha] - 2026-12-10

### Added
- Set bonuses count in a piece's score. Each set piece carries its share of
  the next bonus it helps reach, counting the pieces you hold in other slots
  (three Virtuous pieces give 8 mana every 5 seconds: with one held, the next
  two carry half each). The bonuses are read from the game's own tooltip, so
  every set works; English clients only. Mana procs count as mana every 5
  seconds; resistances and shields don't count.
- Spec: Active follows your talents, and each spec pill now pins its spec, so
  the plan stays Holy while you quest as Shadow. A muted line under the plan
  says when you're planning for a spec your talents aren't on.
- Near-ties on the BiS tab: items within 3% of each other share a rank ("2="),
  so a few tenths of a point don't read as 2nd against 5th.
- Checklist: quest-only materials (Cenarion Hold's badges) get a Quest rewards
  list instead of sitting under Auction House.
- Quests to have before your runs, at the top of the Checklist: every quest
  still to do in your plan's chains, under the dungeon its objectives are in.
  Each shows whether it's in your log, yours to pick up now (from whom and
  where; click for Polestar's arrow). Quests that open later after an earlier
  step sit on one line under their place (hover for the givers). Places with
  something to take now come first, outside dungeons too. Items you already
  carry don't send a quest anywhere (a Tier 0.5 stage's Dungeon Set piece you
  have).

### Changed
- Picks down the same quest chain count its shared steps once in the plan's
  time: Tier 0.5's pieces walked the chain's first steps again for every piece.
- The Polestar route takes every quest you can pick up now first, nearest
  next, then does the rest: grab them all, then run the dungeons, instead of
  one quest at a time between runs.
- A pick Polestar can't build a guide for says why in words, not its code
  ("noguide").

## [0.2.28-alpha] - 2026-12-10

### Fixed
- Tier 0.5 is pre-raid gear again. Stages 2 to 4 (Virtuous, Soulforge and the
  other sets' hands, waist, legs, feet, shoulders, head and chest) were left
  out: The Ectoplasmic Distiller asks for Greater Eternal Essence, which
  Polestar's data lists only as a Zul'Gurub and Naxxramas drop, so the chain
  looked like raid content Forever doesn't have. Enchanting materials come
  from disenchanting, so they no longer count as raid-only or gone.
- Gear you can get was crowded out of the lists by gear you can't: when BiS
  Path first narrows each slot to its best few quest rewards, Naxxramas's Tier
  3 quests and other classes' quest rewards took those places (the Virtuous
  Cowl never got looked at). They're left out from the start now.

## [0.2.27-alpha] - 2026-12-10

### Added
- Dual talent: BiS Path follows the talent set you're in (Forever Leveling
  BiS's spec line linked to Primary or Secondary). With Two sets, swapping
  talents shows that spec's plan, and the tracker and route follow it. With
  one plan, the Plan tab says when it was made for the other spec.
- Gear sets: BiS Path works out which of your equipment manager sets is each
  spec's (a set named for the spec, else the one its gear suits best). The
  Plan tab says when you wear the other spec's set, and a click puts yours on.
  The BiS tab compares a spec's lists with that spec's set, and a dot marks
  the spec your talents are in.

### Changed
- The BiS tab's look-ups (stages and other classes) count any armor a class
  can wear, as BiS lists do: a warrior's leather, a paladin's cloth. Your plan
  still follows Forever Leveling BiS's armor type.
- Another class's lists use the weapons Forever's BiS guides use: a one-hander
  and an off-hand item for casters and healers, not a two-hander.

### Fixed
- Loot from raid chests Forever doesn't have is left out: Naxxramas's Four
  Horsemen Chest (Corrupted Ashbringer, Soulstring, Leggings of Apocalypse)
  showed up in pre-raid lists because the chest's loot wasn't tied to its raid.
- Gahz'ranka's loot (Foror's Eyepatch) is left out: Polestar's data files
  Zul'Gurub's fishing boss under Zul'Farrak.
- Battleground reputation rewards (Arathi Basin's, Alterac Valley's, Warsong
  Gulch's) count as PvP: with PvP off they no longer show up as plain vendor
  buys (Ironbark Staff, Don Julio's Band).
- The BiS tab's second ring and trinket leave out the first one's BiS (you'd
  wear it already; most are unique), instead of repeating the same list.
- Try on shows your whole character: the model takes the middle's full
  height (the weapon rows step aside while it's open), the camera starts
  pulled back, and the mouse wheel zooms.

## [0.2.26-alpha] - 2026-12-09

### Fixed
- The BiS tab's stages (Your level, Pre-raid 60, Raid 60) and other classes
  failed to work out their lists until you had run Optimize once that
  session, and then kept retrying. They work from the start now, and a
  look-up that fails says why instead of trying again and again.
- Crafts nobody can learn on Forever are left out: every pattern for them
  comes from content Forever lacks (Bloodvine Vest and the other Zandalar
  Tribe patterns, sold by Zul'Gurub's quartermaster).

### Changed
- The BiS tab's middle sits on your race's Dressing Room backdrop, and Try
  on shows your character wearing each slot's BiS from the lists (drag to
  turn); List goes back.
- The BiS tab's Raid 60 says when few or no slots have raid gear as their
  best (Hyjal Summit and Barrow Deeps loot isn't in Polestar's data yet), and
  a red skull marks raid gear on the lists.

## [0.2.25-alpha] - 2026-12-09

### Added
- A BiS tab: your slots laid out as the character panel lays them out, with
  no model. Next to each slot is what you wear, and fanning out from it the
  slot's best items, BiS to 5th, by your spec's score for your plan's target.
  Ticks mark the ones you have, and items worse than what you wear are dimmed.
  Pick a slot to list its five in the middle with their share of the best
  and where they come from. Right-click one to pin it to the slot.
- Looking at another class's Tier 0.5 set shows the steps without your own
  progress (the side chain is every class's, so yours isn't theirs).
- Keys and attunements. A dungeon or raid that needs one shows a card at the
  top of its page in the Dungeons tab: the key, who needs one (every raider
  for Onyxia, one per group for the rest), whether you have it, and the quest
  chain to it step by step, with the step you're on lit. Covers Onyxia's Lair
  (Drakefire Amulet), Upper Blackrock Spire (Seal of Ascension), Scholomance
  (Skeleton Key), City of Dalaran (Dalaran Sewer Key) and Dire Maul's inner
  wings (Crescent Key). The Seal and the Skeleton Key say they aren't
  confirmed on Forever yet.
- Bosses behind a locked door (Upper Blackrock Spire's, Dire Maul's West and
  North wings) show the key's name, and so do Plan picks that drop there.
- The ladder's Raids stage says whether you're attuned to Onyxia, and opens
  on her steps if you're not.
- A pick behind a key you don't have counts the time to get it: the rest of
  the key's quest chain, or a run for the Crescent Key. Like a reputation, it
  is counted once however many picks it opens, and the Plan's "Grind first"
  lines list it with its steps and the picks it opens. Click it for the steps.
- A rogue with enough Lockpicking (280 for Scholomance, 275 for Dire Maul)
  counts as having the key.
- The BiS tab calls the ranged slot Relic for paladins, druids and shamans,
  and dims a ring or trinket you already wear in the other slot.
- The BiS tab looks things up without touching your plan:
  - Stages: Your plan, Your level, Pre-raid 60 and Raid 60. Each works out
    its own lists in the background the first time you pick it.
  - Any spec of your class, and any class: pick it from the class button
    (your characters' classes first). Another class's lists come from Forever
    Leveling BiS's weights for that spec, and nothing of yours is marked on
    them.
  - Your plan's Optimize waits for a look-up that's running, then runs.
- The Sets view's "Your sets" button picks whose sets to list: yours, one
  class's (your characters' classes first) or every class's.
- Your characters' progress, saved as you play each one: the keys and
  attunements it has, and the Tier 0.5 stages it has done. Each key card
  lists who has the key ("Thrynn ✓  Kazzara —"), and a Tier 0.5 set shows
  how far your characters of its class are ("Thrynn 2/4").

### Fixed
- The Plan tab's ladder and effort cards lay themselves out again when the
  window is resized or first shown, instead of keeping the width they had.

## [0.2.24-alpha] - 2026-12-09

### Added
- The Plan tab opens with the road to 60: leveling gear, dungeon blues,
  Dungeon Set 1, Tier 0.5 and raid gear, in a row. Each stage shows how many
  of your worn pieces are at it and marks the one you're at and the next.
  Hovering a stage says what it is and how you get it. Clicking one opens it:
  the dungeons, your Dungeon Set 1, its Tier 0.5 steps, or the raids.

### Changed
- A Tier 0.5 set shows how to get each piece, step by step, as pictures more
  than words:
  - At the top: your Dungeon Set piece, then a quest chain, then its Tier 0.5
    upgrade, each as an icon.
  - Each stage shows its gold, step count and whether it needs a group.
  - Each step is a row: the quest, who gives it and where, and what it asks
    for. Items show as icons with your count, kills as a skull, and gold as a
    coin. A map pin points Polestar's arrow there.
  - The step you're on is lit. The stage you're on opens its steps; the
    others fold to a "Show the 7 steps" row.
  - The intro shows the gold still to pay for the whole set.
- A Dungeon Set 1 set (Devout, Lightforge, ...) shows what it upgrades to: its
  piece, an arrow and the Tier 0.5 piece, with See how opening that set's
  step-by-step guide.
- The gold Tier 0.5 takes is counted: 20g for An Earnest Proposition, 40g for
  The Ectoplasmic Distiller.

## [0.2.23-alpha] - 2026-12-09

### Fixed
- BiS Path keeps its own record of what WoW: Forever really has, where
  Polestar's data (built from Classic databases) says otherwise, with its
  sources noted. A merchant window you open still has the last word on prices.
  - Tier 0.5 sets (Virtuous, Sorcerer's, Darkmantle, Soulforge, Heroism,
    Feralheart, Five Thunders...) were planned as 100 gold buys from Deliana,
    Mokvar or a city guard. Each piece now comes from its class's chain quest
    (An Earnest Proposition, Just Compensation, Anthion's Parting Words, Saving
    the Best for Last), with the Tier 0 pieces and gold that stage takes.
  - Raids Forever doesn't have (Molten Core, Blackwing Lair, Zul'Gurub, both
    Ahn'Qirajs, Naxxramas) and world bosses that aren't spawned (Azuregos,
    Kazzak, the Emerald Dragons) are never planned, never ranked BiS, and the
    Dungeons tab no longer lists those raids. Darkmoon Card trinkets are left
    out too: Forever doesn't take the decks yet.
  - Every item Pix Xizzix sells is priced in Tarnished Undermine Reals (125
    for the trinkets, 100 for the belts, 75 for rings and cloaks, 50 for idols,
    totems and librams), from Wowhead's vendor data.
  - Barkskin Burrow's gear (Dala Fairmaw, Mount Hyjal) costs Deadwood Tribal
    Beads and needs Revered or Exalted; Darkspear Shoulderguards and a few
    Darkspear Raiders weapons get their missing reputation gates.
  - Crafted gear whose pattern costs Merchant's Favor (Warder's Waistguard,
    Netherpearl Cuffs, Enriched Thorium Leggings, Legionite Glaive) counts the
    Favor, less what you hold.
  - Classic and Season of Discovery leftovers in the game's data are left
    out: the Scarlet Quartermaster's Inquisition sets (planned for seven slots
    at 51 gold), Classic's PvP rank gear (Forever sells its own Premier gear),
    Naxxramas's Tier 3, Ahn'Qiraj's reputation rewards, and quest chains that
    start from, need, or want standing for any of it (the Head of Nefarian's
    rewards, the Bronze Dragonflight signets).
  - Forever's Tier 1 sets are raid content, the crafted pieces too: their
    Malleable Essence of Nature only comes from raid loot.
  - Premier PvP gear counts its Honor and battleground marks by slot (9,000
    Honor and 15 Alterac Valley marks for a head), less what you hold, instead
    of a flat ten hours.

### Added
- The Sets view lists Forever's Tier 0.5 sets (Virtuous, Sorcerer's, ...),
  with how they're made: a timeline of the four stages, each showing the
  Dungeon Set 1 piece you hand in turning into the Tier 0.5 piece you get, a
  checklist (its side chain's progress, the materials with your count, the
  turn-in), whether it's done or next, and Guide me. Click a piece to hand in
  to see where it drops. "Plan the upgrade" pins the pieces you're missing.

### Changed
- The Checklist tab looks like the Dungeons tab: totals at the top (items,
  time, gold, reputations), then sections with a header and a count, and rows
  with the item's icon, its name over a line of detail, and its numbers at the
  right. A reputation two picks need is listed once.
- The main window is solid: the world and the quest tracker showed through it.
- The Plan tab's column headings and its "Grind first" section match the
  Dungeons tab.
- The Plan tab is cleaner:
  - Once there's a plan, the settings fold into a two-line summary of what it
    was made with, and say when you've changed them since. Edit opens them,
    and Optimize folds them again.
  - Open, the settings sit side by side in groups, each a caption over its
    buttons, and wrap to the window's width: two rows in a wide window
    rather than a tall column.
  - The effort cards are one line each.
  - The column headings sit right above the picks.
  - Of best is shown as plain figures.
  - Effort shows just the time, coloured by its effort.
  - The map pins stay quiet until you point at one.
  - The "#4" value rank is gone from the rows; it's still in the tooltip.

## [0.2.22-alpha] - 2026-12-09

### Added
- Darkmoon Faire dates, from the game's calendar. A Faire pick shows its
  window in the tracker and the Plan tab ("Faire until Dec 13", or "Faire Jan
  4" while it's closed). In the Faire's last three days its picks go first in
  the tracker with "ride to Mulgore now", and chat gives a last-chance note
  once a day. While it's closed, its picks wait and the tracker leads with
  the next pick you can get.

### Fixed
- Darkmoon Faire ticket prizes were priced in gold: Orb of the Darkmoon showed
  as 10 gold at Gelvas Grimegate, who takes only tickets. A prize there is now
  its tickets (1,200 for the Orb and the Amulet, 50 for the Storage Box), the
  turn-ins they take, and the gold for the cheapest turn-in's items at your
  Auction House prices (Dense Grinding Stones, Thorium Widgets or Rugged Armor
  Kits), or without prices, the time to make them.
- Vendors that want something other than gold were priced in gold: Pix
  Xizzix's Penitent's Cinch showed as 25 gold, but he takes Tarnished
  Undermine Reals (from the bosses of level 55+ dungeons, one per boss a day).
  BiS Path now reads a vendor's real prices when you open its window (gold,
  tickets, Reals or items) and plans with them, counting what you hold (bags,
  bank or the Currency tab). Until his window is read, Pix's prices are the
  guides': 100 Reals for Penitent's Cinch, 75 for Drape of Recovery.

## [0.2.21-alpha] - 2026-12-08

### Added
- Upgrades only, in a dungeon: the tracker's Here tab has an All / Upgrades
  switch over the bosses, and the Dungeons tab an Upgrades choice beside For
  you and All drops. Upgrades shows only upgrades and your plan's picks, and
  leaves out bosses with none. Both remember your choice.

## [0.2.20-alpha] - 2026-12-08

### Fixed
- BiS left out the best items the plan can't go after: Truefaith Vestments
  (a Tailoring craft whose pattern is a rare drop) never ranked, so Robes of
  the Exalted showed as a priest's BiS chest. BiS and 2nd now rank every item
  with a source Polestar knows; the plan still picks what you can get.
- BiS and 2nd follow the plan's own rules for what is yours to get: not
  another faction's vendor or quest, not another class's or race's gear, not
  PvP rank or honor gear with PvP off (a rank 13 helm sold by a vendor ranked
  as BiS), and not a quest reward whose chain only a raid opens (the Head of
  Onyxia's rings and necks) with raids off.

## [0.2.19-alpha] - 2026-12-08

### Changed
- BiS and 2nd now mean what BiS lists mean: the best and second best item for
  the slot by your spec's score, from any source (crafted and long grinds
  too), with raids and PvP only when your plan has them on. Your plan's pick
  is marked apart: the accent bar and highlight, and "Pick" when it is
  neither (a better one left out by your effort, gold or content settings).
  A 2nd-best robe on your plan shows 2nd, lit; it used to say BiS.
  Optimize once for the new marks; an older plan keeps the old ones.

## [0.2.18-alpha] - 2026-12-08

### Fixed
- The tracker jumped when you swapped between Plan and Here: which way it
  opens (down, or up near the bottom of the screen) went by the shown tab's
  height, so a tall Here list could flip it. It now goes by where the tracker
  is, so its anchored edge (the top, or the bottom when it opens up) stays put.

## [0.2.17-alpha] - 2026-12-08

### Added
- Your BiS stands out in a dungeon: in the tracker's Here tab the plan's pick
  for a slot is tagged BiS, with an accent bar and a soft highlight, and the
  slot's runner-up (the next best, if your pick doesn't drop) is tagged 2nd.
  Both sort first under their boss. The Dungeons tab tags them the same way.
- The line in chat on the way into a dungeon names your BiS first: "your BiS
  Wrist Devout Bracers (Baron Rivendare, 12%) drops here", then the other
  upgrades.
- Need/Greed rolls: the line over the roll says BiS (Need) for your pick, and
  "2nd for Wrist: Need it unless your BiS drops" for its runner-up.

### Fixed
- The tracker's dungeon list didn't follow a new Optimize until you changed
  zone or level.

## [0.2.16-alpha] - 2026-12-08

### Added
- Sets, in the Dungeons tab: your dungeon and raid sets (Vestments of the
  Devout, Prophecy, ...) with each piece, where it drops (bosses and trash),
  how often, and which you have. Open a piece to pin it to its slot, or Pin
  missing pieces for the whole set: Optimize then plans the pinned pieces.
  Read from the game and Polestar's loot lists; Dungeon Set 2's quest
  upgrades aren't listed.
- Saved plans (Plan tab): keep a plan under a name ("Raid BiS") with its pins
  and show it again with no Optimize. Raid gear doesn't change as you level.
- Settings, Planning: Plan for level 60 from (55, 57 by default, 58, or Off).
  From that level My level and +5 levels plan for 60, not for gear you'd
  replace a level later. Pinning a set's piece above the plan's level plans
  for 60 too (Pre-raid for a dungeon set, Raid BiS for a raid set).

### Fixed
- The spec you pick on the Plan tab now rules everywhere: the tracker's
  upgrades where you are, the Here tab, the Dungeons tab and the Auction House
  judged with Forever Leveling BiS's main spec when the one you picked isn't
  set up as a spec line in it (and the Auction House always did).
- World bosses (Taerar, Azuregos, Lord Kazzak) were planned as mobs to farm
  (Mindtear Band in a pre-raid plan). Their drops are raid content now, left
  out while raids are off.

## [0.2.15-alpha] - 2026-12-08

### Changed
- A drop in the Dungeons tab opens in place when clicked, as the tracker's
  rows do: what it is for you, who drops it and how often, then Guide me and
  Link in chat. (A click used to open Polestar's guide straight away.)
  Shift-click still links it.

## [0.2.14-alpha] - 2026-12-08

### Added
- Trash drops: after a place's bosses, a Trash section lists what its other
  mobs drop for you, each from the mob with the best chance; in the Dungeons
  tab, its search, and the tracker's Here tab. Only drops at 1% or better
  (world drops at a hundredth of a percent are left out). Read from
  Polestar's data the first time a dungeon is shown, a little each frame.

### Fixed
- Other classes' gear in the plan: Naxxramas's Frostfire and Plagueheart
  pieces (Mage and Warlock quests at Argent Dawn) were planned for a priest as
  "earn Honored with Argent Dawn", even with raids off. An item whose source
  Polestar marks for another class is now left out, and a bare reputation row
  beside a quest counts as that quest's standing, not as a way to get it.

## [0.2.13-alpha] - 2026-12-08

### Added
- A Dungeons tab in the window: every dungeon and raid in Polestar's data,
  yours (for your level) first, each boss with what it drops and what that is
  for you: an upgrade and how much, gear for your spec that is no gain, or not
  for you; with each drop's chance, under column headings. "For your
  level" goes by the level of each place's gear, not its widest level range. "For you" or "All drops", and a search
  across every item, boss and place. Click a drop for Polestar's guide to it;
  Shift-click links it. `/bpath dungeons` opens it.
- Auction House sorts: Best value (the most upgrade for the gold it really
  costs you), the default, then Upgrade, Price: low and Price: high. The
  column headings sort too: click Upgrade, Price or Leveling cost to sort by
  it, again to turn it; an arrow marks the sorted one. A second column sorts
  within the first's bands: Upgrade, then Price lists the upgrade bands
  (new slot, +50% or more, ...) highest first, the cheapest first in each.

- The tracker has two tabs: Plan (your current pick and the ones after it,
  then your other characters' upgrades) and Here (where you are). Here opens
  by itself when you go into a dungeon or raid, and goes back to Plan when you
  come out, unless you picked a tab yourself.
- In a dungeon or raid, Here lists everything that drops for your spec, boss by
  boss: upgrades first (your plan's picks first of all) with their gain, then
  the rest, marked "no gain". A boss you kill gets a check, kept through a
  death's run back. Out in the world, Here lists every quest in the zone whose
  reward is an upgrade, not just the top three.
- Gain tooltips say what the percent means: over the item you wear in that
  slot, by Forever Leveling BiS's score for your spec.
- Item tooltips in BiS Path's windows (the tracker, the Auction House window,
  the Dungeons tab, the plan) show what you wear in that slot beside them,
  as the game does with Shift held, so the gain has something to compare.

### Changed
- The tracker follows Polestar's guide window: the starlit band behind its
  bar and tabs; one grid (icons in a gutter, text on one edge, 24px rows);
  the current pick as its focus, marked by an accent bar, its name in its
  quality's colour over a line of slot and time, then what to do now as a
  goal line; lists under quiet headers with their count and a chevron
  ("Next picks", each boss, "Soon"); the Full / Hints switch in the tab strip.
- The Auction House window follows Polestar's controls: a title over the
  starlit band, a search well, the filters in rows (Show, Filter, Sort) with
  filter segments and dropdowns, "Clear filters" as a link, and each result
  as its name over its slot, the level you wear it at and how many are listed.

### Fixed
- The Auction House found nothing at your own level ("No gear you can use is
  listed"): its search asked for usable items only, which Forever's Auction
  House answers with nothing. What you can wear is now judged by BiS Path.
- The Auction House window is solid over the Auction House, whatever your
  Polestar look's opacity, and sits above other add-ons' windows.
- Item names show their quality's colour before the game has loaded the
  item (from Polestar's item data), in the tracker and both windows.
- Big prices no longer run into the next column: from a gold up the copper is
  left off, from a hundred gold the silver too (the tooltip has it all).

- "Attempt to perform boolean test on a secret boolean value": the client
  hides some answers from add-ons (your AFK flag, combat, other units in
  instances). BiS Path no longer tests them, so it stops erroring and leaves
  nothing tainted.

## [0.2.12-alpha] - 2026-12-07

### Added
- Tracker fading: out of combat it can fade until you point at it; in combat,
  and inside a raid between pulls, each can show, fade or hide (they were one
  setting: a raid now shows the tracker unless you choose otherwise, so its
  drop list is there between pulls). Faded, the mouse brings it back.
  Choose how faint it goes (15%, 30% or 50%). Fades ease in and out.
- The tracker opens up when it's near the bottom of the screen: the bar stays
  where you put it and the list opens above it. With room below, it opens down.

### Changed
- The Settings page is laid out in cards: each section has a title and a line
  saying what it covers, with its settings split by hairlines and joined
  choice buttons on the right.

## [0.2.11-alpha] - 2026-12-07

### Added
- Grinds are earned once: a reputation, the PvP rank and a profession's
  skill-ups count one time for every pick that needs them, so a second pick
  behind a grind you're doing anyway comes cheap. The strip above the plan
  ("Grind first") has a line for each, with its bar, time and picks.
- PvP ranks work like a reputation, the way Forever runs them: fixed rank
  points (24,750 to rank 14, the same for everyone), at about 180 an hour of
  battlegrounds, and each rank opens in its week of the season (rank 14 from
  week 10). Premier weapons need rank 14; the blue Premier sets, honor only.
- Every grind, raid weeks and anything over 10 hours is marked "(estimated)".

### Fixed
- A craft whose pattern is a rare drop no longer costs thousands of hours: the
  pattern is judged as a source of its own (a luck drop rules the craft out,
  a raid's needs raids on). A craft from a profession you can't take up is
  someone else's to make: about half an hour, not their pattern hunt.
- Skill-ups count about 2.5 minutes a point with materials (about 12 h from 1
  to 300), not 45 seconds.
- A quest chain that starts from a raid drop (The Savior of Kalimdor: the Eye
  of C'Thun), or needs a raid's kill, item or reputation, is raid content: no
  longer planned with raids off.

## [0.2.10-alpha] - 2026-12-07

### Fixed
- Forever's honor gear (the "Premier" PvP sets, bought with honor and
  battleground marks) no longer turns up in plans with PvP off. Its vendors
  were read as ordinary vendors. With PvP on it's planned as PvP, at a rough
  10 hours of battlegrounds.

## [0.2.9-alpha] - 2026-12-07

### Added
- Target presets: My level, +5 levels (gear you grow into; greyed out past 55,
  where it's 60), Pre-raid 60 (raids off) and Raid BiS 60 (raids on, High
  effort). The - and + buttons still set any level.
- Raid drops are timed in weeks ("Raid ~7 weeks"), since raids lock for the
  week; the plan's foot says how many raid drops and over how long, and they
  stay out of "Tonight".

### Changed
- Spec has its own row.
- Optimize keeps its work under Forever's script throttle (350 ms a second,
  whatever the frame rate), so a long run can't hit an execution limit.

### Fixed
- The Low / Medium / High cards no longer cut off their last line.

## [0.2.8-alpha] - 2026-12-07

### Added
- Plan for any spec of your class. Your Forever Leveling BiS spec lines score
  exactly; your class's other specs (Holy or Discipline when only Shadow is set
  up) are scored by FLBiS's weights for them, and each spec's tooltip says
  which.
- Two sets: a plan for your main spec and one for another, to carry both and
  swap. Optimize plans both; switch between them above the picks, with the
  items both sets share marked. The tracker, checklist and route follow the set
  on show.
- A warning when gains look measured against another spec's gear (Shadow gains
  while you wear your healing set), with how to fix it in Forever Leveling BiS.
- The Auction House shows each upgrade's leveling cost: the price less what a
  vendor pays you when you outgrow it. Per gold ranks by it.

### Changed
- The spec buttons' tooltips say what each spec's gains compare with (what you
  wear, the best you carry, a gear set) and its weights. Hybrid shows only with
  two or more FLBiS spec lines to blend.

### Fixed
- The reputation strip keeps its bars short with the numbers beside them, and a
  row's progress bar shows only once there's progress.
- The spec buttons fold into one menu when they don't fit (a druid's four specs,
  a narrow window), and the reputation bar gives way to its numbers.
- Craft rows for a profession you don't have read "not yours: a blacksmith or
  the AH" instead of "a blacksmithing".

## [0.2.7-alpha] - 2026-12-07

### Added
- A quest-start item's tooltip (the Head of Ossirian, the Eye of C'Thun) says
  which quest it starts and which of your picks it leads to.
- Reputation to earn, above the plan: one line per faction with a progress
  bar, the time to earn it and the picks it unlocks. It's earned once, so six
  Argent Dawn picks no longer read as six grinds. Click for Polestar's guide.
- A thin bar under each row: a chain's quests done, or reputation toward the
  standing the pick needs.

### Changed
- Quest chains read as steps. The row says how far along you are ("step 4 of
  7") or how long the chain is ("7 steps"). The tooltip shows a mark per quest
  and how many are left. The details and the tracker list the chain numbered,
  with the next quest marked, the reward on the last, and under each quest
  still to do where it happens and anything it waits on (a level, a standing).

### Fixed
- A finished quest or chain no longer shows a giver or a Show the way pin.
- A giver known only on the other faction is marked "(other faction)".
- The start-item tooltip no longer goes quiet when hovered before Polestar's
  data has loaded, and it keeps up with your chain progress.
- Items you already have get no Show the way pin.

## [0.2.6-alpha] - 2026-12-07

### Added
- A Show the way button on each row: one click points Polestar's arrow at the
  pick's next stop (the quest giver, the vendor, the boss). Alt-click on the
  row does the same.

### Changed
- Quest rows say who to see and where: "from Duthorian Rall, Stormwind City",
  the next giver of a chain, or the hand-in once the quest is in your log. A
  quest that starts from an item names the item and who drops it.
- Quest objectives that ask for an item say who drops it and where, and the
  giver line reads "Given by … · hand in to …".
- Reputation vendor rows name the quartermaster when Polestar knows them.
- The row tooltip says plainly what a click opens.

## [0.2.5-alpha] - 2026-12-07

### Added
- More Auction House filters: a search box for names and slots, a stat
  (Stamina, Intellect, Spirit, Agility, Strength, spell power or healing),
  the least upgrade (+2% to +50%), and price as a menu with "What I can
  afford". Prices over what you have show in red.

### Changed
- Auction House upgrades list the cheapest first (Upgrade and Per gold are a
  click away, and your choice is kept), and each item is one row at its
  cheapest: random-suffix listings whose names haven't loaded no longer show
  as several rows of the same item.
- The Auction House panel shows what it has found while it searches, and
  which range it is on ("Searching levels 51–55 (2 of 2)"). When it finds
  nothing it says why: no gear you can use is listed, nothing beats what you
  wear, or your filters hide it, with "try + next 5 levels" when that's off.
  `/bpath ahlog` prints what the last searches sent and got back.

### Fixed
- An Auction House search no longer stalls: a query that gets no answer (when
  the Auction House window's own search takes its place) moves on after 10
  seconds and says so, and a search held by the server's throttle goes out as
  soon as the server is ready.
- The Auction House panel's "Now only" switch can be turned back to "+ next 5
  levels", and flipping it searches again for the new range (after the
  search under way, if there is one).

## [0.2.4-alpha] - 2026-12-06

### Changed
- Reputation is timed per faction, not at one flat 750 an hour: the Argent
  Dawn, Timbermaw Hold, Cenarion Circle, Thorium Brotherhood, Wintersaber
  Trainers, Shen'dralar and Ravenholdt climb at their own estimated rates,
  slower once kills stop counting and well below the level their content
  starts. The Argent Dawn's Friendly at level 52 is now about 10 hours, not 4.
  Tooltips and Details show the rate used.

## [0.2.3-alpha] - 2026-12-06

### Added
- Compare Low, Medium and High before you choose: cards above the plan show
  what each effort would take (picks, time with shared runs counted once,
  average upgrade, gold). Click one to plan every slot at that effort.
- Set each slot's effort on its own to build a custom plan: click a pick's
  effort chip, or right-click the row. Slots set by hand show their effort
  under the slot name, a Custom card compares your mix, and the route title
  and Checklist say how many slots you set.
- "Compare every slot at each effort": a grid with every slot's Low, Medium
  and High pick side by side. Click any one to use it.

### Changed
- Swapping efforts is instant: the list changes at once from the last run,
  then a quick re-run fixes the order and totals. Swaps made during a re-run
  queue one more with your latest choice, and a built route is rebuilt once,
  after the last one.
- Re-runs are much faster: each item's judged sources, FLBiS's gains over
  your gear and travel times are cached, and cleared when what they depend on
  changes (level, gear, standing, pace, blacklists, Faire, PvP rank, Auction
  House prices).

## [0.2.2-alpha] - 2026-12-06

### Added

- A Settings tab: the tracker's lists, the tracker in combat and raids (Show, Fade, Hide), Full or
  Hints, quest-giver and loot-roll lines, don't-sell warnings, chat, your pace, resets. Each with a
  line saying what it does. The ☰ menu keeps only the actions.
- Chat: All, Important (a changed plan, a last chance, reagents ready, don't sell) or Off. A new
  level is one line: your gear's progress, the quests it opened here and the last chances.
- Tracker: section headings (NEXT, In <zone>, your other characters) fold and remember it; every row
  opens in place (zone and dungeon rows with Guide me, Polestar's guide for that item from that quest or boss in a new tab, and Link in chat); past a set
  height it scrolls instead of growing down the screen. With no plan it offers Optimize.
- Plan: picks left out (under Upgrade at least, or outdone) fold into one line at the foot.
- Key bindings: open BiS Path, show the tracker, Guide me.
- Auction House: a window beside it (the game's or DaylightUI's). Find upgrades searches what's
  listed now (weapons and armor for your level, and the next five levels), scores every listing by
  its own link (random suffixes too), and lists the upgrades by upgrade, price or upgrade per gold.
  One row an item and suffix ("Dragon Finger of the Eagle"), at its cheapest, with how many are up.
  Filters: Armor, Weapons or Jewelry, one slot from a menu, a price cap. A click searches the item
  in the Auction House window (DaylightUI's or the game's), to buy there. Settings can switch it
  off; `/bpath ah` opens it.
- Tracker: a click on its bar folds it (or opens it again); the window opens from its own button,
  next to the fold.

- Dungeons: inside one, the tracker's section becomes "In <dungeon>" and lists what drops there
  that is an upgrade for you, boss by boss with the drop chance, your plan's picks first; a line in
  chat on the way in.
- Loot rolls: a line over a Need/Greed roll when the item is one of your plan's picks or an upgrade
  for you (by how much, and from what level). Settings turns it off.
- Last chance: a quest pick or zone upgrade whose quest goes grey within two levels says "grey at
  53" (after that Polestar and the zone list stop offering it); chat warns the level before.
- Don't sell: a pick in your bags, or a reagent a craft pick needs, says so on its tooltip; opening
  a vendor names any you carry, and selling one asks to buy it back. Deleting one warns in chat.
  Settings turns these off.
- Outdone picks: equip something better (a lucky drop) and the picks for that slot it outdoes
  leave the plan, with a line in chat; the plan marks them "Outdone".
- Craft picks count their reagents on the tracker ("Runecloth 4/6"), and chat says when every
  reagent is in your bags.
- Your other characters: their unbound gear (bags, and bank once opened) is written down; on
  another character of the same realm and faction, any upgrade among it is listed on the tracker
  and in chat at login: mail it over. `/bpath alts`; Settings turns it off.
- Gear progress: on each new level, chat says how much better your gear is than at the last (and
  how many plan picks you got). `/bpath progress` for the whole way.

- Your pace: while a pick is the tracker's current one, BiS Path times it; when the item arrives,
  chat says how long it took against the estimate, and later estimates for that kind of content
  (solo quests, group quests, dungeons, ...) follow your pace. *Forget my pace* in the menu, or
  `/bpath reset pace`, starts over. A pick already under way when its timing started is not
  counted.
- The tracker shows the current pick's time and the time so far.
- Upgrade at least (More options: Any, +5%, +10%, +20%): smaller upgrades stay listed, dimmed, but
  leave the route, the tracker and the shopping list. Starred and pinned items always count.
- Gains show in percent over what you wear, as Polestar shows them ("+23%"), with Forever Leveling
  BiS's points in the tooltip; "new" for an empty slot.
- The tracker's bar names the slot next to the item, when collapsed.
- Tracker: the NEXT list is an accordion: click a pick to open what it needs in place, without
  changing the current one; its Guide me switches to it. Show all lists every pick. The tracker
  grows downward (held by its top-left corner), and Reset window position resets it too.
- The menu's on/off switches for the zone list, tooltip lines and chat notes turn back on.
- Tracker: Guide me (was Take me there, which only set the arrow Polestar sets anyway) opens
  Polestar's BiS Path tab at the pick's step, or Polestar's guide for the item when there is no
  route; Details opens the tracker on what the pick needs (the chain, this step's goals with your
  progress, things to bring, gold, reputation, time); right-click it for BiS Path's panel.
- Discover: items that stay good come first and say so ("lasts to 55": nothing you can reasonably
  get beats them by 10% before then); Soon lists quests your next two levels open; chat notes when
  you enter a zone with upgrades, leave one with upgrades still there, or reach a level that opens
  one; Full or Hints on the tracker's zone heading, so the list nudges without spoiling.
- Upgrades where you are: the tracker lists quests in your zone you can take now whose reward is an
  upgrade ("In <zone>", with or without a plan; click for the arrow to the quest giver), and quest
  givers' tooltips name the upgrade they start. Both follow Upgrade at least; Settings turns each off.
- Effort sets the order and the least upgrade: Low is fastest first with +10% or more, Medium best
  value with +5% (the new default), High biggest gain with any upgrade. Both can still be changed
  under More options.
- The tracker follows Polestar: while the BiS Path tab is the one guiding you, the tracker shows
  the pick Polestar's current step is for. A pick you click in the tracker holds until Polestar
  moves to another step.

### Fixed

- A pick's time includes getting there, as the plan's order already counted; hover it for the split.
- Quests with elites to kill out in the world count 30 minutes for a group (Saving Sharpbeak showed
  25 minutes for a climb through Jintha'Alor).
- The add-on carries its CurseForge project ID.
- Gold shows as coins (5g 20s 98c) everywhere: Forever's client has no GetCoinTextureString, so
  prices showed as copper.
- Quest chains' time was far too low. It now counts travel between each quest's giver, objective
  and turn-in (The Morrow Stone, Feralas → Darnassus → Tanaris and back, showed 38 minutes). It
  also counts items by their drop chance (five at 25% is twenty kills, not five minutes).
- Reputation costs the reputation still to earn (750 an hour), not four hours a standing, so
  Hostile 2575/3000 to Neutral is 3,425 to go and Friendly to Honored is 12,000.
- Reputation gates the data misses: Forever's Blackmaw furbolgs of Ursolan (and Gorn One Eye,
  Kernda, Meilosh) won't deal with you below their standing with Timbermaw Hold, so their quests' gear
  now counts that grind, and the zone list leaves them out until you have it. A pick's quest NPC
  you find hostile in play takes its chain out of the plan until that changes. Reaching a standing
  a pick waits for says so in chat.
- A quest reward's source line says where it sits in its chain ("The Morrow Stone (last of 7
  quests)"). A time with a guess in it says "rough estimate": an item no data places, or a quest new
  in Forever whose NPCs' requirements aren't known.

## [0.2.1-alpha] - 2026-12-05

### Fixed

- Main-hand-only weapons are no longer planned for the off hand.
- A failed Optimize keeps the plan you had instead of emptying it.
- After a reload, picks outside your budget keep their source in the details.
- Items whose data was still loading are scored properly on the next Optimize, not kept as
  estimates for the session; their estimate uses the spec you plan for.
- Picks that ride along with shared runs no longer show as "no source fits".
- A quest chain's own errands are no longer counted as shared dungeon runs.
- Polestar refusing a new route keeps the route you had; a new plan with nothing to route closes
  the old one.
- "Prefer higher item level" stays within 2% of the best item.
- Faction-conflict notes survive a reload; a swapped pick no longer keeps its old shared time.

## [0.2.0-alpha] - 2026-12-05

### Added

- Picks Polestar can't build a guide for get basic steps in the route (each stage's pick-up and
  hand-in), and their row says "basic steps"; if Polestar refuses them, the route is kept without
  them and chat names the picks.
- Resizable windows: the main window, the details panel and the tracker, from a grip in the corner;
  sizes are remembered, and *Reset window position* restores them.
- The tracker: a small Polestar-style window with the pick you're after, what to do now, *Take me
  there*, and the next picks ticked off as you get them; collapses to one bar, remembers where you
  put it; "Got <item> · N picks left" in chat. `/bpath tracker` or the menu shows and hides it.
- Order: plan by best value (gain per hour), fastest first, or biggest gain first (More
  options).

### Fixed

- The plan's order counts getting there, from where you are and from pick to pick: Optimize on
  your way somewhere no longer sends you across the world first.
- A route step Polestar can't place (no arrow) no longer comes first: it goes after every placed one.
- Optimize rebuilds a route you already built, so Polestar never shows the old one.
- The tracker follows the pick you choose: click one in its list to do it now (right-click for its
  details).
- A named mob with one or two spawn points counts its respawn for every kill: farming a 4% drop
  from Ongeku is hours, not 11 minutes.

## [0.1.0-alpha] - 2026-12-05

First public alpha. Tested by its author on one character (a level 51 priest); expect rough edges,
and please report them with `/bpath log`.

### Added

- Optimize: the best item per slot for a target level (or Pre-BiS 60), an effort level and the
  content you choose (quests, dungeons, raids, farming, crafting, vendors, PvP), scored by Forever
  Leveling BiS and sourced by Polestar.
- Both specs: every Forever Leveling BiS spec line scored, items good for all of them preferred.
- Gain per hour ranking and a session budget ("Tonight": 1, 2 or 4 hours).
- Bundled runs: items from one dungeon, raid or mob share their runs; slow drops picked when they
  ride along.
- Polestar route: all picks as one guide in its own tab, in value order, without repeated quests.
- Details panel: quest chain progress, next quest giver and place, drops, vendors, crafts, PvP rank,
  "Take me there" (Polestar's arrow), Polestar Lookup and Forever Leveling BiS buttons.
- Checklist: a shopping list (Auction House, vendors, along the way) ticked off from bags, bank and
  mail, with Polestar's prices, Auction House search and an Auctionator list; reputations,
  professions and groups to find.
- Forever Leveling BiS wish lists win their slot; its blacklist is respected; pin, skip and switch.
- Faction safety: sources for the other faction are dropped by flag and by place.
- `/bpath log`: where a run spent its time.
- Spec picker: plan for one of your Forever Leveling BiS spec lines (Holy or Shadow, say, with that
  spec's weapon setup) or Hybrid, the best piece across all of them.
- Gold: each pick shows its price and the footer what the plan costs; a gold budget of None (only
  sources that cost no gold), 100g or 300g leaves what it can't cover for another day.
- The plan and the Polestar route are kept through reloads: the route's tab comes back with its
  steps, and the plan shows as it was until you Optimize again.
- Darkmoon Faire switch: Faire vendors and prizes when the Faire is in town (the tooltip reads the
  game's calendar where the client has one); ticket prizes count about 2 hours of turn-ins.
- A plain-language guide in `docs/guide/`: how BiS Path decides, step by step, with worked examples.

- Reputation: every quest chain stage that needs a standing counts the climb (Polestar checks only
  the reward quest), gets a reputation step in the route, and the details panel opens Polestar's
  reputation guide for it.
- Opposed factions (the Gelkis and Magram centaurs; the Bloodsail Buccaneers and the goblin towns)
  are never planned together: the side you stand better with is kept.
- The route uses Polestar's hand-written guide for an item when it has one, and orders the picks'
  stages by travel instead of one chain after another.
- "Prefer higher item level": among picks within 2% of the best score, the higher item level wins;
  exact ties always go to the higher item level.
- Reputation in the route: before a stage that needs a standing, Polestar's own reputation guide for
  the faction (its tips and branches), each step only while you are below the standing, so the route
  moves on by itself once you reach it (the Desolace centaurs: the totems, then Buying Friendship).
- Every route step says which pick it is for ("For: Brantwood Sash (Waist)").
- Manual install steps (from the code, or with git) until the first release.
- Reset the window (`/bpath reset ui`), clear the plan and its route (`/bpath reset plan`), reset
  every setting (`/bpath reset settings`) or everything (`/bpath reset all`), also from the window's
  menu button (top right) or a right-click on its header.
- Screenshots in the README and the guide.

- A cleaner window: the everyday choices in view, the rest under **More options** with a summary of
  what is set; **Clear plan** next to **Optimize**.

### Fixed during the alpha

- The status line named `/bis log`; it is `/bpath log`.
- The first `/bpath` after logging in opened and closed the window at once; it took two.
- After "Reset all settings", the window's buttons changed nothing until a reload.
- The reputation cache never cleared on a level, a hand-in or a standing change.
- A quest chain's earlier quests are timed by their objectives: a chain with "Mountain of Bones"
  (426 bones) no longer shows as a 15-minute pick.
- "Take me there" now hands Polestar's arrow the full place.
- Darkmoon Faire and holiday vendors are no longer planned when they are not there.
- Random chests ("Solid Chest") and other luck under 1%, or with no known chance, are no longer
  planned as a few minutes of farming.
- Optimize gives the same plan for the same settings: ties are broken by item, and items whose data
  is slow to load are estimated instead of dropped.
