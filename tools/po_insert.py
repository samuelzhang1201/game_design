"""Adds lines to locale/en.po (I18N.md §4, "Adding lines").

The lines come as a JSON object, key -> words:
  "key": "words"                         a line
  "key": ["a note for translators", "words"]   a line with a note (#.)
  "key": {"one": "...", "other": "..."}   a plural line (msgid_plural; its count param is n)
Each line goes in before the first line whose key sorts after it, and the
lines already there keep their order; quotes, backslashes and line breaks
are escaped (an unescaped line break makes Godot drop the whole table). A key the
table already holds is refused and nothing is written.

    python3 tools/po_insert.py lines.json                # into locale/en.po
    python3 tools/po_insert.py lines.json --po other.po  # into another table
"""
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
MSGID = re.compile(r'^msgid "(.*)"$', re.M)


def escape(text: str) -> str:
    return text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def entry(key: str, words) -> str:
    note = ""
    if isinstance(words, list):
        note, words = "#. %s\n" % words[0], words[1]
    if isinstance(words, dict):
        return note + 'msgid "%s"\nmsgid_plural "%s"\nmsgstr[0] "%s"\nmsgstr[1] "%s"' % (
            key, key, escape(words["one"]), escape(words["other"]))
    return note + 'msgid "%s"\nmsgstr "%s"' % (key, escape(words))


def insert(po_text: str, lines: dict) -> str:
    """The table with `lines` added in key order; ValueError for a key it holds."""
    blocks = po_text.rstrip("\n").split("\n\n")
    head, entries = blocks[0], blocks[1:]
    have = {MSGID.search(b).group(1) for b in entries}
    held = sorted(k for k in lines if k in have)
    if held:
        raise ValueError("already in the table: " + ", ".join(held))
    # each new line goes before the first held line whose key sorts after it;
    # the held lines keep their order
    for key in sorted(lines):
        at = next((i for i, b in enumerate(entries) if MSGID.search(b).group(1) > key), len(entries))
        entries.insert(at, entry(key, lines[key]))
    return "\n\n".join([head] + entries) + "\n"


def main(argv: list) -> int:
    args = [a for a in argv[1:] if not a.startswith("--")]
    po = os.path.join(ROOT, "locale", "en.po")
    if "--po" in argv:
        po = argv[argv.index("--po") + 1]
        args.remove(po)
    if len(args) != 1:
        print(__doc__)
        return 2
    lines = json.load(open(args[0], encoding="utf-8"))
    try:
        text = insert(open(po, encoding="utf-8").read(), lines)
    except ValueError as e:
        print(e)
        return 1
    open(po, "w", encoding="utf-8").write(text)
    print("%d lines added to %s" % (len(lines), os.path.relpath(po, ROOT)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
