"""Builds the game's Chinese face, BKW Song (I18N.md §4, "The Chinese face").

BKW Song is a subset of Adobe's Source Han Serif CN. It stands behind the Latin
faces as their fallback (assets/fonts/roles/*.tres), so a character they lack is
drawn from it, and one it lacks too comes from the player's system font.

What each weight holds:
  Regular   every character the game's texts use, and all of GB 2312: the lines a
            language model writes and what the player types are not bound to the
            translation's vocabulary
  SemiBold  every character the game's texts use, and GB 2312 level 1; a rarer
            one is drawn from the Regular behind it

What differs from the original besides the missing glyphs:
  the name     the licence reserves the name "Source" for the original, so the
               subset carries its own (OFL condition 3)
  the line     ascent, descent and underline stand inside those of every Latin
               face: Godot takes a line's height from the tallest face in the
               chain, and a fallback must not move a line it draws nothing on
               (assets/fonts/chinese.tres and chinese_bold.tres then set the
               characters in the middle of the lines they do draw)
  the layout   no OpenType layout or vertical metrics: the game sets Chinese in
               horizontal lines only

The originals are not in the repository (11 MB each). Download the two files named
in SOURCES from the `release` branch of github.com/adobe-fonts/source-han-serif,
folder SubsetOTF/CN, into one folder. The same originals, texts and fontTools
version (FONTTOOLS) give the same bytes.

    python3 -m pip install fonttools==4.66.1
    python3 tools/words/build_chinese_font.py <folder>
"""
import glob
import hashlib
import os
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "assets", "fonts")
FONTTOOLS = "4.66.1"
FAMILY = "BKW Song"
VERSION = "2.003"  # the original's
SOURCES = {
    "Regular": ("SourceHanSerifCN-Regular.otf", "3754ea669c530e2473354f8f6d9f79680a44d7e26ec7d00eeabee4a7e0753c5d"),
    "SemiBold": ("SourceHanSerifCN-SemiBold.otf", "50d3f12201ce2dd840650b6bfa47ebb8572ecf767eec0e5ccb20a247b5bfa805"),
}
# The files whose every character must be in the face; tests/ui/test_chinese_font.gd reads the same.
TEXTS = ["locale/en.po", "locale/zh.po", "game_story/zh/**/*.md"]
# Per mille of the em. Below the lowest Latin ascent (UnifrakturMaguntia, 784) and descent (CrimsonPro, 214).
ASCENT = 780
DESCENT = 210
# GB 2312 by its rows: 1-3 are punctuation, symbols and full-width forms, 16-55 level 1, 56-87 level 2.
SYMBOL_ROWS = range(1, 4)
LEVEL_1_ROWS = range(16, 56)
LEVEL_2_ROWS = range(56, 88)
DROPPED_TABLES = ["BASE", "DSIG", "GDEF", "GPOS", "GSUB", "VORG", "vhea", "vmtx"]


def text_characters() -> set:
    """Every character of the game's texts that is not plain ASCII."""
    found = set()
    for pattern in TEXTS:
        for path in glob.glob(os.path.join(ROOT, pattern), recursive=True):
            with open(path, encoding="utf-8") as f:
                found.update(f.read())
    return {ord(c) for c in found if ord(c) > 0x7E}


def gb2312(*rows: range) -> set:
    found = set()
    for row in (r for span in rows for r in span):
        for cell in range(1, 95):
            try:
                found.add(ord(bytes([0xA0 + row, 0xA0 + cell]).decode("gb2312")))
            except UnicodeDecodeError:
                pass  # the standard leaves this cell empty
    return found


def characters(weight: str) -> set:
    common = gb2312(SYMBOL_ROWS, LEVEL_1_ROWS)
    if weight == "Regular":
        common |= gb2312(LEVEL_2_ROWS)
    return text_characters() | common


def rename(font, weight: str) -> None:
    """The subset's own name in both places a font carries one: the name table and the CFF table."""
    full = "%s %s" % (FAMILY, weight)
    postscript = "%s-%s" % (FAMILY.replace(" ", ""), weight)
    plain = weight == "Regular"
    table = font["name"]
    table.names = [n for n in table.names if n.langID == 0x409]  # the Chinese name records name the original
    for name_id in (16, 17):
        table.removeNames(nameID=name_id)
    names = {
        1: FAMILY if plain else full,
        2: "Regular",
        3: "%s;%s" % (VERSION, postscript),
        4: full,
        5: "Version %s; a subset for Beyond the King's Words" % VERSION,
        6: postscript,
    }
    if not plain:
        names.update({16: FAMILY, 17: weight})
    for name_id, text in names.items():
        table.setName(text, name_id, 3, 1, 0x409)
    cff = font["CFF "].cff
    cff.fontNames = [postscript]
    top = cff.topDictIndex[0]
    top.FamilyName = FAMILY
    top.FullName = full
    for part in top.FDArray:
        part.FontName = part.FontName.replace("SourceHanSerifCN", FAMILY.replace(" ", ""))


def fit_the_line(font) -> None:
    per_mille = font["head"].unitsPerEm / 1000
    hhea, os2, post = font["hhea"], font["OS/2"], font["post"]
    hhea.ascent = os2.sTypoAscender = round(ASCENT * per_mille)
    hhea.descent = os2.sTypoDescender = -round(DESCENT * per_mille)
    hhea.lineGap = os2.sTypoLineGap = 0
    post.underlinePosition = post.underlineThickness = 0


def build(folder: str, weight: str) -> str:
    from fontTools import subset

    name, digest = SOURCES[weight]
    source = os.path.join(folder, name)
    with open(source, "rb") as f:
        if hashlib.sha256(f.read()).hexdigest() != digest:
            raise SystemExit("%s is not the release this tool was written for (version %s)" % (source, VERSION))
    options = subset.Options()
    options.layout_features = []
    options.drop_tables += DROPPED_TABLES
    options.name_IDs = ["*"]
    options.name_languages = ["*"]
    options.notdef_outline = True
    options.recalc_timestamp = False
    font = subset.load_font(source, options)
    wanted = characters(weight)
    absent = wanted - set(font.getBestCmap())
    if absent:
        raise SystemExit("%s has no glyph for: %s" % (name, " ".join("U+%04X" % c for c in sorted(absent))))
    cutter = subset.Subsetter(options)
    cutter.populate(unicodes=wanted)
    cutter.subset(font)
    rename(font, weight)
    fit_the_line(font)
    out = os.path.join(OUT, "%s-%s.otf" % (FAMILY.replace(" ", ""), weight))
    font.save(out)
    print("%s: %d characters, %d bytes" % (os.path.relpath(out, ROOT), len(wanted), os.path.getsize(out)))
    return out


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    try:
        import fontTools
    except ImportError:
        raise SystemExit("needs fontTools: python3 -m pip install fonttools==%s" % FONTTOOLS)
    if fontTools.version != FONTTOOLS:
        raise SystemExit("needs fontTools %s, not %s: another version may write other bytes" % (FONTTOOLS, fontTools.version))
    for weight in SOURCES:
        build(sys.argv[1], weight)


if __name__ == "__main__":
    main()
