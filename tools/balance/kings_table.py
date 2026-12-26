#!/usr/bin/env python3
"""The tables of whole reigns (issue #1343) from the lines tools/balance/kings.gd writes.

    python3 tools/balance/kings_table.py FILE... [--month 36] [--kings quiet,steward]

Lines of `--answers` runs make a table of the events instead: which answer was at least as good as every
other on all figures in each save it was tried from (`one right answer`).

Every figure is the middle of the seeds played, with the lowest and the highest behind it. Reigns that
stopped early are named and left out. Markdown, for the issue.
"""
import argparse
import json
from collections import Counter
from statistics import median

KINGS = ["quiet", "steward", "builder", "soldier", "gentle", "hard", "random", "mended"]
REALM = [("treasury", "gold"), ("grain", "grain"), ("legitimacy", "legitimacy"), ("unrest", "unrest"),
         ("peasant_contentment", "contentment"), ("lord_gold", "the lord's own gold")]
ARMY = [("men.crown", "crown's men"), ("men.houses", "houses' men"), ("wages", "wages a month"), ("owed", "wages owed"),
        ("battles.won", "battles won"), ("battles.lost", "battles lost"), ("men_lost.dead", "own dead"),
        ("men_lost.captured", "own captured"), ("men_lost.killed", "foes dead")]
GOOD = {"treasury": 1, "grain": 1, "legitimacy": 1, "unrest": -1, "peasant_contentment": 1, "towns_lost": -1}
LAND = [("towns_lost", "towns lost"), ("towns_back", "towns given back"), ("towns_held_by_foes", "still held by a foe"),
        ("plundered", "manors plundered")]


def read(files):
    """The reigns of the files; of two lines for one reign the later stands."""
    reigns, events = {}, []
    for name in files:
        with open(name, encoding="utf-8") as lines:
            for line in filter(str.strip, lines):
                reign = json.loads(line)
                if "event" in reign:
                    events.append(reign)
                else:
                    reigns[reign["king"], reign["seed"]] = reign
    return reigns, events


def best(answers):
    """The answers that no figure of another beats, of one event played from one save."""
    good = {name: [sign * row[figure] for figure, sign in GOOD.items()] for name, row in answers.items()}
    return [name for name, mine in good.items()
            if all(all(a >= b for a, b in zip(mine, other)) for other in good.values())]


def answers_table(events):
    rows = []
    for event in sorted({e["event"] for e in events}):
        saves = [e for e in events if e["event"] == event]
        wins = Counter(name for e in saves for name in best(e["answers"]))
        spread_of = {f: median(max(r[f] for r in e["answers"].values()) - min(r[f] for r in e["answers"].values())
                               for e in saves) for f in GOOD}
        rows.append([event, str(len(saves)), ", ".join(f"{n} {k}/{len(saves)}" for n, k in wins.most_common()) or "none",
                     ", ".join(f"{f} {v:,.1f}" for f, v in spread_of.items() if v)])
    return table(["Event", "saves", "at least as good on every figure", "how far apart the answers are"], rows)


def at(row, path):
    for part in path.split("."):
        row = row[part]
    return row


def spread(values):
    """The middle, and the lowest and highest where they differ."""
    if not values:
        return "–"
    middle, low, high = (f"{v:,.0f}" for v in (median(values), min(values), max(values)))
    return middle if low == high else f"{middle} ({low}–{high})"


def table(head, rows):
    lines = ["| " + " | ".join(head) + " |", "|" + "---|" * len(head)]
    return "\n".join(lines + ["| " + " | ".join(row) + " |" for row in rows]) + "\n"


def figures(kings, by_king, month, columns):
    rows = []
    for king in kings:
        ends = [r["year"][month] for r in by_king[king] if month in r["year"]]
        rows.append([king] + [spread([at(end, path) for end in ends]) for path, _ in columns])
    return table(["King"] + [label for _, label in columns], rows)


def court(kings, by_king, month):
    ends = {king: [r["year"][month] for r in by_king[king] if month in r["year"]] for king in kings}
    out = ""
    for field in ("court", "houses"):
        names = sorted({name for rows in ends.values() for row in rows for name in row[field]})
        out += table(["King"] + names, [[king] + [spread([row[field][n] for row in ends[king] if row[field].get(n) is not None])
                                                  for n in names] for king in kings]) + "\n"
    names = sorted({name for rows in ends.values() for row in rows for name in row["factions"]})
    return out + table(["King"] + names, [[king] + [tally(row["factions"].get(n, "none") for row in ends[king])
                                                    for n in names] for king in kings])


def tally(words):
    return ", ".join(f"{word} ×{n}" for word, n in Counter(words).most_common()) or "–"


def story(kings, by_king):
    return table(["King", "ending of Act I", "lines missed"], [
        [king, tally(r["ending"] or "none" for r in by_king[king]), tally(m for r in by_king[king] for m in r["missed"])]
        for king in kings])


def orders(kings, by_king):
    rows = []
    for king in kings:
        reigns = by_king[king]
        for code in sorted({code for r in reigns for code in r["orders"]}):
            got = [r["orders"].get(code, {"given": 0, "refused": 0, "moved": {}}) for r in reigns]
            moved = sorted({name for g in got for name in g["moved"]})
            rows.append([king, code, spread([g["given"] for g in got]), spread([g["refused"] for g in got]),
                         ", ".join(f"{name} {median(g['moved'].get(name, 0) for g in got):+,.0f}" for name in moved)])
    return table(["King", "order", "given", "refused", "what it moved, in all"], rows)


def gold(kings, by_king, month):
    """The treasury's largest lines by reason over the twelve months that end with `month`."""
    rows = []
    for king in kings:
        books = [r["gold"][month] for r in by_king[king] if month in r["gold"]]
        sums = {why: median(book.get(why, 0) for book in books) for why in {w for book in books for w in book}}
        largest = sorted(sums, key=lambda why: -abs(sums[why]))[:8]
        rows.append([king, ", ".join(f"{why} {sums[why]:+,.0f}" for why in largest if sums[why])])
    return table(["King", "the treasury's lines, months to " + month], rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("files", nargs="+")
    parser.add_argument("--month", default="12,24,36")
    parser.add_argument("--kings", default=",".join(KINGS))
    args = parser.parse_args()
    reigns, events = read(args.files)
    if events:
        print(answers_table(events))
    if not reigns:
        return
    by_king = {king: [r for (k, _), r in sorted(reigns.items()) if k == king and not r["error"]]
               for king in args.kings.split(",")}
    kings = [king for king in by_king if by_king[king]]
    for (king, seed), reign in sorted(reigns.items()):
        if reign["error"]:
            print(f"- {king}, seed {seed}: {reign['error']}")
    print("Seeds: " + ", ".join(f"{king} {len(by_king[king])}" for king in kings) + "\n")
    for month in args.month.split(","):
        for title, columns in (("The realm", REALM), ("The army", ARMY), ("The land", LAND)):
            print(f"### {title}, month {month}\n\n{figures(kings, by_king, month, columns)}")
        print(f"### The court, month {month}\n\n{court(kings, by_king, month)}")
        print(gold(kings, by_king, month))
    print(f"### The story\n\n{story(kings, by_king)}\n### The orders\n\n{orders(kings, by_king)}")


if __name__ == "__main__":
    main()
