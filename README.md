<p align="center"><img src="docs/media/icon-512.png" width="128" alt="BiS Path icon"></p>

<h1 align="center">BiS Path</h1>

<p align="center">
  Your best gear for the time you have, as a route you can follow.<br>
  An add-on for <b>World of Warcraft: Forever</b> on top of
  <a href="https://github.com/fitzforge/polestar">Polestar</a> and
  <a href="https://www.curseforge.com/wow/addons/forever-leveling-bis">Forever Leveling BiS</a>.
</p>

<p align="center">
  <a href="https://github.com/gregorskii/BiSPath/actions/workflows/ci.yml"><img src="https://github.com/gregorskii/BiSPath/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://www.curseforge.com/wow/addons/bispath"><img src="https://img.shields.io/badge/CurseForge-BiS%20Path-f16436" alt="CurseForge"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue" alt="GPL-3.0"></a>
  <a href="https://claude.com/claude-code"><img src="https://img.shields.io/badge/built%20with-Claude%20Code-d97757" alt="Built with Claude Code"></a>
</p>

---

<p align="center"><img src="docs/media/screenshots/plan.png" width="860" alt="BiS Path: the plan for a level 60 holy priest"></p>

Forever Leveling BiS knows which gear is best for your class, spec and level. Polestar knows where
everything comes from and how to get you there. **BiS Path joins them**: pick a target level, how
much effort you want to spend and what you like to do, press **Optimize**, and get the best item per
slot, a Polestar route to collect them and a shopping list for the trip.

## Features

- **Optimize for your play style.** A target level (now, or *Pre-BiS 60* while you level), an
  effort level (Low, Medium, High; each also picks a sensible order and least upgrade) and the content you want: quests, dungeons, raids, farming,
  crafting, vendors, PvP, and the Darkmoon Faire when it is in town.
- **Any spec, or two sets.** A button for every spec of your class: the spec lines you set up in
  Forever Leveling BiS score exactly, your other specs by its weights (each button's tooltip says
  which, and what its gains compare with). **Hybrid** finds one set good for every spec line;
  **Two sets** plans your main spec and another side by side, marks the picks both share
  ("both sets") and switches between them, the tracker and route following. A warning says when
  gains look measured against the other spec's gear.
- **Honest times.** A pick's time counts getting there, the whole quest chain with the travel
  between each giver, objective and turn-in, items at their real drop chance, the reputation still
  to earn, and finding a group for elite quests. A reward's source says where it sits in its chain
  ("step 4 of 7", or "7 steps" before you start), and a time with a guess in it says *rough estimate*.
- **Times that learn your pace.** As you finish picks, BiS Path times them and scales later
  estimates to how fast you play.
- **Gain per hour and "Tonight".** Picks are ranked by gain per hour; give it 1, 2 or 4 hours and it
  plans the best use of that time.
- **Only upgrades worth it.** Gains show as Polestar shows them ("+23%" over what you wear); set
  *Upgrade at least* to +5%, +10% or +20% to leave smaller ones out of the route.
- **Gold you choose to spend.** Every pick shows its price; set no gold at all, 100g, 300g or any.
- **Bundled runs.** Items from one dungeon, raid or mob share their runs, and the time counts them
  once. A drop too slow alone is picked when it rides along with runs you make anyway.
- **One Polestar route.** The picks become a single guide in its own Polestar tab: each quest
  chain stage by stage, in the order quickest to travel, using Polestar's hand-written guides where
  it has them, without repeated quests.
- **Reputation handled.** A chain that needs a standing first (the Desolace centaur clans) counts
  the reputation still to earn, gets a reputation step before it, and opens Polestar's reputation
  guide; picks that need opposed factions are not planned together. NPCs the data doesn't gate
  are covered too: Forever's Blackmaw furbolgs of Ursolan want Neutral with Timbermaw Hold, and a
  pick's quest NPC you find hostile takes its chain out of the plan until that changes.
- **Who to see and where.** Quest rows name the giver and zone ("from Duthorian Rall, Stormwind
  City"), the next giver of a chain, or the hand-in once it's in your log; a quest that starts from
  a dropped item names the item and who drops it. A row's pin, **Show the way**, points Polestar's
  arrow there in one click, and a thin bar under the row shows the chain or reputation progress.
- **Reputation to earn.** One line per faction above the plan: a progress bar, the time to earn
  it and the picks it unlocks, earned once however many picks share it. Click for Polestar's
  reputation guide.
- **Details and directions.** Click a pick for its quest chain as a numbered checklist (the next
  quest marked, the reward on the last, where each remaining quest happens and anything it waits
  on), what this step asks (with who drops the items it wants), drop chances and runs, vendor and
  reputation, and **Guide me** for Polestar's guide. A quest-start item's tooltip says which of
  your picks it leads to.
- **The road to 60.** The Plan tab opens with gearing's stages in a row: leveling gear, dungeon
  blues, Dungeon Set 1, Tier 0.5 and raid gear. Each shows how many of your worn pieces are at it,
  and you see where you are and what's next. Hover a stage for what it is and how you get it;
  click it to open the dungeons, your Dungeon Set 1, its Tier 0.5 steps or the raids.
- **Gear tab.** Your slots as the character panel lays them out. Beside each
  slot is what you wear, then your plan's pick for it, then the slot's best by your spec's score
  when that's another item. A slot where you wear the best or the pick is framed in gold. Pick a
  slot to see its pick and best in the middle, with their share of the best and where they come
  from; right-click one to pin it. **Try on** shows your character wearing the plan's picks, on
  your race's Dressing Room backdrop. To browse every item for a slot, **Open FLBiS** opens
  Forever Leveling BiS.
- **Dual talent and gear sets.** BiS Path follows the talent set you're in: with Two sets, a swap
  shows that spec's plan, tracker and route. It works out which of your equipment manager sets is
  each spec's (by name, else by what the set holds), says when you wear the other spec's set (a
  click puts yours on), and the Gear tab compares each spec's lists with that spec's set.
- **Quests with items you need.** Every quest whose reward beats what you wear (the best you hold
  for the slot: worn, in your bags or in that spec's gear set), whatever your effort setting. First
  the chains whose next step is out in the world, then each dungeon with the quests to pick up
  before you go in, who gives them and which you already hold. Each shows its time, gold, any
  dungeon or elite step anywhere in its chain by name, and how far along you are; sort by gain,
  time or gain per hour, filter to solo or free, and **Guide me** opens just that chain in Polestar.
  Entering a zone where a chain's next step is, you're told in chat and on the tracker's Here tab.
- **Dungeons and raids.** The dungeons and raids your plan runs (a pick drops there, a pick's
  quest chain has a step inside, or a pick's quest asks for something that drops there), and the
  one you're in. Boss by boss: your plan's picks first, then the other upgrades and by how much
  (or switch to your plan's picks only).
  A search finds an item, a boss or a place across your runs. Every drop of every dungeon is in
  Forever Leveling BiS: **Open FLBiS** opens it.
- **Sets and Tier 0.5.** Dungeon and raid sets with each piece's drop and which you have. A Tier
  0.5 set shows how to get each piece step by step: the stages, each quest with who gives it and
  where, the items, kills and gold it asks for with your counts, and the step you're on lit.
  Pick any class's sets to look them up, shown without your own progress, and see how far your
  characters of that class are.
- **Keys and attunements.** Onyxia's Lair, Upper Blackrock Spire, Scholomance, City of Dalaran
  and Dire Maul's inner wings show the key they need, who needs one, whether you have it (or, for
  a rogue, can pick the lock) and the quest chain to it. Picks behind a key say so, and their time
  counts the key's chain once, as a grind to do first. Keys Forever hasn't confirmed say so.
  Each card lists which of your characters have the key.
- **Tracker.** A small window on screen, like Polestar's: the gear you're after now, what to do next
  ("Reach Friendly with the Magram", "Take Brutal Politics from Captain Pentigast", "Run Stratholme"),
  following the pick Polestar's current step is for while you follow the BiS Path tab. **Guide me**
  takes Polestar's window to the BiS Path route at that pick's step (or opens Polestar's guide for
  the item); **Details** opens the tracker on what the pick needs: the chain, this step's goals with
  your progress, things to bring, gold, reputation and time,
  and the next picks, ticked off as you get them. Collapses to one bar.
- **Discover upgrades where you are.** While you level, plan or no plan, the tracker lists the
  quests in your zone whose reward is an upgrade for you, items that stay good for levels first
  ("lasts to 55": get it while you're here), and what your next level opens ("Soon"). Chat notes
  when you enter a zone with upgrades, leave one with upgrades still there, or a level opens one.
  Quest givers' tooltips name the upgrade. **Full** detail or **hints** only, your choice.
  A quest that goes grey soon says "grey at 53": last chance.
- **In the moment.** Inside a dungeon, what drops there that is an upgrade, boss by boss. On a
  loot roll, a line saying it's a plan pick or how much of an upgrade it is. Picks and their
  reagents in your bags warn you at a vendor (and offer the buyback if you sell one). Equip
  something better and the picks it outdoes leave the plan. Each new level, how much your gear
  improved.
- **Your other characters.** Unbound upgrades in your alts' bags or bank, listed for the character
  they'd help: mail them over.
- **Auction House upgrades.** A window beside the Auction House (the game's or DaylightUI's):
  *Find upgrades* searches what's listed now, for your level and the next five, scores every
  listing for your spec (random suffixes too), and lists each upgrade once at its cheapest,
  cheapest first. Each shows its **leveling cost**: the price less what a vendor pays when you
  outgrow it (worn gear is soulbound, but vendors still buy it), and *Per gold* ranks by it. Sort
  by price, upgrade or upgrade per gold; filter by name, armor, weapons, jewelry, slot, stat, price
  ("what I can afford") and least upgrade. A click searches it in the Auction House window, to buy
  there.
- **Shopping list.** What to buy at the Auction House, from vendors, and what drops along the way,
  ticked off by itself as your bags, bank and mail fill, priced by Polestar.
- **Your faction only.** Sources for the other faction, by flag or by place, never show.
- **Steer it.** Star items in Forever Leveling BiS and they win their slot; pin, skip or switch any
  pick.
- **Settings and keys.** A Settings tab for the tracker, discovery, tooltips and rolls, the
  Auction House, chat (All, Important or Off) and your pace; key bindings to open BiS Path, show
  the tracker and Guide me.
- **Looks.** Dusk, Arcane, Forge, Verdant and Classic, its own art and colours; with Daylight UI
  loaded, a Daylight look in Daylight UI's colours, accent, font and window shell.

## Screenshots

**Plan, then work through it.** The tabs read the way you use BiS Path: set up the **Plan**, then
the **Checklist**, **Quests**, **Dungeons** and **Gear**, each with its count. Optimize fills one row
per slot with its share of the best, effort and gain.

<img src="docs/media/screenshots/plan.png" width="900" alt="The plan: a row per slot with its source, effort and gain">

**Before planning.** Target, spec, effort and what you like to do; **More options** unfolds time
tonight, gold and preferences.

<img src="docs/media/screenshots/start.png" width="900" alt="BiS Path before planning"> <img src="docs/media/screenshots/options.png" width="400" alt="More options unfolded">

**Quests with items you need.** Every quest whose reward beats what you wear: first what you can do
in the open world now, then per dungeon the quests to pick up before you go in. Each shows its time,
gold, any dungeon or elite step by name, and how far along the chain you are; Guide me opens just
that chain in Polestar.

<img src="docs/media/screenshots/quests.png" width="900" alt="The Quests tab: open-world chains, then what to pick up before Stratholme">

**Dungeons.** The dungeons and raids your plan runs, by boss: your picks, then the other upgrades,
with any key or attunement it needs and its steps.

<img src="docs/media/screenshots/dungeons.png" width="900" alt="Blackrock Spire: its key, then the upgrades by boss">

**Gear.** What you wear in each slot, your plan's pick and the slot's best, done slots in gold, and
your character trying the picks on. Hover an item for where it comes from and what it gains you.

<img src="docs/media/screenshots/gear.png" width="440" alt="The Gear tab: your plan's pick for each slot, around your character"> <img src="docs/media/screenshots/gear-tooltip.png" width="440" alt="An item's tooltip: its rank, its source and its gain">

**The Checklist.** Quests to have before your runs, then a shopping list that ticks itself off from
your bags, the groups to find and the items.

<img src="docs/media/screenshots/checklist.png" width="440" alt="The Checklist: quests to have before your runs, and the shopping list"> <img src="docs/media/screenshots/checklist-groups.png" width="440" alt="The Checklist: groups to find and the items">

**Steer it.** Right-click a pick to pin it, skip it, or switch to another choice.

<img src="docs/media/screenshots/pick-menu.png" width="600" alt="A pick's menu: pin, skip, pick instead">

**In Polestar.** The picks as one route in their own tab, each step saying which pick it is for.

<img src="docs/media/screenshots/polestar-route.png" width="420" alt="The BiS Path route in Polestar's guide window">

**The tracker**: the current pick, its step in the chain, and Guide me.

<img src="docs/media/screenshots/tracker.png" width="360" alt="The tracker: the current pick and what to do now">

## It adds, it does not replace

| Piece | Comes from |
|---|---|
| Item scores, gains, stat weights, spec lines | Forever Leveling BiS's public API (`ForeverLevelingBiS_API`) |
| Your preferences | Forever Leveling BiS's wish lists and blacklist |
| Which items exist, stats, who can wear them | Polestar's Codex and ItemDB |
| Where each item comes from, how long it takes | Polestar's Lookup sources and effort estimates |
| The route, the arrow, prices, reagents | Polestar's guide builder, Nav API and Materials |
| Look | Its own looks; the Daylight look reads Daylight UI's plugin API (`DaylightUI.API`) |

What BiS Path adds is the choosing: the target level, effort and content, both specs, gain per hour,
bundled runs, the merged route and the shopping list.

## Requirements

- World of Warcraft: Forever (Interface 16001)
- [Polestar](https://github.com/fitzforge/polestar) 0.4.4 or later, with its data add-ons
  (`Polestar_Codex`, `Polestar_ItemDB`)
- [Forever Leveling BiS](https://www.curseforge.com/wow/addons/forever-leveling-bis) 1.12 or later (API version 4 or later)

## Install

**From CurseForge** (recommended): install [BiS Path on CurseForge](https://www.curseforge.com/wow/addons/bispath) with the CurseForge
app; it brings Polestar and Forever Leveling BiS along as required dependencies.

Or by hand: install [Polestar](https://www.curseforge.com/wow/addons/polestar) and
[Forever Leveling BiS](https://www.curseforge.com/wow/addons/forever-leveling-bis) (both on CurseForge) first. Then one of these:

**From a release**: download `BiSPath-<version>-forever.zip` from
[Releases](https://github.com/gregorskii/BiSPath/releases) (the first is the **0.1.0 alpha**) and
unzip it into `World of Warcraft/_forever_/Interface/AddOns/`. You get a `BiSPath` folder there with
only the add-on's files.

**From the code, by hand** (the newest, untested changes):

1. On this page, **Code → Download ZIP**.
2. Unzip it into `World of Warcraft/_forever_/Interface/AddOns/`.
3. **Rename the folder** from `BiSPath-main` to `BiSPath`. The game only loads an add-on whose
   folder has the same name as its `.toc` file, `BiSPath.toc`.
4. The `docs`, `tests` and `tools` folders inside are not needed by the game; you can leave or delete
   them.

**With git** (easy to update with `git pull`):

```sh
cd "World of Warcraft/_forever_/Interface/AddOns"
git clone https://github.com/gregorskii/BiSPath.git BiSPath
```

Then **restart the game completely** (a `/reload` does not load a new add-on folder) and make sure
*BiS Path* is ticked in the add-on list. Type `/bpath` to open it.

The add-on list shows its version as "dev" when installed from the code; release zips show the
version number.

## Use

Open it with `/bispath` or `/bpath`, or from the add-on compartment. (`/bis` is Forever Leveling
BiS's own command.)

| Command | Does |
|---|---|
| `/bpath` | Open or close the window |
| `/bpath go` | Optimize |
| `/bpath list` | Open the Checklist (shopping list) |
| `/bpath tracker` | Show or hide the tracker |
| `/bpath raids` | The Raids tab: Forever's raids boss by boss, with the drops that are upgrades for you |
| `/bpath sets` | The Sets tab: dungeon, Tier 0.5 and raid sets for your class |
| `/bpath log` | Where the last Optimize spent its time |
| `/bpath reset ui` | Put the window back in the middle of the screen |
| `/bpath reset plan` | Clear the current plan and its Polestar route |
| `/bpath reset settings` | Every choice back to its default (pins and skips too); the plan stays |
| `/bpath reset all` | Both: settings back to defaults and the plan cleared |
| `/bpath zone` | What the zone's upgrade list found, step by step |
| `/bpath progress` | How much your gear improved since the last level, and since the first |
| `/bpath recap` | What this session brought: slots done, Tier 0.5 steps, picks got, gear gained |
| `/bpath export` | Your plan as text (Wowhead links optional) or a BiS Path string, to copy (Ctrl+C) into a file, Discord or a note |
| `/bpath import` | Paste a BiS Path string: its items become your pins, and the plan is kept under Saved plans |
| `/bpath alts` | Upgrades your other characters hold for this one |
| `/bpath ah` | The Auction House upgrades window (it opens with the Auction House) |
| `/bpath reset pace` | Forget your timed picks (estimates go back to Polestar's) |
| `/bpath reset cache` | Clear the caches |

The **Settings** tab holds how BiS Path behaves around the plan: the tracker's lists, what it does
in combat and raids (show, fade, hide), full detail or hints, tooltip and loot-roll lines, don't-sell
warnings, and how much it says in chat (All, Important, Off). The **menu button** (☰) at the top
right has the actions: Settings, the tracker, resets, caches and the last run's log. Right-clicking
the header opens it too. **Key bindings** for the window, the tracker and Guide me are under Game
Menu, Key Bindings, BiS Path.

On the tracker, click a section heading (NEXT, In <zone>, your other characters) to fold it; click
any row to open it in place. Past a set height it scrolls (mouse wheel) rather than growing down
the screen.

The window keeps the everyday choices in view (target level and spec, effort, what you like to do)
and folds the rest under **More options** (time tonight, gold, preferences), with a one-line summary
of what is set. **Optimize** plans; **Clear plan** starts over. Drag the corner grip of the window,
the details panel or the tracker to resize them; the menu's *Reset window position* puts them back.

Hover a pick for the item and why it was chosen, click it for details and directions, right-click
it to pin, skip or pick another. **Build Polestar route** opens the plan in Polestar.

## How it works

- **[The plain-language guide](docs/guide/README.md)**: step by step, with worked examples, so any
  player can check how it decides. Start here.
- [docs/HOW_IT_WORKS.md](docs/HOW_IT_WORKS.md): the same for developers.

## Known limits

- BiS Path uses parts of Polestar beyond its documented API (`Polestar.Codex`, `Polestar.ItemDB`,
  `Polestar.Lookup.Sources`, `Polestar.Materials`, `Polestar.Theme`): a Polestar update may move
  them. It checks for each and says so when one is missing.
- Forever Leveling BiS scores exactly only at your own level; for another target level BiS Path
  uses its weights for that level, an estimate.
- Forever Leveling BiS cannot yet be opened on a given item from another add-on.
- Raid loot: Hyjal Summit and Barrow Deeps opened on 9 December 2026 and their loot isn't in
  Polestar's data yet, so Raid 60 lists are mostly pre-raid gear plus Onyxia and Forever's crafted
  Tier 1. They fill in as Polestar's data catches up.
- Another class's BiS lists are scored by Forever Leveling BiS's weights alone, item by item: hit
  counts in full on every piece (a pre-raid set seldom reaches the hit cap), and the lists can
  differ from guides that use their own weights.
- Reputation is costed at 750 an hour, and travel between a chain's places is a straight-line
  estimate held to what flights make of it: both are estimates, kept on the long side.
- Quests new in WoW: Forever may have requirements no data records yet; BiS Path says *rough
  estimate* where it can't tell.
- Find upgrades uses the Auction House's own browse search, so the Auction House window's browse
  list shows that search too.

## Privacy and security

BiS Path makes no network requests, stores only its own settings in its SavedVariables (and, for
the other-characters list, your characters' names and the unbound gear they hold, on this computer), and reads
Forever Leveling BiS's and Polestar's data in the game without writing to it. It never touches
protected (combat) UI and waits until you leave combat to plan. See [SECURITY.md](SECURITY.md).

## Development

```sh
tests/run.sh            # unit and end-to-end tests with stand-ins for WoW, Polestar and FLBiS (LuaJIT)
luacheck .              # lint
tools/install.sh        # copy into your AddOns folder
tools/package.sh 0.1.0  # build dist/BiSPath-0.1.0-forever.zip
```

Contributions are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md). Releases:
[docs/RELEASING.md](docs/RELEASING.md).

## Credits and licence

BiS Path is free software under the [GNU GPL, version 3](LICENSE).

It relies on, and is not affiliated with:

- **Polestar** by the Polestar authors (GPL-3.0). BiS Path calls Polestar at run time and uses its
  interface art by path; it ships none of Polestar's code, data or art.
- **[Forever Leveling BiS](https://www.curseforge.com/wow/addons/forever-leveling-bis)** by Thunder (all rights reserved). BiS Path uses its public API and reads
  your own wish lists and blacklist; it ships none of its code, data or weights.

BiS Path's icon is original artwork, under the same licence as the add-on.

BiS Path was built with [Claude Code](https://claude.com/claude-code).
