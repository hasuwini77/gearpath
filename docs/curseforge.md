# Publishing GearPath on CurseForge

The project exists: https://www.curseforge.com/wow/addons/gearpath-forever, project ID `1875832`, created by hand on https://authors.curseforge.com/ (game: World of Warcraft, class: Addons). The TOC carries the id, so every `v*` tag uploads there.

- Name: `GearPath Forever`. Plain `GearPath` was taken on CurseForge; the addon folder, the TOC title and the slash command stay `GearPath`.
- Summary: `A gear to-do list for WoW Forever: the next thing to do and the pieces it gives, easiest first.`
- Description: `docs/curseforge-description.md`, English block then French block, Markdown editor.
- Categories: Bags & Inventory as the main one, Quests & Leveling as the second.
- License: MIT License.
- Source: `https://github.com/hasuwini77/gearpath`. Issues: `https://github.com/hasuwini77/gearpath/issues`.
- Logo: `docs/media/logo.png` (512 px, painted icon).

## Automatic uploads

1. `## X-Curse-Project-ID: 1875832` in `GearPath.toc`.
2. The API token as a repository secret: `gh secret set CF_API_TOKEN --repo hasuwini77/gearpath`.
3. Add the version's entry to `CHANGELOG.md`, then tag and push: `git tag vx.y.z && git push origin vx.y.z`.

The release workflow runs the tests, builds `GearPath-<tag>.zip`, attaches it to a GitHub release and uploads it to CurseForge. The packager reads `## Interface: 16001` and files the upload under WoW Forever.

Check the addon in the game before a tag: the tests run against a mocked client.
