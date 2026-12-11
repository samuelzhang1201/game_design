"""Writes the scenes' own texts into locale/en.po (I18N.md §9, step 24e).

Every `text`, `tooltip_text`, `placeholder_text` or `title` with a letter in a
.tscn under scenes/ is a line of locale/en.po under
`ui.scene.<scene>.<node>.<property>` (SceneWords.key_of), whose words are the
scene's. test_words checks the two agree; run this after changing a scene's
text.

    python3 tools/scene_words.py           # rewrite en.po's ui.scene.* lines
    python3 tools/scene_words.py --check   # exit 1 if any line is missing or differs
"""
import glob
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
EN = os.path.join(ROOT, "locale", "en.po")
PROPS = ("text", "tooltip_text", "placeholder_text", "title")
PREFIX = "ui.scene."


def part(path: str) -> str:
    return re.sub(r"[^a-z0-9_.]", "_", path.lower().replace("/", "."))


def key_of(scene: str, node: str, prop: str) -> str:
    return "%s%s.%s.%s" % (PREFIX, part(scene), "root" if node == "." else part(node), prop)


def _decode(body: str) -> str:
    out, i = [], 0
    while i < len(body):
        c = body[i]
        if c == "\\" and i + 1 < len(body):
            n = body[i + 1]
            out.append({"n": "\n", "t": "\t", '"': '"', "\\": "\\"}.get(n, "\\" + n))
            i += 2
            continue
        out.append(c)
        i += 1
    return "".join(out)


def scene_texts() -> dict:
    """{key: text} for every scene text with a letter."""
    out = {}
    for path in sorted(glob.glob(os.path.join(ROOT, "scenes", "**", "*.tscn"), recursive=True)):
        scene = os.path.relpath(path, os.path.join(ROOT, "scenes"))[:-len(".tscn")]
        src = open(path, encoding="utf-8").read()
        node = None
        i = 0
        lines = src.split("\n")
        while i < len(lines):
            line = lines[i]
            m = re.match(r'^\[node name="([^"]+)"(.*)\]$', line)
            if m:
                p = re.search(r'parent="([^"]*)"', m.group(2))
                if p is None:
                    node = "."
                else:
                    node = m.group(1) if p.group(1) == "." else p.group(1) + "/" + m.group(1)
            elif line.startswith("["):
                node = None
            pm = re.match(r'^(%s) = "(.*)$' % "|".join(PROPS), line)
            if pm and node is not None:
                body = pm.group(2)
                while not re.search(r'(?<!\\)(\\\\)*"$', body) and i + 1 < len(lines):
                    i += 1
                    body += "\n" + lines[i]
                text = _decode(body[:-1])
                if re.search(r"[A-Za-z]", text):
                    out[key_of(scene, node, pm.group(1))] = text
            i += 1
    return out


def _esc(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def main() -> int:
    want = scene_texts()
    text = open(EN, encoding="utf-8").read()
    blocks = text.rstrip("\n").split("\n\n")
    head, entries = blocks[0], blocks[1:]
    mid = lambda b: re.search(r'^msgid "(.*)"$', b, re.M).group(1)
    have = {mid(b): b for b in entries}
    kept = [b for b in entries if not mid(b).startswith(PREFIX)]
    written = ['msgid "%s"\nmsgstr "%s"' % (k, _esc(v)) for k, v in want.items()]
    if written:
        written[0] = "#. a scene's own text, by scene, node and property (SceneWords; tools/scene_words.py; I18N step 24e)\n" + written[0]
    if "--check" in sys.argv:
        bad = [k for k, v in want.items() if k not in have or ('msgstr "%s"' % _esc(v)) not in have[k]]
        stale = [k for k in have if k.startswith(PREFIX) and k not in want]
        for k in bad + stale:
            print(k)
        return 1 if bad or stale else 0
    entries = sorted(kept + written, key=mid)
    open(EN, "w", encoding="utf-8").write("\n\n".join([head] + entries) + "\n")
    print(len(want), "scene texts")
    return 0


if __name__ == "__main__":
    sys.exit(main())
