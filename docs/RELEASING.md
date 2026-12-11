# Releasing

1. Update `CHANGELOG.md`: move *Unreleased* into a new `## [x.y.z] - YYYY-MM-DD` section.
2. Check: `tests/run.sh`, `luacheck .`, and a run in the game.
3. Commit, then tag and push: `git tag vX.Y.Z && git push origin main vX.Y.Z`.
4. The **Release** workflow tests, builds `BiSPath-X.Y.Z.zip` (version filled in) and makes the
   GitHub release with the changelog's notes.
5. **CurseForge** (by hand for now, as Polestar does for Forever): upload the zip from the GitHub
   release to the BiS Path project.
   - Game version: **Forever** (the current client, e.g. 1.60.1)
   - Release type: Release (CurseForge lists a project only once it has one)
   - Relations: **Required dependency** on Polestar and on Forever Leveling BiS
   - Changelog: the version's section from `CHANGELOG.md`
   - Images: `docs/media/icon-400.png` as the avatar, and the screenshots in
     `docs/media/screenshots/` for the gallery (plan, start, options, quests, dungeons, gear, gear-tooltip, pick-menu, polestar-route, checklist, checklist-groups, tracker)

`tools/package.sh X.Y.Z` builds the same zip locally into `dist/`.

## Later: automatic CurseForge uploads

Once CurseForge's upload API is confirmed to accept the Forever game version, add a
`CF_API_KEY` repository secret and an upload step to `release.yml` (the project ID, 1854889, is in
`BiSPath.toc` as `## X-Curse-Project-ID`).
