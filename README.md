# GearPath

A gear to-do list for **WoW Forever** (interface 16001). Pick a spec, follow the list from the easiest piece to the hardest. English and French.

The first version covers the **Horde Shaman**: Restoration, Enhancement and Elemental. Other classes are one data file each (see [Adding a class](#adding-a-class)).

The logic runs against a mocked client in the tests. If something looks wrong in the game, `/gearpath debug` writes what is needed to fix it.

## What it does

- **Next step**, at the top: the one thing to do now ("Run Dire Maul") and the pieces it gives. It is the easiest source that still has a piece you can wear at your level. `/gearpath next` says it in chat.
- Three lists per spec: **Pre-raid**, **PvP** and **Raid**.
- One row per slot: the piece to aim for, and where it comes from.
- Rows are grouped by source, easiest first: quests in the world, vendors, dungeons from the lowest to the highest, crafted or auction house, long quest lines, rare world drops, the dungeon currency vendor, reputations, PvP vendor, PvP ranks. A run gives its pieces for free, so buying comes after the dungeons.
- The list opens on the spec of your talents and follows a dual spec switch. Pick another spec to plan its gear: the pick holds until your talents change spec.
- **Best** aims for the strongest piece of each slot. **Fast** aims for the easiest good one.
- When the piece to aim for is a long haul (a reputation, Tier 0.5, a PvP rank), the list adds an easier piece to wear meanwhile.
- Hover a row: the game's tooltip, the source, and the other pieces of that slot, best first.
- Pieces you wear, carry or keep in the bank are ticked on their own. The bank is read when you open it.
- Click a row to tick it yourself (a piece on an alt or in the mail). Shift-click links it in chat.
- A piece that needs a profession to be worn is only shown to those who already wear it.

The Raid list holds one row for now: the access to Onyxia's Lair. The raids opened on 9 December 2026; their loot is not listed yet.

## Commands

- `/gearpath` (or `/gpath`), or a click on the minimap icon: open or close the list.
- `/gearpath next`: say the next step and its pieces in chat.
- `/gearpath minimap`: hide the minimap icon or bring it back.
- `/gearpath debug`: save a snapshot for bug reports.

## Install

Copy the `GearPath` folder into `World of Warcraft/_forever_/Interface/AddOns/`, then **quit and restart the game**: a new addon folder is not seen by `/reload`.

From a clone of this repository:

```sh
WOW_DIR="/path/to/World of Warcraft" tools/install.sh
```

## Where the lists come from

Every item id, name, required level and binding is checked against Wowhead's Forever tooltips (`tools/verify_items.py`). The picks themselves come from published guides, which disagree with each other and change often. [docs/sources.md](docs/sources.md) says what was read, what was verified and what was not.

The date the lists were last checked shows at the bottom of the window.

## Reporting a wrong list

1. Type `/gearpath debug`, then `/reload`.
2. Attach `WTF/Account/<account>/SavedVariables/GearPath.lua` to your issue.

The snapshot holds your class, level, talent points per tree, the list pieces you own and where they were found, and which game functions exist. Nothing else.

## Adding a class

1. Copy `Data/Shaman.lua` to `Data/<Class>.lua` and call `ns.Data.Register("<CLASSTOKEN>", { ... })`. The format is described at the top of `Data.lua`.
2. Add the file to `GearPath.toc` after `Data\Shaman.lua`, and to `FILES` in `tests/run.lua`.
3. Add any new zone, faction or quest line name to `Locales.lua`, in English and in French, and any new dungeon to `Data.DUNGEONS` with the level it opens at.
4. Run `luajit tests/run.lua` and `python3 tools/verify_items.py`.

A quest that asks for a dungeon run or a long farm is a `chain`, never a `quest`: a `quest` in the open world is listed first, as the easiest thing to do.

## Development

```sh
luajit tests/run.lua            # the addon against a mocked game
python3 tools/verify_items.py   # every piece against Wowhead (network, cached in tools/.cache)
```

## License

MIT. See [LICENSE](LICENSE).
