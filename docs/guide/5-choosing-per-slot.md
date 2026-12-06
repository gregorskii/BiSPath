# 5. Choosing per slot

**For each slot, it chooses in this order:**

1. **An item you pinned to that slot** (right-click, *Pin*).
2. **Otherwise, an item on one of your Forever Leveling BiS wish lists** (if *Use FLBiS wish lists*
   is on). Starring an item in Forever Leveling BiS is the easiest way to tell BiS Path what you want.
3. **Otherwise, the best-scoring item** with a source you allow (see pages 3 and 4).

**Item level** only matters as a tie-breaker: Forever Leveling BiS's score already counts every stat
for your spec, which item level only hints at. Two items with exactly the same score go to the
higher item level. With **Prefer higher item level** on, an item within **2%** of the best score wins
if its item level is higher (its tooltip says so).

**Then it makes sure nothing is picked twice**: the same ring can't fill both ring slots, the same
trinket both trinket slots, or the same one-hander both hands.

**Example:** for the neck slot, you starred *Museum Keeper's Chain* in Forever Leveling BiS. Even if
another neck scores a little higher, BiS Path picks the chain, marks it with a star, and tells you
in its tooltip that it came from your wish list.

The four next-best choices for each slot are kept: right-click a row, *Pick instead*.

![A pick's menu: pin, skip, pick instead](../media/screenshots/pick-menu.png)

## Sides you can't take both of

**Some factions are at war:** you can only climb with one. Desolace's **Gelkis** and **Magram**
centaurs (each one's quests and kills cost you the other), and the **Bloodsail Buccaneers** against the
goblin towns.

**If your picks need both sides**, BiS Path keeps one side:

1. **First, the side you already stand better with.**
2. **If that's equal, the side whose picks are worth more to you.**
3. **If that's equal too, the first by name**, so the plan is always the same.

The other side's picks are swapped for their next choice, or left empty. The row's tooltip says why,
and the Checklist names the side it planned for.
