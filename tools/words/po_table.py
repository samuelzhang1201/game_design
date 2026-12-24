"""locale/en.po as the tools that write its generated lines read it (I18N.md §4).

A generator owns every line under its key prefix: `write` drops those lines,
adds the given ones and keeps the file sorted by key; `check` lists the keys
that are missing, differ or are stale. Used by tools/words/scene_words.py and
tools/words/data_words.py.
"""
import os
import re

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
EN = os.path.join(ROOT, "locale", "en.po")


def esc(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def _mid(block: str) -> str:
    return re.search(r'^msgid "(.*)"$', block, re.M).group(1)


def _read():
    blocks = open(EN, encoding="utf-8").read().rstrip("\n").split("\n\n")
    return blocks[0], blocks[1:]


def check(prefix: str, want: dict) -> list:
    """The keys under `prefix` that are missing, differ from `want`, or are stale."""
    _, entries = _read()
    have = {_mid(b): b for b in entries}
    bad = [k for k, v in want.items() if k not in have or ('msgstr "%s"' % esc(v)) not in have[k]]
    stale = [k for k in have if k.startswith(prefix) and k not in want]
    return bad + stale


def write(prefix: str, want: dict, note: str) -> None:
    """Replace every line under `prefix` with `want` ({key: English}), the first under `note`."""
    head, entries = _read()
    kept = [b for b in entries if not _mid(b).startswith(prefix)]
    written = ['msgid "%s"\nmsgstr "%s"' % (k, esc(v)) for k, v in want.items()]
    if written:
        written[0] = "#. " + note + "\n" + written[0]
    entries = sorted(kept + written, key=_mid)
    open(EN, "w", encoding="utf-8").write("\n\n".join([head] + entries) + "\n")
