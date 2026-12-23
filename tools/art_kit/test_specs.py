"""The add-on's ceilings are the acceptance standard's.

  python3 -m pytest tools/art_kit/test_specs.py
"""
import json
import pathlib
import re

import pytest

ROOT = pathlib.Path(__file__).resolve().parents[2]
STANDARD = ROOT / "docs" / "art_team" / "建筑模型验收标准.md"
SPECS = ROOT / "tools" / "art_kit" / "blender" / "cc_art_check" / "specs.json"
BUILDINGS = ("house", "barn", "landmark", "pier")      # the roles the standard covers


def _ceilings():
    """{type or its family: ceiling}, read from the table of section 2."""
    text = STANDARD.read_text(encoding="utf-8")
    table = text[text.index("## 2."):text.index("## 3.")]
    out = {}
    for types, most in re.findall(r"^\| [^|]+ \| ([a-z_、]+) \| ([\d,]+) \|", table, re.M):
        for t in types.split("、"):
            out[t] = int(most.replace(",", ""))
    return out


@pytest.mark.skipif(not STANDARD.exists(), reason="CI checks the tools out without the documents")
def test_every_building_has_the_standards_ceiling():
    ceilings = _ceilings()
    assert len(ceilings) == 11
    houses = json.loads(SPECS.read_text(encoding="utf-8"))["houses"]
    for t, spec in houses.items():
        if spec["role"] not in BUILDINGS:
            continue
        family = t if t in ceilings else t.rsplit("_", 1)[0]
        assert spec["tris"] == ceilings[family], t
