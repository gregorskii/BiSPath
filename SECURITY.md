# Security

## What BiS Path can and cannot do

BiS Path is a World of Warcraft add-on: Lua that the game runs in its sandbox.

- It makes **no network requests** (the game gives add-ons none) and has **no dependencies** it
  ships or downloads.
- It **stores** only its own settings, in `BiSPathDB` and `BiSPathChar` (SavedVariables).
- It **reads** Forever Leveling BiS's API and saved wish lists and blacklist, and Polestar's data,
  in the game. It **never writes** to either add-on's data.
- It **never calls protected functions** or touches secure frames, and refuses to plan or build a
  route in combat.

## Reporting a problem

Please report a security problem privately through GitHub's
[security advisories](https://github.com/gregorskii/BiSPath/security/advisories/new) rather than an
issue. You can expect an answer within a week.

## In the repository

Every push and pull request is linted (luacheck), tested, and scanned for committed secrets
(gitleaks). GitHub Actions are pinned to commit SHAs and kept up to date by Dependabot.
