#!/usr/bin/env python3
"""Every Markdown link in the rule and design documents points at a file that exists.

A link ([text](path)) is a promise that the reader can follow it, and so is a
document named in backticks (`docs/...`, `../x.md`): documents are never planned, only
written. Another name in backticks is a mention and may name a file still to be built. The documents checked are
the ones agents and the owner read as current rules: CLAUDE.md, AGENTS.md,
cicd_procedure.md, RANDOM_EVENTS.md, docs/design/, docs/architecture/ (but not
ARCHITECTURE_CHANGES.md, a history log that names removed files on purpose) and
game_story/. Run from the repository root; exits 1 and lists the dead links.
"""
import pathlib
import re
import subprocess
import sys

ROOTS = ["CLAUDE.md", "AGENTS.md", "cicd_procedure.md", "RANDOM_EVENTS.md",
         "docs/design", "docs/architecture", "game_story"]
SKIP = {"docs/architecture/ARCHITECTURE_CHANGES.md"}
LINK = re.compile(r"\]\(([^)\s]+)\)")
DOC_MENTION = re.compile(r"`((?:docs/|\.\./)[^`\s]+\.md)(?:#[^`]*)?`")


def documents(root: pathlib.Path) -> list[pathlib.Path]:
    out = subprocess.run(["git", "ls-files", "--", *ROOTS], cwd=root,
                         capture_output=True, text=True, check=True).stdout.split()
    return [root / p for p in out if p.endswith(".md") and p not in SKIP]


def dead_links(root: pathlib.Path) -> list[str]:
    dead = []
    for doc in documents(root):
        for n, line in enumerate(doc.read_text(encoding="utf-8").splitlines(), 1):
            for target in LINK.findall(line) + DOC_MENTION.findall(line):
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
