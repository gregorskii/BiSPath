# How BiS Path works

Where every number on the screen comes from, and which ones are estimates.

## 1. Candidates

Every item in **Polestar's Codex** (uncommon or better, not retired) that **Polestar's ItemDB**
knows as gear your class wears at the target level: your armour type (Forever Leveling BiS's
default), your weapons, relics for paladins, druids and shamans, and the slots your Forever
Leveling BiS weapon setup fills. Items are first ranked roughly with Forever Leveling BiS's stat
weights for the target level, only to keep the work small: the best few per slot and kind of
content go on.

## 2. Scores

- **At your own level:** Forever Leveling BiS's own score (`ScoreItem`), exactly as its tooltips.
- **At another target level:** Forever Leveling BiS's weights for that level (`GetWeights`) over
  the item's stats. An estimate: no set bonuses, procs or weapon speed rules.
- **Specs:** one spec line alone (its weights, gains and weapon setup), or **Hybrid**: a score per
  spec line, the item's score its average share of each line's best, so an item good for all wins.

**% of best** is the item's share of the best item found for the slot from any source, including
ones your choices leave out (raids while Raids is off, for example).

**Gain** is Forever Leveling BiS's gain over what you wear (`GetGain`); with both specs, the gains
that are upgrades, added. *have* means it is no upgrade for any spec.

## 3. Sources and effort

Polestar's Lookup gives each item's sources and an effort estimate in seconds: a quest's
objectives and open prerequisites, a drop's expected kills or runs (40 minutes a dungeon run,
2 hours a raid run), a craft's steps, a vendor's reputation grind. BiS Path then:

- times a quest's whole chain itself (each open quest's objectives at Polestar's rates), and keeps
  that when it is longer than Polestar's estimate, which counts earlier quests at a flat ten minutes;
- adds each chain stage's reputation gate (Polestar checks only the reward quest's) at Polestar's
  4 hours per standing, and remembers them for the route and the Checklist;
- adds a run to a quest done inside a dungeon or raid;
- drops luck: world drops and chests with no known chance (Polestar would assume 10% for a mob,
  50% for a chest), and any drop, chest or container under 1% (random world chests, world BoEs);
- counts PvP rank gear from your current rank: hours that grow steeply with the rank (rank 13 from
  nothing is about 900 hours), or a trip to the vendor when you hold the rank;
- counts raid-only reputations (Zandalar, Brood of Nozdormu, Hydraxian) as raids;
- keeps each source's gold apart from its time: the Codex's vendor cost, or a craft's reagents at
  Polestar's Auction House prices (a Darkmoon Faire prize with no gold price adds 2 hours of ticket
  turn-ins instead); with Gold set to None, sources that cost gold are not allowed;
- drops Darkmoon Faire sources unless Faire is on, and holiday sources always (NPC titles name
  them; Polestar's data has no event flag);
- drops every source for the other faction: by Polestar's faction, race and class checks, by the
  NPC's faction, and by place (an NPC only in the other faction's capitals);
- drops PvP rank gear unless PvP is on, and anything on your Forever Leveling BiS blacklist.

**Effort** caps the time per item: Low about 1.5 hours, Medium about 5, High anything.

Group time and pace (`judgeRow`): a quest source marked `group` (an elite kill objective)
gets `GROUP_SECONDS` (30 min). Then `BP.Pace(BP.PaceKey(src))` (Pace.lua) scales the seconds and
the bundle's `runSec`/`base`; the travel added during ordering is scaled by the same factor. Pace
is learned in Pace.lua: a 5 s ticker adds time to `BiSPathChar.pace.timing[itemId]` for the
tracker's current pick while the tracker is shown and the player is not AFK; when the tracker sees
the item arrive, `BP.PaceDone` records spent / estimate (estimate = the pick's `marginal`, with
travel, divided by any pace already applied) in `pace.kinds[key].ratios` (last 8, clamped
0.25-6). `BP.Pace` is the median, clamped 0.5-3, once 2 ratios of the kind exist, else the median
of all once 3 exist, else 1.

## 4. Bundles

Sources in the same dungeon, raid, or on the same mob share runs. Their time together is the
expected number of runs until *every* item has dropped (the expected maximum of their waits),
not the sum. After the first picks, an item whose own time is over the cap is picked when what it
*adds* to runs already planned fits.

## 5. Order and Tonight

Picks are taken greedily by gain per hour of the time each adds (bundles counted once). With a
session budget, only what fits it is planned for tonight; with a gold budget, only what the gold
covers; the rest shows as *Another day* or *Over budget*.

## 6. Picks

Per slot: an item pinned there, else one on your Forever Leveling BiS wish lists, else the best
score with a source your choices allow. Rings, trinkets and one-handers are not picked twice.

Opposed factions (Gelkis and Magram centaurs; Bloodsail Buccaneers and the goblin towns): when picks
need both, the side with the better standing is kept (then the higher value, then by name) and the
other side's picks take their next choice.

## 7. The route and the checklist

For each pick, Polestar's hand-written guide when it has one (`Lookup.CuratedGuide`, read with
`Guides.ReadSteps`), else **Polestar builds the guide** from the chosen source (`Lookup.BuildGuide`:
one step per chain stage). Before each stage whose standing is missing goes Polestar's reputation
guide for that faction (`Guides.ReadSteps`, its branches intact), every step with Polestar's
`when !rep <faction> <standing>` predicate added so the engine passes the rest once the standing is
reached, then a `rep` goal; the block is never split by the travel ordering.
BiS Path then interleaves the picks' steps by travel (`Nav.API.Estimate` from where the last step
ended; each pick's own order kept), and drops a quest taken, finished or handed in twice, a
profession trained twice, and repeated travel. The steps are saved, so the tab survives a reload. The **Checklist** reads the same
steps: materials (with reagents from Polestar's profession guides), reputations, professions,
groups, priced by Polestar's Materials (your Auction House searches or Auctionator) and the
Codex's vendor prices.
