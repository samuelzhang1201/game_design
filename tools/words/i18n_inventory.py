"""The player text the engine still writes itself (docs/design/I18N.md §10).

Scans scripts/kernel/*.gd for string literals that read as English for the
player (two or more words) and sorts each by kind, from where it stands:

  validator  inside a String-returning function named *valid*/*refus*/*why*/
             *blocked*/*error*/*reason* (a refusal or an integrity reason)
  saved      in a function that writes a reason or a log entry the save keeps
             ("reason", change_opinion, change_attribute, WorldLedger.apply,
             set_owner, MapManors' writes, _apply, a log append, records)
  missive    in missive_writer.gd, missive_log.gd, order_pipeline.gd, ledger.gd
  label      in a presentation builder (battle_presentation.gd, map_objects.gd, map_cards.gd,
             courier_card.gd, war_folio.gd, intel.gd) or a "label"/"title"/"text" key
  other      the rest (outcome notes, dictionary errors, news lines)

A heuristic, not a parser: the totals are for tracking the migration, step by
step. Literals in push_error / push_warning / assert / print are developer
text and are not counted.

    python3 tools/words/i18n_inventory.py            # totals by kind and by file
    python3 tools/words/i18n_inventory.py --lines    # every literal as file:line
"""
import glob
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')
DEV = re.compile(r'\b(push_error|push_warning|assert|print|printerr|prints)\s*\(')
FUNC = re.compile(r'^(?:static\s+)?func\s+(\w+)\s*\(.*?\)\s*(?:->\s*(\w+))?\s*:')
VALIDATOR = re.compile(r'valid|refus|why|blocked|error|reason')
SAVED = re.compile(r'"reason"|change_opinion\(|change_attribute\(|WorldLedger\.apply\(|set_owner\(|'
                   r'MapManors\.(transfer|annex|build|begin_work|rush|demolish|set_focus)\w*\(|'
                   r'_apply\(|_log\.append\(|\.records\[|ArmyGroups\.(form|disband)\(|MissiveLog\.add\(')
MISSIVE_FILES = {"missive_writer.gd", "missive_log.gd", "order_pipeline.gd", "ledger.gd"}
LABEL_FILES = {"battle_presentation.gd", "map_objects.gd", "map_cards.gd", "map_regiments.gd", "courier_card.gd", "war_folio.gd", "intel.gd"}
LABEL_KEY = re.compile(r'"(label|title|text|headline|caption)"\s*:')
KINDS = ["validator", "saved", "missive", "label", "other"]


def code_of(line: str) -> str:
    """The line without its comment ("" for a comment line); strings kept whole."""
    if line.strip().startswith("#"):
        return ""
    out, quoted, i = [], False, 0
    while i < len(line):
        c = line[i]
        if quoted:
            if c == "\\":
                out.append(line[i:i + 2])
                i += 2
                continue
            if c == '"':
                quoted = False
        elif c == '"':
            quoted = True
        elif c == "#":
            break
        out.append(c)
        i += 1
    return "".join(out)


def is_sentence(s: str) -> bool:
    if s.startswith(("res://", "user://")):
        return False
    return " " in s and len(re.findall(r"[A-Za-z][A-Za-z'’-]+", s)) >= 2


def _functions(path: str) -> list:
    """[(name, returns, [(line_no, line)])] in file order; lines before the
    first func form an unnamed one."""
    out = [("", "", [])]
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            m = FUNC.match(line)
            if m:
                out.append((m.group(1), m.group(2) or "", []))
            out[-1][2].append((n, line))
    return out


def scan(root: str = ROOT) -> list:
    """[(kind, path, line, text)] for every counted literal."""
    rows = []
    paths = sorted(glob.glob(os.path.join(root, "scripts", "kernel", "*.gd")))
    if not paths:
        # After a folder rename this would scan nothing and report 0.
        raise SystemExit("i18n_inventory: no scripts under scripts/kernel/")
    for path in paths:
        name = os.path.basename(path)
        for func, returns, lines in _functions(path):
            writes = any(SAVED.search(code_of(line)) for _, line in lines)
            for n, line in lines:
                code = code_of(line)
                if not code or DEV.search(code):
                    continue
                for lit in LITERAL.finditer(code):
                    if not is_sentence(lit.group(1)):
                        continue
                    if returns == "String" and VALIDATOR.search(func):
                        kind = "validator"
                    elif writes:
                        kind = "saved"
                    elif name in MISSIVE_FILES:
                        kind = "missive"
                    elif name in LABEL_FILES or LABEL_KEY.search(code):
                        kind = "label"
                    else:
                        kind = "other"
                    rows.append((kind, os.path.relpath(path, root), n, lit.group(1)))
    return rows


def main() -> None:
    rows = scan()
    if "--lines" in sys.argv:
        for kind, path, n, text in rows:
            print(f"{kind:9} {path}:{n}  {text}")
        return
    print(f"{len(rows)} literals in scripts/kernel/")
    for kind in KINDS:
        print(f"  {kind:9} {sum(1 for r in rows if r[0] == kind)}")
    per = {}
    for _, path, _, _ in rows:
        per[path] = per.get(path, 0) + 1
    print("by file:")
    for path, k in sorted(per.items(), key=lambda x: (-x[1], x[0])):
        print(f"  {k:4} {path}")


if __name__ == "__main__":
    main()
