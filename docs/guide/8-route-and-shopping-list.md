# 8. The route and the shopping list

## The route

**First, for each pick, Polestar itself builds the steps** to get it from the source BiS Path
chose. **If Polestar has a hand-written guide for that item** (a class quest guide, for example),
those steps are used: they carry its tips and warnings. Otherwise Polestar builds them: for a quest,
**one step per stage of the chain**, from picking it up to handing it in, with the objectives in
between (Polestar tours those in the best order by place).

**Then, if a stage needs a reputation you don't have yet**, Polestar's own reputation guide for that
faction goes in just before it, as it is: its tips, and its own choices (the Desolace guide, for
example, follows the Gelkis or the Magram depending on which clan's quests you picked up). Every one
of those steps carries Polestar's own check "while below the standing you need", so **as soon as
you reach it, Polestar skips the rest of that guide by itself** and the route goes on to the stage
that needed it. With no reputation guide in Polestar, a single step names the standing to reach.

**Then BiS Path puts all the stages in one line, by travel.** Each chain keeps its own order (a stage
never comes before the one it needs), but the next stage is always the quickest to reach from where
the last one ended, from any of your picks. That way you finish what's in a zone before flying off.
The guide goes into its own Polestar tab (your levelling guide stays where it is).

**Then it removes repeats**: a quest you'd take, finish or hand in twice, a profession you'd train
twice, or the same trip twice in a row.

![The BiS Path route in Polestar's guide window](../media/screenshots/polestar-route.png)

The route and your plan are saved: after a `/reload` the tab comes back with the same steps.

## The tracker

While you play, a small window shows **the pick you're after now** (the first one in the route's
order you don't have yet), **what to do next** for it (the next quest stage and who gives it, a
reputation to reach, a dungeon to run, a vendor), and **the next picks**. They tick off as they reach
your bags or you equip them. **Click a pick in its list to do that one now**: the tracker follows it
until you have it (right-click for its details). `/bpath tracker` shows or hides it.

![The tracker](../media/screenshots/tracker.png)

## The Checklist

It reads the same steps and adds them up:

- **Money**: vendor prices and Auction House prices Polestar knows (from your own searches, or
  Auctionator). Items with no price yet are counted, so you know to look them up once.
- **Shopping list**, in three parts:
  - **Auction House**: things nothing drops or sells (buy them, or gather or craft them).
  - **Vendors**: with their prices.
  - **Picked up along the way**: drops from your quests and runs; nothing to buy.
- **Reputation**, **professions** and **groups to find** (dungeons and elite quests).

**Tick boxes tick themselves** as items arrive in your bags, bank or mail. Click a row to tick it by
hand (a friend is sending it, for example).

![The Checklist: money and the shopping list](../media/screenshots/checklist.png)

![The Checklist: groups to find and the items](../media/screenshots/checklist-groups.png)

## Upgrades where you are

An MMO is about discovery as much as chasing items. While you level, BiS Path looks at **the zone
you are in**, plan or no plan, and tells you what is worth having here:

1. **It reads which quests reward gear and where their givers stand** (Polestar's data, once per
   session, in the background).
2. **It keeps the ones you can take now**, by Polestar's own rule: your level, faction, race and
   class, the quests you have done or hold, earlier quests in a chain.
3. **It asks Forever Leveling BiS whether the reward is an upgrade** (the best of a choice of
   rewards), for the spec you plan for, at or above your **Upgrade at least** setting.
4. **It checks how long the item stays good**: at each later level, with Forever Leveling BiS's
   weights for that level, is there an item you can reasonably get (quests, dungeons, crafts,
   vendors of your faction; no raids, PvP rank gear or world drops) that is 10% better? If not for
   5 levels or more, the item **lasts to** that level, and it comes first. *Example: gloves at 50
   that nothing beats until 55 show "lasts to 55": worth getting while you are here, even at +15%.*
5. **With a plan, items the plan already chases are left out** (they are the tracker's picks).

The tracker shows them under *"In <zone>"* (three at most), then **Soon**: quests here that open
at your next two levels. Click one for Polestar's arrow to the quest giver; hover a quest giver and
its tooltip says the same.

**Full or hints.** Too much detail spoils discovery, so the heading has a switch: **Full** shows
the item, the quest and the arrow; **Hints** only that an upgrade waits here, for which slot and
how long it lasts. You find it.

**In chat:** entering a zone with upgrades says so (*"Burning Steppes: 2 upgrades for you here"*);
leaving one you spent a few minutes in names lasting or big upgrades you didn't take (*"Left the
Hinterlands with upgrades still there: Saving Sharpbeak (+86% Trinket)"*); a new level names the
upgrade quests it just opened here, in one line with how much your gear improved. The **Settings**
tab sets how much is said in chat (All, Important, Off), turns the tracker list and the tooltip
lines on or off, and chooses full detail or hints.
