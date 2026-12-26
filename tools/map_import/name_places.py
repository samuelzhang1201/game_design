#!/usr/bin/env python3
"""Names a pack's places in the manner of the people who hold them.

The export's names are forged letter by letter ("Yeovildodmo"). This writes
data/maps/<id>/place_names.csv: for every town, manor, province, river, regiment
and landmark a name put together from whole words of one language, as real names
are. MapPackLoader lays them over the import's; codes never change. The pack's
place_name_overrides.csv, written by hand, has the last word, and its names are
kept out of everybody else's.

  python3 tools/map_import/name_places.py [--map ID] [--check]

What it reads: data/world/place_name_parts.csv (style, part, text) and the
pack's realm_name_styles.csv (which realm names in which style, and what share
of its places keeps the names of those who were there before). The same tables
give the same names: a place's pick goes by its code alone. --check writes
nothing and exits 1 when the committed file is not what this makes.
"""
import argparse
import csv
import hashlib
import io
import itertools
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from packs import default_pack  # noqa: E402

LANDMARKS = {  # marker type -> how one near {town} is called; types not here keep their own names
    "bridges": "{town} Bridge", "lighthouses": "{town} Light", "waterfalls": "{town} Falls",
    "battlefields": "{town} Field", "sacred-forests": "{town} Wood", "sacred-pineries": "{town} Pines",
    "brigands": "The {town} Gang", "statues": "{town} Stone", "caves": "{town} Cave",
    "necropolises": "{town} Barrows", "hot-springs": "{town} Baths", "water-sources": "{town} Holy Well",
    "fairs": "{town} Fair", "jousts": "{town} Lists", "libraries": "{town} Library", "volcanoes": "Mount {town}",
}
ENCOUNTERS = {"poachers": "Poachers of {town}", "a_pilgrim": "Pilgrims of {town}",
              "mercenaries": "Mercenaries of {town}", "cultists": "Heretics of {town}"}


def rows(path):
    with open(os.path.join(ROOT, path), encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def pick(key, count):
    return int.from_bytes(hashlib.sha256(key.encode()).digest()[:8], "big") % count


def joined(first, last):
    """The two parts as one word, or "" where they do not go together."""
    if last.startswith(first.lower()) or first.lower().endswith(last):
        return ""
    if first[-1] == last[0] and (last[0] in "aeiou" or len(first) > 2 and first[-2] == first[-1]):
        return ""
    word = first + last
    return "" if re.search(r"(.)\1\1|[aeiouy]{4}|[^aeiouy]{6}", word.lower()) else word


class Style:
    def __init__(self, parts):
        whole = parts.get("whole", [])
        self.village = whole + [w for a in parts["first"] for b in parts["last"] if (w := joined(a, b))]
        ends = parts.get("town", parts["last"])
        self.town = whole + [w for a in parts["first"] for b in ends if (w := joined(a, b))]
        self.river = parts["river"]


class Names:
    def __init__(self, styles, kept):
        self.styles = styles
        self.taken = {k.lower() for k in kept}

    def give(self, style, pool, key):
        """The first free name of the pool, from a place of the key's own."""
        words = getattr(self.styles[style], pool)
        start = pick(key, len(words))
        step = 1 + pick(key + "/step", len(words) - 1)
        strides = (start + n * step for n in range(len(words)))
        for n in itertools.chain(strides, range(len(words))):   # a stride may miss some, so all in the end
            word = words[n % len(words)]
            if word.lower() not in self.taken:
                self.taken.add(word.lower())
                return word
        raise SystemExit("name_places: the %s %s names are used up at %s; add parts" % (style, pool, key))


def make(map_id):
    base = "data/maps/%s/" % map_id
    parts = {}
    for r in rows("data/world/place_name_parts.csv"):
        parts.setdefault(r["style"], {}).setdefault(r["part"], []).append(r["text"])
    styles = {s: Style(p) for s, p in parts.items()}
    realm = {r["kingdom_code"]: r for r in rows(base + "realm_name_styles.csv")}
    hand = {(r["kind"], r["code"]): r["label"] for r in rows(base + "place_name_overrides.csv") if r["label"]}
    names = Names(styles, hand.values())
    provinces = rows(base + "political/provinces.csv")
    towns = rows(base + "political/burgs.csv")
    kingdom_of = {p["province_code"]: p["kingdom_code"] for p in provinces}
    out = {}

    def style_of(kingdom, key):
        r = realm.get(kingdom, realm[""])
        return r["old_style"] if r["old_style"] and pick(key + "/old", 100) < int(r["old_percent"]) else r["style"]

    def put(kind, code, label):
        out[(kind, code)] = hand.get((kind, code), label)

    for t in sorted(towns, key=lambda t: (-int(t["population"]), t["burg_code"])):
        key = "burg/" + t["burg_code"]
        if ("burg", t["burg_code"]) in hand:
            put("burg", t["burg_code"], "")
        else:
            put("burg", t["burg_code"], names.give(style_of(t["kingdom_code"], key), "town", key))
    town_name = {t["burg_code"]: out[("burg", t["burg_code"])] for t in towns}
    old_label = {t["burg_code"]: t["label"] for t in towns}
    for p in provinces:
        code, seat = p["province_code"], p["capital_burg"]
        if ("province", code) in hand:
            put("province", code, "")
        elif seat and old_label[seat] == p["label"]:
            put("province", code, town_name[seat])     # a province called after its seat stays so
        else:
            key = "province/" + code
            put("province", code, names.give(style_of(p["kingdom_code"], key), "village", key))
    for r in rows(base + "geography/rivers.csv"):
        key = "river/" + r["river_code"]
        if ("river", r["river_code"]) in hand:
            put("river", r["river_code"], "")
            continue
        style = style_of(r["kingdom_codes"].split("|")[0], key)
        free = [w for w in styles[style].river if w.lower() not in names.taken]
        put("river", r["river_code"], names.give(style, "river" if free else "village", key))
    for m in rows(base + "political/manors.csv"):
        code = m["manor_code"]
        if m["burg_code"]:
            put("manor", code, town_name[m["burg_code"]] + " Manor")
        elif ("manor", code) in hand:
            put("manor", code, "")
        else:
            key = "manor/" + code
            put("manor", code, names.give(style_of(kingdom_of.get(m["province_code"], ""), key), "village", key))
    # "5th (Oakham) Regiment": the place in brackets is a town's or a province's old name.
    called = {}
    for kind, table, col in (("province", provinces, "province_code"), ("burg", towns, "burg_code")):
        for r in table:
            called.setdefault((r["kingdom_code"], r["label"]), out[(kind, r[col])])
            called[("", r["label"])] = called.get(("", r["label"]), out[(kind, r[col])])
    for r in rows(base + "military/regiments.csv"):
        place = re.search(r"\((.+)\)", r["label"])
        if place:
            new = called.get((r["kingdom_code"], place[1]), called.get(("", place[1]))) \
                or out[("province", r["province_code"])]
            put("regiment", r["regiment_code"], r["label"].replace(place[0], "(%s)" % new))
    for m in rows(base + "geography/markers.csv"):
        town = min(towns, key=lambda t: ((float(t["x"]) - float(m["x"])) ** 2 + (float(t["y"]) - float(m["y"])) ** 2,
                                         t["burg_code"]))
        shape = LANDMARKS.get(m["type"])
        if m["type"] == "mines":
            shape = "{town} %s Mine" % m["marker_code"].split("_")[-3].capitalize()
        elif m["type"] == "encounters":
            shape = next((s for k, s in ENCOUNTERS.items() if m["marker_code"].startswith(k)), None)
        if shape:
            put("marker", m["marker_code"], shape.format(town=town_name[town["burg_code"]]))
    text = io.StringIO()
    w = csv.writer(text, lineterminator="\n")
    w.writerow(["kind", "code", "label"])
    w.writerows([k, c, label] for (k, c), label in out.items())
    return text.getvalue()


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--map", default=default_pack())
    ap.add_argument("--check", action="store_true")
    args = ap.parse_args()
    path = os.path.join(ROOT, "data/maps/%s/place_names.csv" % args.map)
    text = make(args.map)
    if args.check:
        same = os.path.exists(path) and open(path, encoding="utf-8").read() == text
        print("name_places: %s %s" % (args.map, "is up to date" if same else "has old names: run this tool"))
        return 0 if same else 1
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)
    print("name_places: %d names for %s" % (text.count("\n") - 1, args.map))
    return 0


if __name__ == "__main__":
    sys.exit(main())
