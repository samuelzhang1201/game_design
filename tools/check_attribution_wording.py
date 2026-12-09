#!/usr/bin/env python3
"""No comment, document or data text credits a person as "the owner".

A comment says what the code does and why, now. It does not say who asked or when
("owner 2026-09-14: ...", "the owner's ruling", "owner asked for ..."): that history is
in git and the issue, and it only adds noise to every reader's context. A decision that is
Tommy's is written as his, in his documents; where who decided is not certain the
sentence stands without a name.

This does not touch the word where it is the game's or the code's own: a manor's owner,
`MapOwnership`, a Godot node's `owner`, a kernel table's owners. Only the phrases that put a
person behind a sentence are matched. Checked: every tracked text file except addons/ and the
upstream map exports. Run from the repository root; exits 1 and lists the lines.
"""
import pathlib
import re
import subprocess
import sys

SKIP_PREFIXES = ("addons/", "assets/maps/model_wip/")
SKIP_FILES = {"tools/check_attribution_wording.py", "tools/test_check_attribution_wording.py"}
BINARY = (".png", ".jpg", ".webp", ".glb", ".ogg", ".wav", ".mp3", ".blend", ".ttf", ".otf",
          ".exr", ".hdr", ".uid", ".import", ".svg", ".gif", ".bin", ".po", ".pot")

PERSON = re.compile(
    r"\bowner(?:['’]s)?[ \t-]+(?:\d{4}-\d\d|ruling|rulings|request|report|item|rule|choice|review|"
    r"batch|approved|asleep|decides|decided|asked|asks|wants|chose|picked|said|says|ruled|rejected|"
    r"pulled|designated|generated|exports|exported|modelled|picks|answered)\b"
    r"|\bthe owner['’]s (?:Blender|Tripo|paid|PAID|hand|open|ask|pick|workflow|reference|design|rig)\b"
    r"|\bowner[:：] ?[一-鿿]|(?-i:\bthe OWNER['’]s\b)",
    re.IGNORECASE,
)


def tracked(root: pathlib.Path) -> list[str]:
    out = subprocess.run(["git", "-c", "core.quotePath=false", "ls-files", "-z"], cwd=root,
                         capture_output=True, text=True, check=True).stdout.split("\0")
    return [p for p in out if p and not p.startswith(SKIP_PREFIXES) and p not in SKIP_FILES
            and not p.endswith(BINARY)]


def offences(root: pathlib.Path) -> list[str]:
    found = []
    for rel in tracked(root):
        try:
            text = (root / rel).read_text(encoding="utf-8")
        except (UnicodeDecodeError, OSError):
            continue
        for n, line in enumerate(text.splitlines(), 1):
            m = PERSON.search(line)
            if m:
                found.append(f"{rel}:{n}: {line[max(0, m.start() - 30):m.end() + 30].strip()}")
    return found


def main() -> int:
    found = offences(pathlib.Path.cwd())
    for line in found:
        print(line)
    if found:
        print(f"\n{len(found)} line(s) credit a person as \"the owner\". Say what the code does and why, "
              "without who asked; see CLAUDE.md, \"Writing things down\".")
        return 1
    print("No person is credited as \"the owner\".")
    return 0


if __name__ == "__main__":
    sys.exit(main())
