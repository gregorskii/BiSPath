# Changelog

All notable changes to BiS Path. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Spec picker: plan for one of your Forever Leveling BiS spec lines (Holy or Shadow, say, with that
  spec's weapon setup) or Hybrid, the best piece across all of them.
- Gold: each pick shows its price and the footer what the plan costs; a gold budget of None (only
  sources that cost no gold), 100g or 300g leaves what it can't cover for another day.
- The plan and the Polestar route are kept through reloads: the route's tab comes back with its
  steps, and the plan shows as it was until you Optimize again.
- Darkmoon Faire switch: Faire vendors and prizes when the Faire is in town (the tooltip reads the
  game's calendar where the client has one); ticket prizes count about 2 hours of turn-ins.
- A plain-language guide in `docs/guide/`: how BiS Path decides, step by step, with worked examples.

### Fixed

- "Take me there" now hands Polestar's arrow the full place.
- Darkmoon Faire and holiday vendors are no longer planned when they are not there.
- Random chests ("Solid Chest") and other luck under 1%, or with no known chance, are no longer
  planned as a few minutes of farming.
- Optimize gives the same plan for the same settings: ties are broken by item, and items whose data
  is slow to load are estimated instead of dropped.

## [0.1.0] - 2026-12-05

First public version.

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
