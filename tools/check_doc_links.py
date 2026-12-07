#!/usr/bin/env python3
"""Every Markdown link in the rule and design documents points at a file that exists.

A link ([text](path)) is a promise that the reader can follow it, and so is a
document named by its path in backticks (`docs/x.md`, `../y.md`): documents are never
planned, only written. A document inside a git-ignored work folder (model_wip) is local
and not checked; any other name in backticks is a mention and may name a file still to
be built. Checked: every tracked Markdown file except ARCHITECTURE_CHANGES.md (a history
log that names removed files on purpose) and addons/ (third-party). Run from the
repository root; exits 1 and lists the dead links.
"""
import pathlib
import re
import subprocess
import sys

SKIP = {"docs/architecture/ARCHITECTURE_CHANGES.md"}
SKIP_DIRS = ("addons/", ".pytest_cache/")
LINK = re.compile(r"\[[^\]\n]*\]\(([^)\s]+)\)")
CODE_SPAN = re.compile(r"`[^`]*`")
DOC_MENTION = re.compile(r"`((?![^`]*model_wip)[^`\s]*/[^`\s]+\.md)(?:#[^`]*)?`")


def documents(root: pathlib.Path) -> list[pathlib.Path]:
    out = subprocess.run(["git", "-c", "core.quotePath=false", "ls-files", "--", "*.md"], cwd=root,
                         capture_output=True, text=True, check=True).stdout.splitlines()
    return [root / p for p in out if p not in SKIP and not p.startswith(SKIP_DIRS)]


def dead_links(root: pathlib.Path) -> list[str]:
    dead = []
    for doc in documents(root):
        fenced = False
        for n, line in enumerate(doc.read_text(encoding="utf-8").splitlines(), 1):
            if line.lstrip().startswith("```"):
                fenced = not fenced
                continue
            if fenced:
                continue
            for target in LINK.findall(CODE_SPAN.sub("", line)) + DOC_MENTION.findall(line):
                path = target.split("#", 1)[0]
                if not path or "://" in path or path.startswith("mailto:"):
                    continue
                if not (doc.parent / path).exists() and not (root / path).exists():
                    dead.append(f"{doc.relative_to(root)}:{n}: {target}")
    return dead


def main() -> int:
    dead = dead_links(pathlib.Path.cwd())
    for d in dead:
        print(d)
    return 1 if dead else 0


if __name__ == "__main__":
    sys.exit(main())
