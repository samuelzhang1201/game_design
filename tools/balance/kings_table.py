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

KINGS = ["quiet", "steward", "builder", "soldier", "gentle", "hard", "random", "mended", "dumper", "warden", "asker", "almoner", "mason", "castellan", "hirer", "raiser"]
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
                    reigns[name_of(reign), reign["seed"]] = reign
    return reigns, events


def name_of(reign):
    """The king, and what his reign was played without or with another value of."""
    without = f" without {', '.join(reign['without'])}" if reign["without"] else ""
    if reign.get("only"):
        without += f" with only {', '.join(reign['only'])}"
    return reign["king"] + without + (f" with {reign['bal']}" if reign.get("bal") else "")


def why(kings, by_king, figure):
    """What moved a figure most in the whole reign, by its reason."""
    rows = []
    for king in kings:
        books = [r["why"].get(figure, {}) for r in by_king[king] if "why" in r]
        rows.append([king, largest(books, 7)])
    return table(["King", f"what moved {figure} in the reign"], rows)


def fights(kings, by_king):
    """The battles by whose they were and where: won, lost, drawn a reign, and the men who met."""
    rows = []
    for king in kings:
        reigns = [r["fights"] for r in by_king[king] if "fights" in r]
        for who in ("king", "house", "militia"):
            for place in ("in the field", "at a town"):
                mine = [[f for f in fought if f["who"] == who and bool(f["town"]) == (place == "at a town")] for fought in reigns]
                every = [f for fought in mine for f in fought]
                if every:
                    rows.append([king, who, place] + [spread([sum(f["came"] == end for f in fought) for fought in mine])
                                                      for end in ("won", "lost", "drawn")]
                                + [f"{median(f['men'] for f in every):,.0f}", f"{median(f['foes'] for f in every):,.0f}"])
    return table(["King", "whose men", "where", "won", "lost", "drawn", "own men in one", "foes in one"], rows)


def minds(kings, by_king):
    rows = []
    for king in kings:
        people = {}
        for reign in by_king[king]:
            for who, mind in reign.get("minds", {}).items():
                people.setdefault((mind["seat"], who), []).append(mind["why"])
        rows += [[king, seat, who, str(len(books)), largest(books, 6)] for (seat, who), books in sorted(people.items())]
    return table(["King", "seat", "who sits there at the end", "seeds", "what moved his opinion of the king"], rows)


def largest(books, most):
    sums = {name: median(book.get(name, 0) for book in books) for name in {n for book in books for n in book}}
    names = sorted(sums, key=lambda name: (-abs(sums[name]), name))[:most]
    return ", ".join(f"{name} {sums[name]:+,.0f}" for name in names if round(sums[name])) or "–"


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


def revolts(kings, by_king, month):
    return table(["King", "the revolt"], [[king, tally(r["year"][month].get("revolt", "none") for r in by_king[king] if month in r["year"])]
                                          for king in kings])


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
        rows.append([king, largest([r["gold"][month] for r in by_king[king] if month in r["gold"]], 8)])
    return table(["King", "the treasury's lines, months to " + month], rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("files", nargs="+")
    parser.add_argument("--month", default="12,24,36")
    parser.add_argument("--kings", default="", help="those only, in this order; all that were played otherwise")
    args = parser.parse_args()
    reigns, events = read(args.files)
    if events:
        print(answers_table(events))
    if not reigns:
        return
    played = sorted({k for k, _ in reigns}, key=lambda k: (KINGS.index(k.split(" with")[0]), k))
    by_king = {king: [r for (k, _), r in sorted(reigns.items()) if k == king and not r["error"]]
               for king in args.kings.split(",") if king} if args.kings else {}
    for king in played if not args.kings else []:
        by_king[king] = [r for (k, _), r in sorted(reigns.items()) if k == king and not r["error"]]
    kings = [king for king in by_king if by_king[king]]
    for (king, seed), reign in sorted(reigns.items()):
        if reign["error"]:
            print(f"- {king}, seed {seed}: {reign['error']}")
    print("Seeds: " + ", ".join(f"{king} {len(by_king[king])}" for king in kings) + "\n")
    for month in args.month.split(","):
        for title, columns in (("The realm", REALM), ("The army", ARMY), ("The land", LAND)):
            print(f"### {title}, month {month}\n\n{figures(kings, by_king, month, columns)}")
        print(revolts(kings, by_king, month))
        print(f"### The court, month {month}\n\n{court(kings, by_king, month)}")
        print(gold(kings, by_king, month))
    print("### Why the figures moved\n")
    for figure, _ in REALM[:5]:
        print(why(kings, by_king, figure))
    print(f"### Whose battles they were\n\n{fights(kings, by_king)}")
    print(f"### Why the ministers think so\n\n{minds(kings, by_king)}")
    print(f"### The story\n\n{story(kings, by_king)}\n### The orders\n\n{orders(kings, by_king)}")


if __name__ == "__main__":
    main()
