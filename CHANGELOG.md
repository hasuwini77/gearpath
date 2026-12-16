# Changelog

## Unreleased

- **Click a piece to see the way to it**: where to go, what to do there, the zone and the position, and an arrow (DropOff's whole trip when it offers one, else TomTom, else the game's map pin). A quest leads to its giver, then to the dungeon, then back. The way holds when the window closes, until the piece is yours.
- Ticking a piece by hand is now a click on the box at the left of its row. A click on the row shows the way.
- `/gearpath debug` also records every place with the name this client gives its zone, and what points the way. It records what is worn in every slot, in the lists or not, and when the bank was last read.
- New files: quit the game and start it again after this update, `/reload` is not enough.
- **The Pre-raid lists are now Wowhead's**, in its order, read again from its Forever guides: Elemental of 14 December 2026, Enhancement of 12 December, Restoration of 29 November. The date of the guide shows at the bottom of the window.
- **Elemental has a raid list**: Wowhead's first one, a piece per slot from Hyjal Summit, The Barrow Deeps and Onyxia's Lair. Wowhead has none for Restoration and calls Enhancement's a placeholder: their notes say so.
- The tooltip gives Wowhead's word for each piece of the slot: BiS, great, good, option.
- A main hand and an off hand, or a two-hand weapon: the list shows the two-hand one to who holds one, and the tooltip of the main hand gives the two-hand pieces.
- New sources: rare enemies in the world, ordinary enemies of a dungeon, The Shaper's Terrace, the Sunken Temple, Mount Hyjal, Warsong Gulch.

## 0.2.0

- **Next step** at the top of the window: the one thing to do now ("Run Dire Maul") and the pieces it gives, as icons to hover. It is the easiest source that still has a piece you can wear at your level. A character too low for what is left is told the level to reach.
- `/gearpath next` says the next step and its pieces in chat. A piece you just obtained is followed by the next step.
- Dungeons now come before crafted and auction house pieces: a run gives its pieces for free. **Fast** picks a dungeon drop before a crafted piece of the same slot.
- The spec is also read from Forever's talent tree, and follows a dual spec switch or a respec. A spec picked by hand holds until the talents change spec.
- The Raid note no longer says the raids are about to open. Their loot is still not listed.
- `/gearpath debug` also records how the talents were read.

## 0.1.0 (2026-11-28)

First version. Not tested in the game yet.

- A window with the gear to-do list of your spec: one row per slot, grouped by source, easiest first.
- Horde Shaman: Restoration, Enhancement, Elemental.
- Three lists: Pre-raid, PvP, Raid (the access to Onyxia's Lair only: no raid loot is published before 9 December 2026).
- Best or Fast: the strongest piece of each slot, or the easiest good one.
- A long haul (reputation, Tier 0.5, PvP rank, rare world drop) comes with an easier piece to wear meanwhile.
- Pieces worn, in the bags or in the bank are ticked on their own; a click ticks one by hand.
- Hover a row for the source and the other pieces of the slot.
- English and French.
- `/gearpath`, `/gearpath minimap`, `/gearpath debug`.
