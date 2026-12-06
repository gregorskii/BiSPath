# 2. How good is an item?

**BiS Path never scores items itself. It asks Forever Leveling BiS.**

**If you plan for your current level**, it uses Forever Leveling BiS's own score: the same number
its tooltips use.

**If you plan for another level** (for example *Pre-BiS 60* while you are 50), Forever Leveling BiS
can't score for that level directly, so BiS Path takes Forever Leveling BiS's stat weights *for
level 60* and adds up the item's stats with them. This is an estimate: it leaves out set bonuses
and special effects. The item's tooltip says so when it applies.

## The numbers you see

- **% of best**: the item's score compared with the best item found for that slot *from any
  source*, even ones you've switched off. 80% means it is four fifths as good as the best item.
  So with raids off, a quest item can show 49% because a raid item is the best.
- **Gain**: Forever Leveling BiS's gain over what you are wearing (the green number on its
  tooltip). **"have"** means it is no better than what you wear.

## Which spec: Holy, Shadow or Hybrid

The **Specs** row has one button per spec you set up in Forever Leveling BiS (Settings, spec lines),
and **Hybrid**.

- **One spec (for example Shadow)**: it scores with that spec's weights and gains only, and fills
  your hands the way that spec's weapon setup says.
- **Hybrid**: it scores every spec. Then, for each item, it works out its share of the best for
  *each* spec and averages them.

**Example:** an item that is 96% of the best for holy and 88% for shadow averages 92%. An item that
is 100% for holy but 50% for shadow averages 75%. The first one wins: it is good for both.

The row shows both numbers, like `96 · 88`. An item counts as "have" only if it is no upgrade for
*any* of your specs.
