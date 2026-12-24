"""Unit tests for check_house_models.py, the comparison with a source and the reading of
the houses on the map: each holds a wrong verdict the tool would otherwise give on a
good model, or on a broken one.

  python3 -m pytest tools/map3d/test_check_house_models.py
"""
import check_house_models as chm
import numpy as np
import pytest
from PIL import Image
from scale_houses import write_glb


def _box(lo, hi):
    """A closed box, 12 triangles, glTF's y up."""
    c = np.array([[(lo, hi)[(i >> k) & 1][k] for k in range(3)] for i in range(8)], float)
    quads = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
    return np.array([[c[q[i]] for i in tri] for q in quads for tri in ((0, 1, 2), (0, 2, 3))])


def test_the_footing_is_not_taken_for_a_surface_that_moved():
    house = _box((0, 0, 0), (6, 5, 6))
    footing = _box((-0.2, -18, -0.2), (6.2, 0.45, 6.2))      # its lid lies flat inside the house
    tri = np.concatenate([house, footing])
    stands = chm.standing(tri)
    assert stands[:12].all() and not stands[12:].any()
    _p95, most = chm.moved(tri, stands, house)
    assert most < 1e-9


def test_a_part_the_reduction_lost_is_found():
    house, chimney = _box((0, 0, 0), (6, 5, 6)), _box((1, 5, 1), (2, 9, 2))
    _p95, most = chm.moved(house, np.ones(12, bool), np.concatenate([house, chimney]))
    assert most > chm.MOVED_MAX


def test_a_source_is_turned_scaled_and_stood_on_the_floor():
    house = np.concatenate([_box((-4, 0, -2), (4, 3, 2)), _box((2, 3, -1), (3, 5, 1))])
    # the same house a tenth the size, off its place, turned back by a quarter
    raw = np.stack([-house[:, :, 2], house[:, :, 1], house[:, :, 0]], axis=2) * 0.1 + np.array([0.3, -0.7, 0.2])
    assert chm.stand(raw, house, 90.0) == pytest.approx(house, abs=1e-9)
    assert np.abs(chm.stand(raw, house, -90.0) - house).max() > 1.0


def _house(path, materials):
    """A .glb house that carries no picture: for each of `materials` a standing
    square 2 m a side, which takes the whole of its picture."""
    corners = np.array([(0, 0, 0), (2, 0, 0), (2, 2, 0), (0, 2, 0)], np.float32)
    uv = np.array([(0, 0), (1, 0), (1, 1), (0, 1)], np.float32)
    index = np.array([0, 1, 2, 0, 2, 3], np.uint16)
    blob, views, accessors, primitives = bytearray(), [], [], []
    for n, _name in enumerate(materials):
        for data, component, kind in ((corners + (3 * n, 0, 0), 5126, "VEC3"), (uv, 5126, "VEC2"), (index, 5123, "SCALAR")):
            raw = np.ascontiguousarray(data, np.float32 if component == 5126 else np.uint16).tobytes()
            views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(raw)})
            accessors.append({"bufferView": len(views) - 1, "componentType": component, "count": len(data), "type": kind})
            blob += raw + b"\0" * (-len(raw) % 4)
        first = len(accessors) - 3
        primitives.append({"attributes": {"POSITION": first, "TEXCOORD_0": first + 1}, "indices": first + 2, "material": n})
    write_glb(str(path), {"asset": {"version": "2.0"}, "nodes": [{"mesh": 0}], "meshes": [{"primitives": primitives}],
                          "materials": [{"name": name} for name in materials], "accessors": accessors,
                          "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}, blob)
    return str(path)


LEVELS = ["hh_window0_hut", "hh_wall1_hut", "hh_wall0_hut", "hh_roof0_hut"]


def test_a_house_of_several_levels_is_measured_at_its_fullest(tmp_path):
    parts = chm.surfaces(_house(tmp_path / "hut.glb", LEVELS))
    assert [s["material"] for s in parts] == ["hh_roof0_hut", "hh_wall0_hut", "hh_window0_hut"]


def test_a_file_without_pictures_is_measured_with_its_scenes(tmp_path, monkeypatch):
    Image.new("RGB", (64, 64)).save(tmp_path / "atlas.png")
    (tmp_path / "wall.tres").write_text(
        '''[ext_resource type="Texture2D" path="res://atlas.png" id="atlas"]
[resource]
shader_parameter/albedo_tex = ExtResource("atlas")
''')
    (tmp_path / "hut.tscn").write_text(
        '''[ext_resource type="Material" path="res://wall.tres" id="wall"]
[ext_resource type="Texture2D" path="res://atlas.png" id="slate"]
[sub_resource type="ShaderMaterial" id="roof"]
shader_parameter/albedo_tex = ExtResource("slate")
[node name="Hut"]
surface_material_override/0 = SubResource("roof")
surface_material_override/1 = ExtResource("wall")
surface_material_override/2 = ExtResource("wall")
''')
    monkeypatch.setattr(chm, "ROOT", str(tmp_path))
    monkeypatch.setattr(chm, "SCENES", str(tmp_path))
    assert chm.scene_pictures("hut") == {0: (64, 64), 1: (64, 64), 2: (64, 64)}
    rows = chm.check(_house(tmp_path / "hut.glb", LEVELS), "hut")
    assert [what for what, must, ok, _figures in rows if must and not ok] == []
    assert [figures.split()[:2] for what, _must, _ok, figures in rows if what == "texels"] == [
        ["wall", "32.0"], ["roof", "32.0"]]
