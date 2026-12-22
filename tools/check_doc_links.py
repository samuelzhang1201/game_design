#!/usr/bin/env python3
"""Every Markdown link points at a file that exists, and every data table named by its path is there.

A link ([text](path)) is a promise that the reader can follow it, and so is a
document named by its path in backticks (`docs/x.md`, `../y.md`): documents are never
planned, only written. A document inside a git-ignored work folder (model_wip) is local
and not checked; any other name in backticks is a mention and may name a file still to
be built. Checked: every tracked Markdown file except ARCHITECTURE_CHANGES.md (a history
log that names removed files on purpose) and addons/ (third-party).

A table's path (data/<folder>/<table>.csv) in a document, a script or a comment is the one
data/tables.csv gives it. This reads comments, so it runs here on every change and not in GUT,
which a change to comments alone does not start.

Run from the repository root; exits 1 and lists what it found.
"""
import csv
import pathlib
import posixpath
import re
import subprocess
import sys

SKIP = {"docs/architecture/ARCHITECTURE_CHANGES.md"}
SKIP_DIRS = ("addons/", ".pytest_cache/")
LINK = re.compile(r"\[[^\]\n]*\]\(([^)\s]+)\)")
CODE_SPAN = re.compile(r"`[^`]*`")
DOC_MENTION = re.compile(r"`((?![^`]*model_wip)[^`\s]*/[^`\s]+\.md)(?:#[^`]*)?`")

TABLE_PATH = re.compile(r"\bdata/((?:[a-z0-9_]+/)*)([a-z0-9_]+)\.csv")
NAMES_TABLES = ("*.md", "*.gd", "*.gdshader", "*.gdshaderinc", "*.glsl", "*.py", "*.sh")


def tracked_names(root: pathlib.Path, *patterns: str) -> list[str]:
    return subprocess.run(["git", "-c", "core.quotePath=false", "ls-files", "--", *patterns], cwd=root,
                          capture_output=True, text=True, check=True).stdout.splitlines()


def tracked(root: pathlib.Path, *patterns: str) -> list[pathlib.Path]:
    return [root / p for p in tracked_names(root, *patterns) if p not in SKIP and not p.startswith(SKIP_DIRS) and (root / p).is_file()]


def documents(root: pathlib.Path) -> list[pathlib.Path]:
    return tracked(root, "*.md")


def stale_table_paths(root: pathlib.Path) -> list[str]:
    with open(root / "data/tables.csv", encoding="utf-8", newline="") as f:
        folders = {row["table"]: row["folder"] for row in csv.DictReader(f)}
    stale = []
    for path in tracked(root, *NAMES_TABLES):
        if path.is_relative_to(root / "tests/fixtures"):
            continue
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            for m in TABLE_PATH.finditer(line):
                folder, table = m[1].rstrip("/"), m[2]
                if table == "balance" and not folder or folders.get(table, folder) != folder:
                    stale.append(f"{path.relative_to(root)}:{n}: {m[0]} (see data/tables.csv)")
    return stale


def dead_links(root: pathlib.Path) -> list[str]:
    dead = []
    # CI's checkout leaves the large art files out, so a tracked file counts as there without being on the disk.
    files = set(tracked_names(root))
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
                if not any(p.exists() or posixpath.relpath(p, root) in files
                           for p in (doc.parent / path, root / path)):
                    dead.append(f"{doc.relative_to(root)}:{n}: {target}")
    return dead


def main() -> int:
    root = pathlib.Path.cwd()
    dead = dead_links(root) + stale_table_paths(root)
    for d in dead:
        print(d)
    return 1 if dead else 0


if __name__ == "__main__":
    sys.exit(main())
