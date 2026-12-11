# How BiS Path decides: the plain-language guide

This folder explains, step by step and without code, how BiS Path picks your gear and plans your
time. Every rule is written so you can check it against what you see in the game.

![BiS Path before planning: the choices, then Optimize](../media/screenshots/start.png)

![More options: time tonight, gold, preferences](../media/screenshots/options.png)

![The plan: a row per slot with its source, effort and gain](../media/screenshots/plan.png)

## The whole thing in eight steps

1. **First, it lists every item you could wear** at your target level. → [1. What it picks from](1-what-it-picks-from.md)
2. **Then it asks Forever Leveling BiS how good each one is** for your spec. → [2. How good is an item?](2-how-good-is-an-item.md)
3. **Then it asks Polestar where each one comes from and how long that takes**, adding gold as time. → [3. How long does it take?](3-how-long-it-takes.md)
4. **Then it throws out what you can't or don't want to get**: the other faction, events, PvP, your blacklist. → [4. What it leaves out](4-what-it-leaves-out.md)
5. **Then it picks the best item per slot** that fits your effort level. → [5. Choosing per slot](5-choosing-per-slot.md)
6. **Then it takes a second look at items that share runs** with ones already picked. → [6. Sharing runs](6-sharing-runs.md)
7. **Then it puts the picks in order, best value first**, and fits them into your time and gold. → [7. Tonight and your budget](7-tonight-and-budget.md)
8. **Finally, it builds the Polestar route and the shopping list.** → [8. The route and the shopping list](8-route-and-shopping-list.md)

Want to check a result yourself? → [9. Check it yourself](9-check-it-yourself.md)

## Who does what

BiS Path needs two other add-ons: [Forever Leveling BiS](https://www.curseforge.com/wow/addons/forever-leveling-bis) (on CurseForge) and
[Polestar](https://github.com/fitzforge/polestar).

| | Forever Leveling BiS | Polestar | BiS Path |
|---|---|---|---|
| How good an item is for you | ✔ | | |
| Your wish lists and blacklist | ✔ | | |
| Which items exist and who can wear them | | ✔ | |
| Where an item comes from, how long it takes | | ✔ | |
| Routes, the arrow, prices | | ✔ | |
| **Choosing** what's worth your time | | | ✔ |

BiS Path never makes up a score or a drop chance: those come from the other two add-ons. What it
adds is the choosing, and every choice follows the rules in these pages.

The technical version, for developers: [../HOW_IT_WORKS.md](../HOW_IT_WORKS.md).
