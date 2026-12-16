#!/usr/bin/env python3
"""Tests of import_wowhead.py on a made-up guide. No network, no Wowhead page.

    python3 tools/test_import_wowhead.py
"""
import json
import unittest

import import_wowhead as tool
import wowhead

ITEMS = {
    1: {"name": "Helm of Tests", "lvl": 58},
    2: {"name": "The \"Quoted\" Cap", "lvl": 56, "boe": True},
    3: {"name": "Lucky Cap", "text": "<Random enchantment>"},
    4: {"name": "Far Ring", "lvl": 55, "standing": 8, "faction": "Stormpike Guard"},
    5: {"name": "Second Ring"},
    6: {"name": "Third Ring", "quality": 4, "boe": True},
    7: {"name": "Cap of the Summit", "lvl": 60},
    8: {"name": "Tailor's Cap", "boe": True, "text": "Requires Tailoring (290)"},
    274222: {"name": "Alliance Shoulders"},
    273360: {"name": "Premier Horde Shoulders", "lvl": 55},
    12543: {"name": "Alliance Ring"},
}
ENTITIES = {
    ("npc", 70): {"name": "Boss One", "map": {"zone": 2057}},
    ("npc", 71): {"name": "Boss Two", "map": {"zone": 2057}},
    ("npc", 72): {"name": "Rare One", "map": {"zone": 28}},
    ("npc", 73): {"name": "Lost One", "map": {"zone": 9999}},
    ("quest", 4004): {"name": "A Horde Quest"},
}


def facts(item_id):
    base = {"id": item_id, "lvl": None, "boe": False, "rank": None, "faction": None, "standing": None,
            "quality": 3, "text": ""}
    return dict(base, **ITEMS[item_id]) if item_id in ITEMS else None


def table(*rows):
    head = "[tr][td][b]Rank[/b][/td][td][b]Item[/b][/td][td][b]Source[/b][/td][/tr]"
    body = "".join("[tr][td]%s[/td][td]%s[/td]\n[td]%s[/td][/tr]" % row for row in rows)
    return "[table class=grid]%s%s[/table]" % (head, body)


def page(markup):
    return ('<script type="application/ld+json">{"dateModified":"2026-12-14T19:55:24-06:00"}</script>'
            '<a href="/guide\\/classes\\/shaman\\/elemental\\/bis-gear">x</a>'
            "<script>WH.markup.printHtml(%s, 'x');</script>" % json.dumps("[center]" + markup))


class Import(unittest.TestCase):
    def setUp(self):
        self.kept = wowhead.facts, wowhead.entity
        wowhead.facts = facts
        wowhead.entity = lambda kind, number: ENTITIES[(kind, number)]

    def tearDown(self):
        wowhead.facts, wowhead.entity = self.kept

    def read(self, markup):
        return tool.ladders(markup)

    def test_page(self):
        spec = tool.guide(page("hello \"you\""))
        self.assertEqual(spec, ("shaman", "elemental", "2026-12-14", '[center]hello "you"'))
        self.assertIsNone(tool.guide("<html>an empty shell</html>"))

    def test_lists_keep_the_order_and_the_rank(self):
        lists, skipped = self.read(
            '[h3 toc="Head"]x[/h3][tab name="Raid BiS Head"]'
            + table(("BiS", "[item=7]", "Council of Tests\n[zone=16597]"))
            + '[/tab][tab name="Pre-Raid BiS Head"]'
            + table(("BiS", "[item=2]", "Leatherworking\n[item=99]"), ("Great", "[item=3] of Magic", "World Drop"),
                    ("Good", "[item=1]", "[npc=70]/[npc=71]"), ("Option", "[item=1]", "[npc=70]")))
        self.assertEqual(lists["raid"]["HEAD"], [[
            '{ 7, "Cap of the Summit", grade = "BIS", lvl = 60, src = { "raid", "HYJAL", "Council of Tests" } },']])
        self.assertEqual(lists["preraid"]["HEAD"], [[
            '{ 2, "The \\"Quoted\\" Cap", grade = "BIS", lvl = 56, boe = true, src = { "craft", "LW" } },',
            '{ 1, "Helm of Tests", grade = "GOOD", lvl = 58, src = { "dungeon", "SCHOLO", "Boss One / Boss Two" } },']])
        self.assertEqual(skipped, [3])

    def test_rings_fill_two_ladders(self):
        lists, _ = self.read('[h3 toc="Rings"]x[/h3]' + table(
            ("BiS", "[item=4]", "Sold by [npc=13217]"), ("Great", "[item=12543]\n[item=5]", "[quest=4363]\n[quest=4004]"),
            ("Good", "[item=6]", "BoE World Drop")))
        first, second = lists["preraid"]["FINGER"]
        self.assertEqual([line.split('"')[1] for line in first], ["Far Ring", "Third Ring"])
        self.assertIn('long = true, src = { "rep", "FROSTWOLF", 8 }', first[0])
        self.assertIn('src = { "ah", rare = true }', first[1])
        self.assertIn('src = { "quest", "A Horde Quest", "BRD" }', second[0])

    def test_two_tables_of_one_slot_are_one_list(self):
        lists, _ = self.read('[h3 toc="Idols"]x[/h3]' + table(("BiS", "[item=1]", "World Drop"))
                             + '[h3 toc="Relics"]x[/h3]' + table(("BiS", "[item=1]", "World Drop"),
                                                                 ("Good", "[item=5]", "World Drop")))
        self.assertEqual([line.split('"')[1] for line in lists["preraid"]["RELIC"][0]], ["Helm of Tests", "Second Ring"])

    def test_an_unknown_rank_is_named(self):
        with self.assertRaisesRegex(SystemExit, "unknown rank 'Situational'"):
            self.read('[h3 toc="Head"]x[/h3]' + table(("Situational", "[item=1]", "World Drop")))

    def test_horde_side_and_turn_ins(self):
        lists, _ = self.read('[h3 toc="Shoulders"]x[/h3]' + table(
            ("BiS", "[item=274222]", "PvP"), ("Great", "[item=1]", "T0.5 Questline"),
            ("Great", "[item=8]", "Crafted by [skill=197]"), ("Great", "[item=5]", "[npc=72] ([zone=28])")))
        lines = lists["preraid"]["SHOULDER"][0]
        self.assertTrue(lines[0].startswith('{ 273360, "Premier Horde Shoulders"'))
        self.assertIn('src = { "honor" }', lines[0])
        self.assertIn('src = { "chain", "T05", 3 }', lines[1])
        self.assertIn('needs = "TAILOR", src = { "craft", "TAILOR" }', lines[2])
        self.assertIn('src = { "world", "Rare One", "WPL" }', lines[3])

    def test_what_it_cannot_read_is_an_error(self):
        for cell in ("Found under a rock", "[npc=73]", "[quest=1]", "[faction=1]"):
            with self.assertRaises(SystemExit, msg=cell):
                self.read('[h3 toc="Head"]x[/h3]' + table(("BiS", "[item=1]", cell)))
        with self.assertRaises(SystemExit):
            self.read('[h3 toc="Head"]x[/h3]' + table(("BiS", "[item=424242]", "World Drop")))

    def test_only_the_marked_block_is_replaced(self):
        text = "a\n    -- wowhead x raid: begin\n    old\n    -- wowhead x raid: end\nb\n"
        written = tool.replace(text, "x", "raid", ["new"])
        self.assertEqual(written, "a\n    -- wowhead x raid: begin\n    new\n    -- wowhead x raid: end\nb\n")
        self.assertEqual(tool.replace(written, "x", "raid", ["new"]), written)
        self.assertIsNone(tool.replace(text, "x", "preraid", ["new"]))


if __name__ == "__main__":
    unittest.main()
