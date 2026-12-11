"""Writes the authored data columns the translation table mirrors into locale/en.po.

data/words/words.csv lists them: `table` (a data table, found through data/tables.csv),
`field` (the DataRepository member holding its rows; not read here),
`key` (the key columns joined by "|"; `#` counts the rows before with the same
values), `columns` (the mirrored columns, "|"-joined) and `prefix`. A cell's line
is `<prefix>.<key parts>.<column>`, each part lower case with other characters
than a-z, 0-9 and _ as _, "any" when empty — DataRepository.key_words derives
the same keys, and test_words checks the two agree. The CSV stays the English
source; run this after changing a mirrored cell (I18N.md §4, "Data").

    python3 tools/data_words.py           # rewrite en.po's mirrored lines
    python3 tools/data_words.py --check   # exit 1 if any line is missing, differs or is stale
"""
import csv
import os
import re
import sys

import po_table

DATA = os.path.join(po_table.ROOT, "data")


def part(value: str) -> str:
    return re.sub(r"[^a-z0-9_]", "_", value.lower()) if value else "any"


def _rows(path: str) -> list:
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def mirrored() -> dict:
    """{prefix: {key: English}} for every row of data/words/words.csv."""
    folders = {r["table"]: r["folder"] for r in _rows(os.path.join(DATA, "tables.csv"))}
    out = {}
    for m in _rows(os.path.join(DATA, folders["words"], "words.csv")):
        table, prefix = m["table"], m["prefix"]
        lines, seen = out.setdefault(prefix + ".", {}), {}
        for r in _rows(os.path.join(DATA, folders[table], table + ".csv")):
            parts = [prefix]
            for col in m["key"].split("|"):
                if col == "#":
                    so_far = ".".join(parts)
                    parts.append(str(seen.get(so_far, 0)))
                    seen[so_far] = seen.get(so_far, 0) + 1
                else:
                    parts.append(part(r[col]))
            for col in m["columns"].split("|"):
                if r[col]:
                    lines[".".join(parts) + "." + col] = r[col]
    return out


def main() -> int:
    groups = mirrored()
    if "--check" in sys.argv:
        bad = [k for prefix, want in groups.items() for k in po_table.check(prefix, want)]
        for k in bad:
            print(k)
        return 1 if bad else 0
    for prefix, want in groups.items():
        po_table.write(prefix, want, "an authored data cell, by table, row and column (data/words/words.csv; tools/data_words.py)")
        print(len(want), "lines under", prefix)
    return 0


if __name__ == "__main__":
    sys.exit(main())
