#!/usr/bin/env python3
"""Checks every piece of Data/*.lua against Wowhead's Forever tooltips.

    python3 tools/verify_items.py            every class file
    python3 tools/verify_items.py Shaman     one of them

For each piece it compares what the tooltip states: the English name, the
required level, whether it binds when equipped, the PvP rank and the
reputation standing. It cannot check where a piece comes from: the tooltip
does not say. Exits 1 when something differs.
"""
import glob
import os
import re
import sys

import wowhead

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ITEM = re.compile(r'^\s*\{ (\d+), "((?:[^"\\]|\\.)+)"(.*)$')


def pieces(path):
    """(line number, id, name, the rest of the line) of every piece in a file."""
    with open(path, encoding="utf-8") as handle:
        for number, line in enumerate(handle, 1):
            found = ITEM.match(line)
            if found:
                yield number, int(found.group(1)), found.group(2).replace('\\"', '"'), found.group(3)


def differences(name, rest, facts):
    out = []
    if facts["name"] != name:
        out.append('name: "%s" on Wowhead' % facts["name"])
    level = re.search(r"lvl = (\d+)", rest)
    level = int(level.group(1)) if level else None
    if level != facts["lvl"]:
        out.append("required level: %s here, %s on Wowhead" % (level, facts["lvl"]))
    boe = "boe = true" in rest
    if boe != facts["boe"]:
        out.append("binds when equipped: %s here, %s on Wowhead" % (boe, facts["boe"]))
    rank = re.search(r'src = \{ "rank", (\d+)', rest)
    if facts["rank"] and (not rank or int(rank.group(1)) != facts["rank"]):
        out.append("rank: %s here, %s on Wowhead" % (rank and rank.group(1), facts["rank"]))
    standing = re.search(r'src = \{ "rep", "\w+", (\d)', rest)
    if facts["standing"] and (not standing or int(standing.group(1)) != facts["standing"]):
        out.append("standing: %s here, %s (%s) on Wowhead"
                   % (standing and standing.group(1), facts["standing"], facts["faction"]))
    profession = re.search(r"Requires (Tailoring|Leatherworking|Blacksmithing|Enchanting|Engineering|Alchemy)", facts["text"])
    if bool(profession) != ("needs = " in rest):
        out.append("profession to wear it: %s on Wowhead" % (profession and profession.group(1)))
    return out


def main():
    wanted = sys.argv[1].lower() if len(sys.argv) > 1 else None
    checked, wrong, seen = 0, 0, {}
    for path in sorted(glob.glob(os.path.join(ROOT, "Data", "*.lua"))):
        if wanted and os.path.basename(path).lower() != wanted + ".lua":
            continue
        for number, item_id, name, rest in pieces(path):
            where = "%s:%d" % (os.path.relpath(path, ROOT), number)
            if item_id not in seen:
                seen[item_id] = wowhead.facts(item_id)
            facts = seen[item_id]
            checked += 1
            if not facts:
                wrong += 1
                print("%s  %d %s: no tooltip on Wowhead" % (where, item_id, name))
                continue
            for line in differences(name, rest, facts):
                wrong += 1
                print("%s  %d %s: %s" % (where, item_id, name, line))
    print("%d pieces checked (%d different items), %d differences" % (checked, len(seen), wrong))
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
