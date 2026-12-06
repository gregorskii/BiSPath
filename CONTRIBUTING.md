# Contributing

Thanks for helping. BiS Path is an add-on **on top of** [Polestar](https://github.com/fitzforge/polestar) and
[Forever Leveling BiS](https://www.curseforge.com/wow/addons/forever-leveling-bis): a
change should add what neither has, never re-implement what one already does.

## Set up

You need LuaJIT (or Lua 5.1) and, for linting, [luacheck](https://github.com/lunarmodules/luacheck).

```sh
tests/run.sh       # all tests
luacheck .         # lint
tools/install.sh   # copy into your AddOns folder (set WOW_FOREVER_ADDONS if it is elsewhere)
```

## Making a change

1. Open an issue first for anything larger than a fix.
2. Keep the add-on's files at the repository root (`BiSPath.toc` lists them).
3. Add or update a test in `tests/` for the behaviour you change: `unit_test.lua` for pure logic,
   `smoke_test.lua` for a whole run. `tests/env.lua` holds the stand-ins for the game and both
   add-ons.
4. Try it in the game, and say in the pull request what you checked.
5. Add a line to `CHANGELOG.md` under *Unreleased*.

## Style

Tabs for Lua, comments that say why, Polestar's look for any UI (`BP.Color`, `BP.Font`,
`BP.Border`). Data from Forever Leveling BiS comes through its API only; Polestar's through
`Polestar.*` at run time. Neither add-on's code, data or art is copied into this repository.
