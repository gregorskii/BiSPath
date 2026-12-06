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

- **A quest done inside a dungeon** gets a dungeon run (40 minutes) added.
- **Gold counts as time.** You tell it how much gold you make in an hour (10, 20 or 40). A price is
  turned into the hours it takes you to earn it. *Example: at 20g an hour, a 100g item adds 5 hours.*
- **Craft reagents** are priced with Polestar's Auction House prices, then turned into time the same
  way.
- **PvP rank gear** counts the honour you still need, from your current rank: ranks 1–5 take days,
  6–9 weeks, 10–14 months (rank 13 from nothing is about 900 hours). If you already hold the rank,
  it is just a trip to the vendor.
- **Darkmoon Faire prizes** bought with tickets count about **2 hours** of ticket turn-ins each.
- **Raid-only reputations** (Zandalar, Brood of Nozdormu, Hydraxian Waterlords) count as raids.

**Then it keeps the quickest allowed way** for each item.

## Effort levels

Your **effort** setting caps the time for any one item:

| Effort | Up to |
|---|---|
| Low | about 1.5 hours per item |
| Medium | about 5 hours per item |
| High | no limit |

These are averages: drops are luck, and you may get one on the first run or the tenth.
