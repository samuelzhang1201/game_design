"""Writes the authored data columns the translation table mirrors into locale/en.po.

data/words/words.csv lists them: `table` (a data table, found through data/tables.csv, or a map
pack's table as "<domain>/<area>", read from every pack under data/maps),
`field` (the DataRepository member holding its rows; not read here),
`key` (the key columns joined by "|"; `#` counts the rows before with the same
values), `columns` (the mirrored columns, "|"-joined), `prefix` and `ops` (a column of
effect ops, EventEffects: each op's reason is the line `<prefix>.<key parts>.<ops>.<n>`,
n the op's place in the cell). A cell's line
is `<prefix>.<key parts>.<column>`, each part lower case with other characters
than a-z, 0-9 and _ as _, "any" when empty — DataRepository.key_words derives
the same keys, and test_words checks the two agree. The CSV stays the English
source; run this after changing a mirrored cell (I18N.md §4, "Data").

    python3 tools/words/data_words.py           # rewrite en.po's mirrored lines
    python3 tools/words/data_words.py --check   # exit 1 if any line is missing, differs or is stale
"""
import csv
import os
import re
import sys

import po_table

DATA = os.path.join(po_table.ROOT, "data")

# The part of an op that is its reason: EventEffects.REASON_AT (test_words checks the two agree).
REASON_AT = {"metric": 3, "gold": 2, "law": 3, "world": 3, "attribute": 4, "opinion": 3, "rel": 4, "leave_court": 2,
<<<<<<< HEAD
             "return_court": 2, "die": 2, "harvest_works": 1, "faction_join": 4, "go_over": 4, "faction_commit": 4,
             "faction_leave": 3, "faction_end": 2, "faction_depose": 2, "revolt_end": 2}
=======
             "return_court": 2, "hold": 2, "free": 2, "die": 2, "harvest_works": 1, "faction_join": 4, "go_over": 4, "faction_commit": 4,
             "faction_leave": 3, "faction_end": 2}
>>>>>>> samuel/revolt-host


def part(value: str) -> str:
    return re.sub(r"[^a-z0-9_]", "_", value.lower()) if value else "any"


def reasons(ops: str) -> dict:
    """{place in the cell: reason} for the ops that carry one."""
    out = {}
    for n, op in enumerate(o.strip() for o in ops.split(";") if o.strip()):
        p = op.split(":")
        at = REASON_AT.get(p[0], len(p))
        if len(p) > at and p[at]:
            out[n] = p[at]
    return out


def _rows(path: str) -> list:
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def _table_rows(table: str, folders: dict) -> list:
    """The table's rows; every map pack's for a pack's table ("economy/goods")."""
    if "/" not in table:
        return _rows(os.path.join(DATA, folders[table], table + ".csv"))
    maps = os.path.join(DATA, "maps")
    paths = [os.path.join(maps, pack, *table.split("/")) + ".csv" for pack in sorted(os.listdir(maps))]
    return [r for p in paths if os.path.exists(p) for r in _rows(p)]


def mirrored() -> dict:
    """{prefix: {key: English}} for every row of data/words/words.csv."""
    folders = {r["table"]: r["folder"] for r in _rows(os.path.join(DATA, "tables.csv"))}
    out = {}
    for m in _rows(os.path.join(DATA, folders["words"], "words.csv")):
        table, prefix = m["table"], m["prefix"]
        lines, seen = out.setdefault(prefix + ".", {}), {}
        for r in _table_rows(table, folders):
            parts = [prefix]
            for col in m["key"].split("|"):
                if col == "#":
                    so_far = ".".join(parts)
                    parts.append(str(seen.get(so_far, 0)))
                    seen[so_far] = seen.get(so_far, 0) + 1
                else:
                    parts.append(part(r[col]))
            for col in filter(None, m["columns"].split("|")):
                line = ".".join(parts) + "." + col
                if r[col] and lines.setdefault(line, r[col]) != r[col]:
                    sys.exit("%s: two map packs word it differently" % line)
            if m["ops"]:
                for n, why in reasons(r[m["ops"]]).items():
                    lines[".".join(parts + [m["ops"], str(n)])] = why
    return out


def main() -> int:
    groups = mirrored()
    if "--check" in sys.argv:
        bad = [k for prefix, want in groups.items() for k in po_table.check(prefix, want)]
        for k in bad:
            print(k)
        return 1 if bad else 0
    for prefix, want in groups.items():
        po_table.write(prefix, want, "an authored data cell, by table, row and column (data/words/words.csv; tools/words/data_words.py)")
        print(len(want), "lines under", prefix)
    return 0


if __name__ == "__main__":
    sys.exit(main())
