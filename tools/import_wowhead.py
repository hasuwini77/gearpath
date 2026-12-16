#!/usr/bin/env python3
"""Writes the pre-raid and raid lists of a class from Wowhead's own guides.

    python3 tools/import_wowhead.py <folder> Shaman            rewrites Data/Shaman.lua
    python3 tools/import_wowhead.py <folder> Shaman --check    only says if it would change

<folder> holds the "BiS gear" guide page of each spec, saved as HTML from a
browser (a plain download gets an empty page). The pages are not kept in this
repository. The file names do not matter: each page says which guide it is.

The order of the pieces, their rank ("BiS", "Great"...) and where they come
from are Wowhead's. Names, levels, binding and reputations come from its
tooltips. Only the text between the "wowhead" marks of the data file is
replaced: the notes, the PvP lists and the rest are kept by hand.

A guide shows the Alliance side by default, and some sources are free text:
the tables below say what to do with those. A source this tool cannot read is
an error, never a guess.
"""
import glob
import json
import os
import re
import sys

import wowhead

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# The sections of a guide, and the slots of the addon in the order it lists them.
SECTIONS = {
    "Head": "HEAD", "Neck": "NECK", "Shoulders": "SHOULDER", "Back": "BACK", "Chest": "CHEST",
    "Wrists": "WRIST", "Hands": "HANDS", "Waist": "WAIST", "Legs": "LEGS", "Feet": "FEET",
    "Rings": "FINGER", "Trinkets": "TRINKET", "1H Weapons": "MAINHAND", "Offhands": "OFFHAND",
    "2H Weapons": "TWOHAND", "Idols": "RELIC", "Relics": "RELIC",
}
ORDER = ["HEAD", "NECK", "SHOULDER", "BACK", "CHEST", "WRIST", "HANDS", "WAIST", "LEGS", "FEET",
         "FINGER", "TRINKET", "MAINHAND", "OFFHAND", "TWOHAND", "RELIC"]
# One table on Wowhead, two slots on the character.
PAIRS = {"FINGER", "TRINKET"}
GRADES = {"BiS": "BIS", "Great": "GREAT", "Good": "GOOD", "Option": "OPTION",
          "Option for AoE": "OPTION", "Replace": "OPTION"}

# Zone ids: what the addon calls them, and what kind of source they make.
ZONES = {
    2057: ("dungeon", "SCHOLO"), 2017: ("dungeon", "STRAT"), 1583: ("dungeon", "BRS"),
    1584: ("dungeon", "BRD"), 2557: ("dungeon", "DM"), 2100: ("dungeon", "MARA"),
    1477: ("dungeon", "TEMPLE"), 16554: ("dungeon", "BLACKMAW"), 16667: ("dungeon", "SHAPERS"),
    16597: ("raid", "HYJAL"), 16871: ("raid", "BARROW"), 2159: ("raid", "ONYXIA"),
    28: ("world", "WPL"), 1377: ("world", "SILITHUS"),
}
SKILLS = {165: "LW", 197: "TAILOR", 333: "ENCH", 164: "BS"}
SKILL_NAMES = {"Leatherworking": "LW", "Tailoring": "TAILOR", "Enchanting": "ENCH", "Blacksmithing": "BS"}
# The tooltip of a battleground reward names both sides, the Alliance first.
FACTIONS = {
    "Stormpike Guard": "FROSTWOLF", "Frostwolf Clan": "FROSTWOLF",
    "Silverwing Sentinels": "OUTRIDERS", "Warsong Outriders": "OUTRIDERS",
    "The League of Arathor": "DEFILERS", "The Defilers": "DEFILERS",
    "Darkspear Raiders": "DARKSPEAR", "The Watchers": "WATCHERS",
}
TURN_IN = {"WRIST": 1, "WAIST": 2, "HANDS": 2, "FEET": 3, "LEGS": 3, "SHOULDER": 3, "HEAD": 4, "CHEST": 4}
PIX = 227853

# Horde quests: where each one is done, or the long quest line it ends.
# A quest missing here is the Alliance one of a pair, or a source to add.
QUESTS = {
    8258: ("quest", "SCHOLO"), 97169: ("quest", "SCHOLO"),    # The Darkreaver Menace, one id per side
    91611: ("quest", "AZSHARA"), 4004: ("quest", "BRD"), 4974: ("quest", "BRS"), 7505: ("quest", "DM"),
    7489: ("quest", "DM"), 7862: ("quest", "HINTERLANDS"), 8413: ("quest", "TEMPLE"),
    93848: ("quest", "MOUNTHYJAL"), 5384: ("quest", "SCHOLO"),
    3962: ("chain", "AQUEMENTAS"), 5944: ("chain", "FORDRING"), 7940: ("chain", "DMF"),
    8949: ("chain", "FALRIN"),
}
ALLIANCE_QUESTS = {4363, 5102, 89015, 7488, 2994, 97447}

# The Horde piece of a pair the guide gives in its Alliance version.
HORDE = {274222: 273360, 274217: 273355}
# Alliance pieces that stand next to their Horde twin, or have none.
ALLIANCE = {12543, 20070, 272856, 272850, 278158, 271928, 270275, 270276}
# No page and no source on Wowhead Forever.
UNKNOWN = {16579}

# Read on the item's own page: the guide gives no source, or only the dungeon.
SOURCES = {
    12554: ("dungeon", "BRD", "Princess Moira Bronzebeard"),
    13360: ("dungeon", "STRAT", "Grand Crusader Dathrohan / Balnazzar"),
    18717: ("dungeon", "STRAT", "Grand Crusader Dathrohan / Balnazzar"),
    22334: ("dungeon", "STRAT", "Grand Crusader Dathrohan"),
    16714: ("dungeon", "STRAT", "trash"),
    287034: ("dungeon", "BLACKMAW", "trash"),
    20682: ("chain", "ABYSSAL"),
    22149: ("chain", "FALRIN"),
    278495: ("raid", "HYJAL", "Valdrus Blackthorne"),
    278395: ("raid", "HYJAL", "Dreambound Cache"),
}

# Every raid list starts with the one access that has to be prepared.
ATTUNE = ['{ slot = "ATTUNE",',
          '    { 16309, "Drakefire Amulet", lvl = 50, src = { "chain", "ONYXIA" } },',
          "},"]


class Unreadable(Exception):
    pass


# ---------------------------------------------------------------------------
# The guide
# ---------------------------------------------------------------------------

def guide(page):
    """(class, spec, date updated, markup) of a saved guide page, or None."""
    found = re.search(r'WH\.markup\.printHtml\(("\[center\](?:[^"\\]|\\.)*")', page)
    path = re.search(r'guide\\?/classes\\?/([a-z-]+)\\?/([a-z-]+)\\?/bis-gear', page)
    date = re.search(r'"dateModified":"(\d{4}-\d\d-\d\d)', page)
    if not (found and path and date):
        return None
    return path.group(1), path.group(2), date.group(1), json.loads(found.group(1))


def tables(markup):
    """(list, slot, rows) for each table of the guide, in its order."""
    for section in re.split(r"(?=\[h3 )", markup)[1:]:
        title = re.match(r'\[h3 toc="([^"]+)"', section)
        slot = title and SECTIONS.get(title.group(1))
        if not slot:
            continue
        for table in re.finditer(r"\[table.*?(?:\[/table\]|\Z)", section, re.S):
            tab = re.findall(r'\[tab name="([^"]+)"', section[:table.start()])
            name = "raid" if tab and tab[-1].startswith("Raid") else "preraid"
            yield name, slot, rows(table.group(0))


def rows(table):
    """(rank, item ids, source markup) for each row of a table."""
    out = []
    for row in re.findall(r"\[tr\](.*?)\[/tr\]", table, re.S):
        cells = re.findall(r"\[td[^\]]*\](.*?)\[/td\]", row, re.S)
        if len(cells) != 3 or "[b]" in cells[0]:
            continue
        ids = [int(number) for number in re.findall(r"\[item=(\d+)", cells[1])]
        if ids:
            out.append((cells[0].strip(), ids, cells[2].strip()))
    return out


# ---------------------------------------------------------------------------
# One piece
# ---------------------------------------------------------------------------

def ids_of(kind, text):
    return [int(number) for number in re.findall(r"\[%s=(\d+)" % kind, text)]


def source(item_id, slot, text, facts):
    """The addon's source of a piece, as a tuple."""
    if item_id in SOURCES:
        return SOURCES[item_id]
    if re.search(r"T(?:ier )?0\.5 Quest", text):
        return ("chain", "T05", TURN_IN[slot])
    if facts["rank"]:
        return ("rank", facts["rank"])
    if facts["standing"]:
        if facts["faction"] not in FACTIONS:
            raise Unreadable("faction %s" % facts["faction"])
        return ("rep", FACTIONS[facts["faction"]], facts["standing"])
    if facts["name"].startswith("Premier "):
        return ("honor",)
    for skill in ids_of("skill", text):
        if skill in SKILLS:
            return ("craft", SKILLS[skill])
    for name, key in SKILL_NAMES.items():
        if text.startswith(name):
            return ("craft", key)
    quests = ids_of("quest", text)
    for quest in quests:
        if quest in QUESTS:
            kind, key = QUESTS[quest]
            return (kind, wowhead.entity("quest", quest)["name"], key) if kind == "quest" else (kind, key)
    if any(quest not in ALLIANCE_QUESTS for quest in quests):
        raise Unreadable("quest %s" % quests)
    npcs = ids_of("npc", text)
    if PIX in npcs:
        return ("token", "Pix Xizzix", "STV", "REAL")
    if npcs:
        people = [wowhead.entity("npc", npc) for npc in npcs]
        places = ids_of("zone", text) or [(people[0].get("map") or {}).get("zone")]
        if places[0] not in ZONES:
            raise Unreadable("zone %s of npc %s" % (places[0], npcs[0]))
        kind, key = ZONES[places[0]]
        return (kind, key, " / ".join(person["name"] for person in people)) if kind != "world" \
            else (kind, people[0]["name"], key)
    if re.search(r"World (?:BoE )?Drop", text):
        # An epic one is on sale now and then, at a price few can pay.
        return ("ah", "rare") if (facts["quality"] or 0) >= 4 else ("ah",)
    for zone in ids_of("zone", text):
        if zone in ZONES and ZONES[zone][0] != "world":
            kind, key = ZONES[zone]
            named = re.match(r"([A-Z][A-Za-z' ]+?)\s*\(?\[zone", text)
            named = named and named.group(1)
            if named in (None, "Multiple Bosses", "Zone Drop"):
                return (kind, key, "several bosses")
            if named in ("Trash Drop", "Multiple Enemies"):
                return (kind, key, "trash")
            return (kind, key, named)
    raise Unreadable("source %r" % text)


def quoted(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def piece(item_id, slot, grade, text):
    """The Lua line of a piece, or None when its stats are drawn at random."""
    if grade not in GRADES:
        raise Unreadable("unknown rank %r" % grade)
    facts = wowhead.facts(item_id)
    if not facts:
        raise Unreadable("no tooltip")
    if "Random enchantment" in facts["text"]:
        return None
    src = source(item_id, slot, text, facts)
    fields = [str(item_id), quoted(facts["name"]), "grade = " + quoted(GRADES[grade])]
    if facts["lvl"]:
        fields.append("lvl = %d" % facts["lvl"])
    if facts["boe"]:
        fields.append("boe = true")
    needs = re.search(r"Requires (%s)" % "|".join(SKILL_NAMES), facts["text"])
    if needs:
        fields.append("needs = " + quoted(SKILL_NAMES[needs.group(1)]))
    if src[0] == "rep" and src[2] >= 7:
        fields.append("long = true")
    if src == ("ah", "rare"):
        lua = '"ah", rare = true'
    else:
        lua = ", ".join(quoted(part) if isinstance(part, str) else str(part) for part in src)
    return "{ %s, src = { %s } }," % (", ".join(fields), lua)


# ---------------------------------------------------------------------------
# One list
# ---------------------------------------------------------------------------

def ladders(markup):
    """{ list: { slot: [ [Lua line, ...], ... ] } }: two ladders for a pair of slots.

    The rows of a pair go to one ladder and the other in turn, so the two best
    pieces are the two aims. Two tables of one slot follow each other."""
    lines_of, seen_in, errors, skipped = {}, {}, [], []
    for name, slot, table in tables(markup):
        lines = lines_of.setdefault(name, {}).setdefault(slot, [])
        seen = seen_in.setdefault((name, slot), set())
        for grade, ids, text in table:
            for item_id in ids:
                item_id = HORDE.get(item_id, item_id)
                if item_id in ALLIANCE or item_id in UNKNOWN or item_id in seen:
                    continue
                seen.add(item_id)
                try:
                    line = piece(item_id, slot, grade, text)
                except (Unreadable, KeyError, TypeError) as error:
                    errors.append("%s %s: item %d: %s" % (name, slot, item_id, error))
                    continue
                if line:
                    lines.append(line)
                else:
                    skipped.append(item_id)
    if errors:
        raise SystemExit("\n".join(errors))
    lists = {}
    for name, slots in lines_of.items():
        for slot, lines in slots.items():
            split = [lines[0::2], lines[1::2]] if slot in PAIRS else [lines]
            lists.setdefault(name, {})[slot] = [ladder for ladder in split if ladder]
    return lists, skipped


def lua_list(name, slots, date):
    out = ['updated = "%s",' % date, "slots = {"]
    if name == "raid":
        out += ["    " + line for line in ATTUNE]
    for slot in ORDER:
        for ladder in slots.get(slot, []):
            out.append('    { slot = "%s",' % slot)
            out += ["        " + line for line in ladder]
            out.append("    },")
    return out + ["},"]


def replace(text, spec, name, lines):
    """The data file with the marked block of one list rewritten."""
    mark = re.compile(r"^( *)-- wowhead %s %s: begin\n.*?^ *-- wowhead %s %s: end\n"
                      % (spec, name, spec, name), re.S | re.M)
    found = mark.search(text)
    if not found:
        return None
    indent = found.group(1)
    body = ["-- wowhead %s %s: begin" % (spec, name)] + lines + ["-- wowhead %s %s: end" % (spec, name)]
    return text[:found.start()] + "".join(indent + line + "\n" for line in body) + text[found.end():]


def main():
    arguments = [value for value in sys.argv[1:] if not value.startswith("--")]
    if len(arguments) != 2:
        raise SystemExit(__doc__)
    folder, name = arguments
    path = os.path.join(ROOT, "Data", name + ".lua")
    with open(path, encoding="utf-8") as handle:
        before = handle.read()
    text, done, missing = before, 0, 0
    for file in sorted(glob.glob(os.path.join(folder, "*.html"))):
        with open(file, encoding="utf-8", errors="replace") as handle:
            read = guide(handle.read())
        if not read or read[0] != name.lower():
            continue
        _, spec, date, markup = read
        lists, skipped = ladders(markup)
        for list_name, slots in sorted(lists.items()):
            written = replace(text, spec, list_name, lua_list(list_name, slots, date))
            if written is None:
                # The guide has a list the addon does not take from it yet.
                print("NOT WRITTEN: %s %s is new in the guide. Put its two marks in %s, then run again."
                      % (spec, list_name, os.path.relpath(path, ROOT)))
                missing += 1
                continue
            text = written
            done += 1
            print("%s %s, updated %s: %d slots, %d pieces" % (
                spec, list_name, date, sum(len(ladder) for ladder in slots.values()),
                sum(len(lines) for ladder in slots.values() for lines in ladder)))
        if skipped:
            print("  left out, stats drawn at random: %s" % ", ".join(map(str, skipped)))
    if not done:
        raise SystemExit("no guide of %s in %s" % (name, folder))
    if "--check" in sys.argv:
        print("up to date" if text == before else "the lists changed")
        return 0 if text == before and not missing else 1
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
