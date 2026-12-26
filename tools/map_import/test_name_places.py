"""The names name_places.py gives a pack: up to date, unlike each other, in each realm's manner."""
import collections
import csv
import os

import name_places
from packs import default_pack

PACK = os.path.join(name_places.ROOT, "data/maps/%s/" % default_pack())


def table(name):
    with open(PACK + name, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def names():
    return {(r["kind"], r["code"]): r["label"] for r in table("place_names.csv")}


def test_the_committed_names_are_what_the_tool_makes():
    with open(PACK + "place_names.csv", encoding="utf-8") as f:
        assert f.read() == name_places.make(default_pack()), "run python3 tools/map_import/name_places.py"


def test_no_two_places_share_a_name():
    called = collections.Counter(n for (kind, _), n in names().items() if kind in ("burg", "manor", "river"))
    assert [n for n, times in called.items() if times > 1] == []
    provinces = collections.Counter(n for (kind, _), n in names().items() if kind == "province")
    assert [n for n, times in provinces.items() if times > 1] == []


def test_every_town_province_and_manor_has_a_name():
    named = names()
    for kind, file, column in (("burg", "political/burgs.csv", "burg_code"),
                               ("province", "political/provinces.csv", "province_code"),
                               ("manor", "political/manors.csv", "manor_code")):
        assert [r[column] for r in table(file) if not named.get((kind, r[column]))] == []


def test_a_name_written_by_hand_stands():
    named = names()
    for r in table("place_name_overrides.csv"):
        if r["kind"] in ("burg", "province", "river", "manor"):
            assert named[(r["kind"], r["code"])] == r["label"]


def test_every_realm_has_a_style_that_has_words():
    styles = {r["style"] for r in name_places.rows("data/world/place_name_parts.csv")}
    realms = {r["kingdom_code"]: r for r in table("realm_name_styles.csv")}
    assert set(realms) == {k["kingdom_code"] for k in table("political/kingdoms.csv")} | {""}
    for r in realms.values():
        assert r["style"] in styles and (r["old_style"] in styles or r["old_percent"] == "0")


def test_two_parts_that_jar_are_not_joined():
    assert name_places.joined("Kirk", "kirk") == ""
    assert name_places.joined("Hill", "ley") == ""
    assert name_places.joined("Ash", "combe") == "Ashcombe"
