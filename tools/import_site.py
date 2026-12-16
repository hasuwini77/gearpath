#!/usr/bin/env python3
"""Starts a class data file from the gear lists of team-baguette.eu.

    python3 tools/import_site.py seed.json SHAMAN > Data/Shaman.lua

seed.json holds { "preraid": <PreraidClass>, "pvp": <PvpClass> } as the site
keeps them (one pick and its easier alternatives per slot, with a French
source line). Each source line is turned into the short source tuple the
addon reads, and each item is checked on Wowhead's Forever tooltip, which
gives its English name, required level, binding, rank and reputation.

This is a start, run once per class: the Lua file is then kept by hand.
What it cannot know and must be added: the talent tab and role of each spec,
the notes, the raid list, the Tier 0.5 turn-in numbers, and which "quest" is
really a long one (a "chain"). The tests say what is missing.
"""
import json
import re
import sys

import wowhead

SLOTS = {
    "Head": "HEAD", "Neck": "NECK", "Shoulder": "SHOULDER", "Back": "BACK", "Chest": "CHEST",
    "Wrist": "WRIST", "Hands": "HANDS", "Waist": "WAIST", "Legs": "LEGS", "Feet": "FEET",
    "Finger": "FINGER", "Trinket": "TRINKET", "Two-Hand": "TWOHAND", "Main Hand": "MAINHAND",
    "Off Hand": "OFFHAND", "Ranged": "RELIC",
}
DUNGEONS = {
    "Maraudon": "MARA", "Blackrock Depths": "BRD", "Blackrock Spire": "BRS", "Dire Maul": "DM",
    "Scholomance": "SCHOLO", "Stratholme": "STRAT", "Blackmaw Hold": "BLACKMAW",
    "The Drowned City": "DROWNED",
}
ZONES = {
    "Orgrimmar": "ORG", "Vallée de Strangleronce": "STV", "Gangrebois": "FELWOOD",
    "Maleterres de l'Ouest": "WPL", "Maleterres de l'Est": "EPL", "Terres foudroyées": "BLASTED",
    "Silithus": "SILITHUS", "Foire de Sombrelune": "DMF", "bassin d'Arathi": "AB",
    "vallée d'Alterac": "AV",
}
ZONES.update(DUNGEONS)
PROFESSIONS = {"Travail du cuir": "LW", "Couture": "TAILOR", "Forge": "BS", "Enchantement": "ENCH"}
FACTIONS = {
    "Grumegueules": "TIMBERMAW", "Profanateurs": "DEFILERS", "Loup-de-givre": "FROSTWOLF",
    "Chevaucheurs sombrelances": "DARKSPEAR",
    "Timbermaw Hold": "TIMBERMAW", "The Defilers": "DEFILERS", "Frostwolf Clan": "FROSTWOLF",
    "Darkspear Raiders": "DARKSPEAR",
}
STANDINGS = {"Honoré": 6, "Révéré": 7, "exaltée": 8, "Exalté": 8}
BOSSES_FR = {"n'importe lequel des 6 boss": "several bosses", "boss variés": "several bosses"}


def lua_string(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def source(pick, facts):
    """The addon's source tuple, as Lua, from the site's French source line."""
    line = pick["source"]
    dungeon = pick.get("dungeon")
    if dungeon:
        boss = line.split(", ", 1)[1] if ", " in line else ""
        boe = "(BoE)" in boss
        boss = boss.replace(" (BoE)", "").replace(" ou ", " / ")
        boss = BOSSES_FR.get(boss, boss)
        return '{ "dungeon", "%s", %s }' % (DUNGEONS[dungeon], lua_string(boss)), boe
    if line in PROFESSIONS:
        return '{ "craft", "%s" }' % PROFESSIONS[line], False
    if line == "hôtel des ventes":
        return '{ "ah" }', True
    found = re.match(r"quête de l'ensemble T0\.5 .*\((\w+), (\w+)\)", line)
    if found:
        # The turn-in number (1 to 4) is added by hand: see Data/Shaman.lua.
        return '{ "chain", "T05" }', False
    found = re.match(r"quête des 1200 tickets \((.+)\)", line)
    if found:
        return '{ "chain", "DMF" }', False
    found = re.match(r"quête (.+) \((.+)\)$", line)
    if found:
        return '{ "quest", %s, "%s" }' % (lua_string(found.group(1)), ZONES[found.group(2)]), False
    found = re.match(r"vendeur (.+?) \((.+?)\), contre des Tarnished Undermine Reals", line)
    if found:
        return '{ "token", "%s", "%s", "REAL" }' % (found.group(1), ZONES[found.group(2)]), False
    found = re.match(r"vendeur (.+?) \((.+?)\), réputation (.+)", line)
    if found:
        standing = facts.get("standing") or 0
        return '{ "rep", "%s", %d, "%s", "%s" }' % (
            FACTIONS[found.group(3)], standing, found.group(1), ZONES[found.group(2)]), False
    found = re.match(r"vendeur (.+?) \((.+?)\)$", line)
    if found:
        return '{ "vendor", "%s", "%s" }' % (found.group(1), ZONES[found.group(2)]), False
    found = re.match(r"intendant .+ \((.+?)\), réputation (\w+)", line)
    if found:
        faction = FACTIONS.get(facts.get("faction") or "", None)
        if not faction:
            faction = {"AB": "DEFILERS", "AV": "FROSTWOLF"}[ZONES[found.group(1)]]
        return '{ "rep", "%s", %d }' % (faction, facts.get("standing") or STANDINGS[found.group(2)]), False
    found = re.match(r"réputation (.+) \((.+)\)", line)
    if found:
        return '{ "rep", "%s", %d }' % (FACTIONS[found.group(1)], STANDINGS[found.group(2)]), False
    found = re.match(r"honneur, rang (\d+)", line)
    if found:
        seal = ", seal = true" if "sceau" in line else ""
        return '{ "rank", %d%s }' % (int(found.group(1)), seal), False
    raise SystemExit("No rule for the source line: " + line)


def item(pick, indent):
    facts = wowhead.facts(pick["itemId"])
    if not facts:
        raise SystemExit("No Wowhead tooltip for %s (%s)" % (pick["itemId"], pick["item"]))
    if facts["name"].lower() != pick["item"].lower():
        sys.stderr.write("name differs: %s is %r on Wowhead, %r on the site\n"
                         % (pick["itemId"], facts["name"], pick["item"]))
    src, boe = source(pick, facts)
    parts = ["%d" % facts["id"], lua_string(facts["name"])]
    if facts["lvl"]:
        parts.append("lvl = %d" % facts["lvl"])
    if facts["boe"] or boe:
        parts.append("boe = true")
    if pick.get("long"):
        parts.append("long = true")
    parts.append("src = " + src)
    return "%s{ %s }," % (indent, ", ".join(parts))


def spec_list(picks, indent):
    out = []
    counts = {}
    for pick in picks:
        slot = SLOTS[pick["slot"]]
        counts[slot] = counts.get(slot, 0) + 1
        out.append('%s{ slot = "%s",' % (indent, slot))
        out.append(item(pick, indent + "    "))
        for alt in pick.get("alts", []):
            out.append(item(alt, indent + "    "))
        out.append("%s}," % indent)
    return out


def main():
    seed = json.load(open(sys.argv[1]))
    token = sys.argv[2]
    pvp = {spec["spec"]: spec for spec in seed["pvp"]["specs"]}
    out = [
        "local _, ns = ...",
        "",
        '-- First entry of a slot: the piece to aim for. The entries after it are',
        "-- easier stand-ins, best first. Sources and their tuples: see Data.lua.",
        'ns.Data.Register("%s", {' % token,
        '    checked = "%s",' % seed["preraid"].get("updated", seed["preraid"]["checked"]),
        '    faction = "Horde",',
        "    specs = {",
    ]
    for spec in seed["preraid"]["specs"]:
        out.append("        {")
        out.append('            key = "%s",' % spec["spec"])
        out.append("            lists = {")
        out.append("                preraid = {")
        out.append("                    slots = {")
        out.extend(spec_list(spec["picks"], " " * 24))
        out.append("                    },")
        out.append("                },")
        if spec["spec"] in pvp:
            out.append("                pvp = {")
            out.append("                    slots = {")
            out.extend(spec_list(pvp[spec["spec"]]["picks"], " " * 24))
            out.append("                    },")
            out.append("                },")
        out.append("            },")
        out.append("        },")
    out.append("    },")
    out.append("})")
    print("\n".join(out))


if __name__ == "__main__":
    main()
