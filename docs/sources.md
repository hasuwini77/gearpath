# Sources

Lists last checked: **2026-11-28**. Guides for Forever change within days; the raids opened on 9 December 2026 and change the lists again.

## What was read

| Source | Used for | Read on |
|---|---|---|
| Wowhead Forever item tooltips (`nether.wowhead.com/forever/tooltip/item/<id>`) | English and French names, required level, binding, set bonuses, rank and reputation requirements | 2026-11-28 |
| Wowhead Forever quest tooltips (`.../tooltip/quest/<id>`) | What each quest asks for | 2026-11-28 |
| Wowhead Forever class guides (Restoration, Enhancement, Elemental "BiS gear" pages, updated 2026-11-25 and 2026-11-26) | Picks, and the source of each pick | 2026-11-28 |
| [team-baguette.eu](https://team-baguette.eu) pre-raid and PvP pages, which compare three published Forever guides per spec | The starting lists: the most quoted piece per slot and its easier alternatives | 2026-11-23 |
| The group finder level ranges shipped with the ForeverDungeonJournal addon | The level each dungeon opens at, which orders the dungeons | 2026-11-28 |

## Verified

Checked by `tools/verify_items.py` for all 210 items (241 rows): the id exists on Forever, the English name, the required level, whether it binds when equipped, the rank or reputation the tooltip asks for, and whether a profession is needed to wear it.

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
- **Quests that are not easy quests.** *In Dreams* ends with an escort out of Hearthglen. *Legplates of the Chromatic Defier* asks for a Chromatic Carapace, 10 Brilliant Chromatic Scales, 10 Blood of Heroes and 5 Skin of Shadow. *Superior Armaments of Battle - Friend of the Dawn* asks for 30 Insignias of the Dawn and 30 of the Crusade. *Veteran's Battlegear* asks for Cenarion badges and Honored with the Cenarion Circle. *1200 Tickets* is 1200 Darkmoon Faire tickets. They are listed under "Long quests and farms".
- **Spiritcaller pieces** bind when equipped and Wowhead lists them as Leatherworking crafts: they are not raid drops.
- **Crafted, bound when picked up.** Totem of Thunder, Mender's Mail Bracers and Polished Driftwood Icon. Knowledge of the Timbermaw and Rugged Mantle of the Timbermaw also require Tailoring (290) to be worn.

## Not verified

- **Where each piece drops.** Boss and quest names come from the guides. A tooltip does not give a source, and nothing here was checked in the game.
- **Whether the PvP vendors are open.** Blizzard said they were closed at launch (5 November 2026); no reopening was found by 28 November.
- **PvP prices and the rank asked for the blue pieces.** Guides give honor and battleground mark prices; Blizzard mentions a rank without a number; Wowhead's item pages show none.
- **The dungeon currency.** One Tarnished Undermine Real per level 55+ dungeon boss per day is in the wiki; prices at Pix Xizzix come from a boosting site only.
- **Whether a crafter can make a bind-on-pickup piece for someone else.**
- **Hammer of Revitalization.** Isalien was a boss summoned by the Tier 0.5 quest line in Classic. Not rechecked on Forever, so the piece is listed under "Long quests and farms" and says so.
- **The bank's bag numbers.** The bank scan reads bag -1 and the bags after the carried ones, as Classic does. `/gearpath debug` records the client's own numbering to settle it.
- **The quest lines behind *In Dreams* and *The Argent Hold*.** Their length (a Stratholme run each) is the Classic one.
- **Raid loot.** Barrow Deeps, Hyjal Summit and Onyxia's Lair opened on 9 December 2026. Their loot was not read yet: the Raid list holds the access to Onyxia only.
- **How the spec is read on Forever.** The talents are one trait tree per class; the ranks bought are summed per third of its width, taken as the three talent tabs. `/gearpath debug` records the points found per tab to check it.
- **French names of quests and bosses.** They stay in English in the lists. Item names come from the game client in its own language.

## Common claims, checked

Claims taken from an AI-written gearing answer for a Horde Restoration Shaman, each checked against the sources above.

| Claim | Verdict |
|---|---|
| "Buy the Premier **Linkmail** shoulders and boots" | Wrong faction. Linkmail is the Alliance set (Lieutenant Commander's Wartide). The Horde pieces are Premier **Ringmail** Pauldrons and Walkers (Champion's Wartide). Same stats, same bonus. |
| "Two pieces give +44 healing" | True for the blue set of either faction. The epic set gives +20 Stamina at two pieces and the +44 healing at six. |
| "Polished Driftwood Icon is the best relic" | It is a level 20 crafted relic, and Wowhead's Restoration guide does rank it first at 60 (8% of mana regeneration while casting). The list here keeps Tidal Totem first, the pick of the other guides, and the Icon second: it binds when picked up, so it may ask you to be the enchanter. |
| "Wear mail and a shield in PvP", followed by cloth pieces and daggers | The cloth and dagger picks come from the PvE healing list, where armor matters less. The PvP list here keeps mail, a one-hand weapon and a shield. |

Two more claims from the same answer are not about gear and were not settled: that a dual-spec action bar bug was fixed on 13 November (an addon page still described it on 27 November), and a "Ghost Wolf Deep Restoration" build (found in none of the guides read).
