# Sources

Pre-raid and Raid lists, and the places: Wowhead, read on **2026-12-16**. PvP lists: checked on **2026-11-28**. Guides for Forever change within days; Blizzard announced item and Restoration Shaman buffs in the middle of December, so expect the next versions of the guides to move pieces.

## What was read

| Source | Used for | Read on |
|---|---|---|
| Wowhead Forever item tooltips (`nether.wowhead.com/forever/tooltip/item/<id>`) | English and French names, required level, binding, set bonuses, rank and reputation requirements | 2026-11-28 |
| Wowhead Forever quest tooltips (`.../tooltip/quest/<id>`) | What each quest asks for | 2026-11-28 |
| Wowhead Forever "BiS gear" guides: Elemental (updated 2026-12-14), Enhancement (2026-12-12), Restoration (2026-11-29) | The Pre-raid and Raid lists: the pieces, their order, their rank and their source | 2026-12-16 |
| Wowhead Forever item, npc, quest and raid pages | The sources the guides leave out, the Horde side of a quest or a vendor | 2026-12-16 |
| [team-baguette.eu](https://team-baguette.eu) PvP pages, which compare three published Forever guides per spec | The PvP lists: the most quoted piece per slot and its easier alternatives | 2026-11-23 |
| The group finder level ranges shipped with the ForeverDungeonJournal addon | The level each dungeon opens at, which orders the dungeons | 2026-11-28 |

## How Wowhead's lists are read

`tools/import_wowhead.py` writes them from the saved guide pages. It keeps every row, in Wowhead's order, except:

- **Alliance pieces.** The guides show the Alliance side by default. Premier Linkmail becomes Premier Ringmail; the Alliance half of a pair (Songstone of Ironforge, Sageclaw, the Grand Marshal weapons, the Expeditionary spellblade, the Vilebranch trinkets) is left out.
- **Pieces "of Magic", "of Healing"** and the like. Their stats are drawn at random: owning the item does not mean owning the right one. Left out: Triumphant Skullcap, the Masterwork set, Master's Cloak, Archivist Cape, Darkwater Bracers, Tearfall Bracers, Slaghide Gauntlets, Runed Ring.
- **General's Mail Leggings**, listed for Elemental: the item has no page on Wowhead Forever.

Rings and trinkets have one table on Wowhead and two slots on the character: the rows go to one slot and the other in turn, so the two best are the two aims.

Raid lists: only Elemental has one on Wowhead, marked "a work in progress". Enhancement's raid set is called "just a placeholder", Restoration has none.

## Where the places come from

`Places.lua` holds the positions, each read on 2026-12-16 on the Wowhead Forever page of the npc, the quest or the dungeon, in percent of the zone's map. The map ids are the ones those pages give, or the client's own zone ids; `/gearpath debug` writes the name the client gives each one. No position comes from another addon.

Not found, so not in the addon:

- **The Darkreaver Menace**: the Horde giver. The way leads to Scholomance.
- **The Watchers**: no page places their vendor.
- **Prince Skaldrenox**: where he is summoned in Silithus.
- **Dire Maul**: one entrance is known, not which wing it opens on.
- **Stratholme**: two doors are known. Which bosses are behind which is not on the pages read, so the way leads to the main gate and names the other door.
- **The Barrow Deeps**: two entrances. The way leads to the Mount Hyjal one and names the other.
- **The PvP vendors**: the position is that of the blue shoulders' vendor for armor, and of the rank 14 staff's for weapons. The other pieces may be sold a few steps away.

## Verified

Checked by `tools/verify_items.py` for all 258 items (290 rows): the id exists on Forever, the English name, the required level, whether it binds when equipped, the rank or reputation the tooltip asks for, and whether a profession is needed to wear it.

Read on the tooltips by hand:

- **PvP sets.** Blue and epic pieces belong to different sets.

  | Spec | Blue set (Horde) | 2 blue pieces | Epic set | 2 / 3 / 6 epic pieces |
  |---|---|---|---|---|
  | Restoration | Champion's Wartide (Premier Ringmail) | +44 healing, +15 spell damage | Warlord's Wartide | +20 Stamina / +2% Shock crit / +44 healing |
  | Elemental | Champion's Thunderfist (Premier Mail) | +23 spell damage and healing | Warlord's Thunderfist | +20 Stamina / +2% Shock crit / +23 |
  | Enhancement | Champion's Earthshaker (Premier Linked) | +40 attack power | Warlord's Earthshaker | +20 Stamina / +2% Shock crit / +40 attack power |

  So the bonus Wowhead's healer guide wants (two blue pieces, +44 healing) is lost on a piece turned epic until six epic pieces are worn. Wrists and waist are in no set.
- **Seals.** The Premier Emboldened seals ask for rank 8 (wrist, waist), 9 (feet), 10 (hands), 12 (shoulder, legs), 13 (head, chest). Weapons ask for rank 14, the Greater Insignia of the Horde for rank 2.
- **Tier 0.5 (The Five Thunders).** Four turn-ins to Mokvar in Orgrimmar, each taking the dungeon set piece of the same slot: *An Earnest Proposition* (wrists, plus 15 Silithus Venom Samples and 20 gold), *Just Compensation* (waist, hands), *Anthion's Parting Words* (feet, legs, shoulders), *Saving the Best for Last* (head, chest). Wowhead's guides give "Tier 0.5 Quest Chain" as the source of every piece. No vendor sells them.
- **Quests that are not easy quests.** *In Dreams* ends with an escort out of Hearthglen and is the eighth quest of its line. *It's Dangerous to Go Alone* is the thirteenth. *Falrin's Vendetta* asks for 25 Ogre Warbeads from Dire Maul or Blackrock Spire. *1200 Tickets* is 1200 Darkmoon Faire tickets. They are listed under "Long quests and farms".
- **Crafted, bound when picked up.** Totem of Thunder, Polished Driftwood Icon, Mender's Mail Gauntlets, Frozen Heart of the Mountain and Dormant Heart of the Mountain.

## Not verified

- **Where each piece drops.** Boss and quest names come from the guides. A tooltip does not give a source, and nothing here was checked in the game.
- **Whether the PvP vendors are open.** Blizzard said they were closed at launch (5 November 2026); no reopening was found by 28 November.
- **PvP prices and the rank asked for the blue pieces.** Guides give honor and battleground mark prices; Blizzard mentions a rank without a number; Wowhead's item pages show none.
- **The dungeon currency.** One Tarnished Undermine Real per level 55+ dungeon boss per day is in the wiki; prices at Pix Xizzix come from a boosting site only.
- **Whether a crafter can make a bind-on-pickup piece for someone else.**
- **Hammer of Revitalization.** Isalien was a boss summoned by the Tier 0.5 quest line in Classic. Not rechecked on Forever, so the piece is listed under "Long quests and farms" and says so.
- **The bank's bag numbers.** The bank scan reads bag -1 and the bags after the carried ones, as Classic does. `/gearpath debug` records the client's own numbering to settle it.
- **The length of the *In Dreams* line in the game.** A Stratholme run is part of it in Classic.
- **Band of the Bound Wyrm.** Its page says "Dreambound Cache" and no raid. It is listed under Hyjal Summit because a boss there is called Nythus the Dreambound.
- **Prince Skaldrenox.** The guide names the boss of the Elemental Focus Band. How he is summoned is what Classic did, not rechecked on Forever.
- **The Horde side of battleground rewards.** The tooltips name both factions, so Alterac Valley, Arathi Basin and Warsong Gulch pieces are listed under the Horde one.
- **How the spec is read on Forever.** The talents are one trait tree per class; the ranks bought are summed per third of its width, taken as the three talent tabs. `/gearpath debug` records the points found per tab to check it.
- **French names of quests and bosses.** They stay in English in the lists. Item names come from the game client in its own language.

## Common claims, checked

Claims taken from an AI-written gearing answer for a Horde Restoration Shaman, each checked against the sources above.

| Claim | Verdict |
|---|---|
| "Buy the Premier **Linkmail** shoulders and boots" | Wrong faction. Linkmail is the Alliance set (Lieutenant Commander's Wartide). The Horde pieces are Premier **Ringmail** Pauldrons and Walkers (Champion's Wartide). Same stats, same bonus. |
| "Two pieces give +44 healing" | True for the blue set of either faction. The epic set gives +20 Stamina at two pieces and the +44 healing at six. |
| "Polished Driftwood Icon is the best relic" | It is a level 20 crafted relic, and Wowhead's Restoration guide does rank it first at 60 (8% of mana regeneration while casting). The Pre-raid list follows it. The Icon binds when picked up, so it may ask you to be the enchanter. |
| "Wear mail and a shield in PvP", followed by cloth pieces and daggers | The cloth and dagger picks come from the PvE healing list, where armor matters less. The PvP list here keeps mail, a one-hand weapon and a shield. |

Two more claims from the same answer are not about gear and were not settled: that a dual-spec action bar bug was fixed on 13 November (an addon page still described it on 27 November), and a "Ghost Wolf Deep Restoration" build (found in none of the guides read).
