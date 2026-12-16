"""Reads item facts from Wowhead's Forever tooltips. Shared by the tools here.

English:  https://nether.wowhead.com/forever/tooltip/item/<id>
French:   https://nether.wowhead.com/forever/fr/tooltip/item/<id>
Search:   https://www.wowhead.com/forever/search/suggestions-template?q=<name>

Answers are kept in tools/.cache so a second run asks nothing.
"""
import html
import json
import os
import re
import time
import urllib.parse
import urllib.request

CACHE = os.path.join(os.path.dirname(os.path.abspath(__file__)), ".cache")
HEADERS = {"User-Agent": "Mozilla/5.0"}


def _get(url):
    for _ in range(3):
        try:
            request = urllib.request.Request(url, headers=HEADERS)
            with urllib.request.urlopen(request, timeout=20) as answer:
                return answer.read().decode("utf-8", "replace")
        except Exception:
            time.sleep(1.5)
    return None


def tooltip(item_id, locale="", kind="item"):
    """The tooltip JSON of one item, or None. locale is "" (English) or "fr"."""
    os.makedirs(CACHE, exist_ok=True)
    prefix = "" if kind == "item" else kind + "-"
    path = os.path.join(CACHE, "%s%s-%s.json" % (prefix, item_id, locale or "en"))
    if os.path.exists(path):
        with open(path) as handle:
            return json.load(handle)
    prefix = locale + "/" if locale else ""
    text = _get("https://nether.wowhead.com/forever/%stooltip/%s/%s" % (prefix, kind, item_id))
    if not text:
        return None
    try:
        data = json.loads(text)
    except ValueError:
        return None
    if "name" not in data:
        return None
    with open(path, "w") as handle:
        json.dump(data, handle)
    time.sleep(0.15)
    return data


def entity(kind, number):
    """The tooltip JSON of an "npc" or a "quest": its name, and where an npc stands."""
    data = tooltip(number, kind=kind)
    if not data:
        raise KeyError("no tooltip for %s %s" % (kind, number))
    return data


def search(name):
    """Items whose name matches, as Wowhead's search suggests them."""
    text = _get("https://www.wowhead.com/forever/search/suggestions-template?q=" + urllib.parse.quote(name))
    if not text:
        return []
    try:
        return [row for row in json.loads(text)["results"] if row.get("typeName") == "Item"]
    except (ValueError, KeyError):
        return []


def plain(markup):
    """Tooltip HTML as one line of text, fields split by " | "."""
    text = re.sub(r"<br\s*/?>|</tr>|</td>|</th>|</span>", " | ", markup)
    text = html.unescape(re.sub(r"<[^>]+>", "", text))
    return re.sub(r"(\s*\|\s*)+", " | ", re.sub(r"\s+", " ", text)).strip(" |")


STANDINGS = {"Friendly": 5, "Honored": 6, "Revered": 7, "Exalted": 8}


def facts(item_id):
    """What the addon keeps of an item: names, level, binding, rank, reputation."""
    english = tooltip(item_id)
    if not english:
        return None
    french = tooltip(item_id, "fr")
    text = plain(english["tooltip"])
    level = re.search(r"Requires Level (\d+)", text)
    rank = re.search(r"\(Rank (\d+)\)", text)
    standing = re.search(r"Requires ([^|]+?) - (Friendly|Honored|Revered|Exalted)", text)
    french_name = french and french.get("name") or None
    # An item Wowhead has not translated comes back as "[English name]".
    if french_name and french_name.startswith("["):
        french_name = None
    return {
        "id": int(item_id),
        "name": english["name"],
        "fr": french_name,
        "quality": english.get("quality"),
        "icon": english.get("icon"),
        "lvl": int(level.group(1)) if level else None,
        "boe": "Binds when equipped" in text,
        "rank": int(rank.group(1)) if rank else None,
        "faction": standing.group(1).strip() if standing else None,
        "standing": STANDINGS[standing.group(2)] if standing else None,
        "text": text,
    }
