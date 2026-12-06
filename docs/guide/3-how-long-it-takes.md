# 3. How long does it take?

**First, it asks Polestar for every way to get the item** and how long each way takes. Polestar
estimates the time from what the source asks:

| Source | How Polestar counts the time |
|---|---|
| Quest | a few minutes, plus its objectives (kills, items), plus any earlier quests in the chain you still need |
| Dungeon drop | the runs you need on average (100 ÷ the drop chance) × **40 minutes** a run |
| Raid drop | the same, × **2 hours** a run |
| Mob drop in the world | the kills you need on average × the time a kill takes at your level |
| Craft | learning the recipe, training, reaching the skill |
| Vendor | a few minutes; longer if you must earn a reputation first |

**Then BiS Path adjusts a few cases:**

- **A quest chain is timed quest by quest.** Polestar counts only ten minutes for each earlier quest
  in a chain; BiS Path counts each one's own objectives (about a minute an item, kills by the mobs'
  level). *Example: the Greatstaff of the Necrokhans comes from Khan Jehn, whose chain includes
  "Mountain of Bones": 426 bones, about 7 hours, not 15 minutes.*
- **A quest chain that needs reputation** counts the climb: about **4 hours per standing** (Polestar's
  own figure), for every stage that wants one, not only the last. *Example: "Brutal Politics" wants
  Friendly with the Magram centaurs; from Neutral, that adds about 4 hours.*
- **A quest done inside a dungeon** gets a dungeon run (40 minutes) added.
- **A quest out in the world with elites to kill** gets **30 minutes** added: finding a group, or
  clearing them solo with care. *Example: "Saving Sharpbeak" ends at the top of Jintha'Alor, among
  elite trolls; Polestar's formula counted about 16 minutes for it.*
- **Gold is kept as gold, not time.** Each source's price (a vendor's price, or a craft's reagents
  at Polestar's Auction House prices) is shown on the row and added up for the plan; your **Gold**
  setting decides how much of it you are willing to spend (see page 7).
- **PvP rank gear** counts the honour you still need, from your current rank: ranks 1–5 take days,
  6–9 weeks, 10–14 months (rank 13 from nothing is about 900 hours). If you already hold the rank,
  it is just a trip to the vendor.
- **Darkmoon Faire prizes** bought with tickets count about **2 hours** of ticket turn-ins each.
- **Raid-only reputations** (Zandalar, Brood of Nozdormu, Hydraxian Waterlords) count as raids.

**Then it keeps the quickest allowed way** for each item.

## Getting there counts

The time on a pick is the whole of it: doing it **and getting there** (Polestar's travel estimate,
from where you are, or from the pick before it in the plan). Hover a pick to see the split, for
example *"~25 min there, ~15 min getting there"*.

## Your pace

Polestar's times are formulas, not timings: nobody times quests for a living, and no public data
says how long they take. The only real timings are **yours**, so BiS Path keeps them:

1. **While a pick is the tracker's current one, and the tracker is on screen**, the time you spend
   in game counts toward it (not while you are away).
2. **When the item reaches your bags**, chat says how long it took against the estimate, and that
   ratio goes into your pace for that kind of content (solo quests, group quests, dungeons, ...).
   **A pick that was already under way when its timing started** (the quest in your log, or a chain
   past its first stage), or one timed at under a third of its estimate, is not counted: its timing
   missed part of the work. Chat says "started part-way: not counted in your pace".
3. **Once two picks of a kind are timed**, estimates for that kind are multiplied by your pace (the
   middle of your last eight, between half and three times). With fewer, your pace over all kinds is
   used once three picks are timed.

*Example: you took 50 minutes for a group quest estimated at 25, and 45 for one estimated at 25:
your pace for group quests is about x1.9, and the next group quest estimated at 30 minutes shows
about 57.* Hover a pick to see the pace used. The Settings tab's **Forget my pace** (or `/bpath reset pace`)
starts over; resetting settings keeps it.

## Effort levels

Your **effort** setting caps the time for any one item:

| Effort | Up to |
|---|---|
| Low | about 1.5 hours per item |
| Medium | about 5 hours per item |
| High | no limit |

These are averages: drops are luck, and you may get one on the first run or the tenth.
