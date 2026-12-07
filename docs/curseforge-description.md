# BiS Path

**Your best gear for the time you have, as a route you can follow.**

Forever Leveling BiS knows which gear is best for your class, spec and level. Polestar knows where
everything comes from and how to get you there. BiS Path joins them: choose a target level, an
effort level and what you like to do, press **Optimize**, and get the best item per slot, one
Polestar route to collect them, and a shopping list for the trip.

**Requires** [Polestar](https://github.com/fitzforge/polestar) and
[Forever Leveling BiS](https://www.curseforge.com/wow/addons/forever-leveling-bis). BiS Path adds to them; it does not replace either.

## Plan

- **Optimize for how you play:** target level (or Pre-BiS 60), Low / Medium / High effort, and the
  content you want: quests, dungeons, raids, farming, crafting, vendors, PvP, the Darkmoon Faire.
- **Any spec, or two sets:** plan for any spec of your class. Spec lines you set up in Forever
  Leveling BiS score exactly; your other specs use its weights. **Hybrid** finds one set good for
  every spec line; **Two sets** plans your main spec and another side by side (Shadow and Holy,
  say), marks what both share, and switches between them. A warning tells you when gains are
  measured against the other spec's gear.
- **Honest times:** the whole quest chain with the travel between each step, items at their real
  drop chance, the reputation still to earn, finding a group for elites, and getting there. Times
  learn your pace as you finish picks; a guess says *rough estimate*.
- **Reputation handled:** one line per faction above the plan, with a progress bar, the time to
  earn it and the picks it unlocks (earned once, however many picks share it). A chain that needs
  a standing counts the climb and gets a reputation step. Gates the data misses are covered too
  (Forever's Blackmaw of Ursolan want Neutral with Timbermaw Hold), and a quest NPC you find
  hostile takes its chain out of the plan.
- **Gold you choose to spend:** prices on every pick; plan with no gold at all, or a budget.
- **Only upgrades worth it:** gains as Polestar shows them ("+23%"); leave out ones under +5%,
  +10% or +20%.
- **Gain per hour and "Tonight":** the best use of 1, 2 or 4 hours. Order by best value, fastest
  first, or biggest gain first.
- **Bundled runs:** items from one dungeon or mob share their runs.
- **One Polestar route** in its own tab, without repeated quests.

## Find it

- **Who to see and where:** quest rows name the giver and zone ("from Duthorian Rall, Stormwind
  City"), the next giver in a chain, or the hand-in once it's in your log. A quest that starts
  from a dropped item names the item and who drops it.
- **Chains as steps:** "step 4 of 7" on the row, a mark per quest in the tooltip, and a numbered
  checklist with the next quest, the reward and where each remaining quest happens. A quest-start
  item's tooltip says which of your picks it leads to.
- **Show the way:** one click on a row's pin points Polestar's arrow at the next stop: the quest
  giver, the vendor, the boss.
- **Progress at a glance:** a thin bar under each row for the chain's quests done or the
  reputation earned.

## Play

- **Tracker:** a small window with the gear you're after, what to do now, and the next picks.
  Every row opens in place with **Guide me** (Polestar's guide for that item, in a new tab).
  Folds to one bar; scrolls; can fade or hide in combat.
- **Upgrades where you are:** quests in your zone whose reward is an upgrade, what a dungeon drops
  for you boss by boss, and what your next level opens. **Full** detail or **hints** only.
- **Auction House upgrades:** a window beside the Auction House (the game's or DaylightUI's) that
  searches what's listed now, scores every listing for your spec (random suffixes too), one row
  per item at its cheapest, cheapest first. Each shows its **leveling cost**: the price less what
  a vendor pays when you outgrow it, since worn gear is soulbound but vendors still buy it. Sort by
  price, upgrade or upgrade per gold; filter by name, armor / weapons / jewelry, slot, stat, price
  ("what I can afford") and least upgrade. A click searches it in the Auction House, to buy there.
- **In the moment:** a line on loot rolls for picks and upgrades; "grey at 53" on quests about to
  go grey; don't-sell warnings for your picks and their reagents, with the buyback; picks you
  outdo leave the plan; your gear's progress at each new level.
- **Your other characters:** unbound upgrades in your alts' bags and bank, to mail over.
- **Shopping list:** Auction House, vendors and what drops along the way, ticked off from your
  bags, bank and mail, with Polestar's prices and Auctionator support.
- **Your faction only**, your wish lists first, your blacklist respected.
- **Settings** for all of it, chat at All, Important or Off, and key bindings.

## Commands

`/bpath` opens the window, `/bpath go` optimizes, `/bpath list` opens the shopping list,
`/bpath tracker` shows or hides the tracker, `/bpath ah` opens the Auction House upgrades,
`/bpath alts` lists your other characters' upgrades, `/bpath progress` shows your gear's progress.

## Source and issues

https://github.com/gregorskii/BiSPath (GPL-3.0). Not affiliated with Polestar or Forever Leveling
BiS.

Built with [Claude Code](https://claude.com/claude-code).
