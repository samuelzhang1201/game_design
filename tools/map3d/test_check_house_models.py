"""Unit tests for the acceptance numbers (check_house_models.py).

  python3 -m pytest tools/map3d/test_check_house_models.py
"""
import io
import math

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


def _sheet(cells, size=10.0, y=0.0):
    """A level square cut into cells x cells squares."""
    at = np.linspace(0.0, size, cells + 1)
    out = []
    for x0, x1 in zip(at, at[1:]):
        for z0, z1 in zip(at, at[1:]):
            out += [[(x0, y, z0), (x0, y, z1), (x1, y, z1)], [(x0, y, z0), (x1, y, z1), (x1, y, z0)]]
    return np.array(out, float)


def _write(path, parts, px):
    """A .glb of (material, triangles, uv) parts, each with a picture px wide."""
    pic = io.BytesIO()
    Image.new("RGB", (px, px)).save(pic, "PNG")
    blob, views, accs, prims = bytearray(), [], [], []

    def view(data):
        blob.extend(b"\0" * (-len(blob) % 4))
        views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)})
        blob.extend(data)
        return len(views) - 1

    def accessor(values, kind, code):
        values = np.asarray(values)
        accs.append({"bufferView": view(values.astype({5126: "<f4", 5123: "<u2"}[code]).tobytes()),
                     "componentType": code, "type": kind, "count": len(values)})
        return len(accs) - 1

    for i, (_name, tri, uv) in enumerate(parts):
        prims.append({"attributes": {"POSITION": accessor(tri.reshape(-1, 3), "VEC3", 5126),
                                     "TEXCOORD_0": accessor(uv.reshape(-1, 2), "VEC2", 5126)},
                      "indices": accessor(np.arange(3 * len(tri)), "SCALAR", 5123), "material": i})
    doc = {"asset": {"version": "2.0"}, "nodes": [{"mesh": 0}], "meshes": [{"primitives": prims}],
           "materials": [{"name": n, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}}} for n, _t, _u in parts],
           "textures": [{"source": 0}], "images": [{"bufferView": view(pic.getvalue()), "mimeType": "image/png"}],
           "accessors": accs, "bufferViews": views, "buffers": [{"byteLength": len(blob)}]}
    write_glb(str(path), doc, blob)
    return str(path)


def _side_on(tri, a_metre):
    """A picture laid on faces of constant z, `a_metre` of its width a metre."""
    return tri[:, :, :2] * a_metre


def _wall(size, y=0.0):
    return np.array([[(0, y, 0), (size, y, 0), (size, y + size, 0)], [(0, y, 0), (size, y + size, 0), (0, y + size, 0)]], float)


def test_the_texels_a_metre_are_the_pictures_own(tmp_path):
    wall, roof = _wall(4.0), _wall(4.0, 5.0)
    path = _write(tmp_path / "a.glb", [("hh_wall_a", wall, _side_on(wall, 0.25)), ("hh_roof_a", roof, _side_on(roof, 0.05))], 128)
    parts = chm.surfaces(path)
    assert chm.texels_a_metre(parts[:1]) == pytest.approx(32.0, rel=1e-4)
    assert chm.texels_a_metre(parts[1:]) == pytest.approx(6.4, rel=1e-4)
    said = {what.split()[0]: ok for cond, _must, ok, what in chm.check(path, 100) if cond == "C2"}
    assert said == {"wall": True, "roof": False}      # a sharp wall does not carry a poor roof


def test_the_footing_counts_for_neither_the_texels_nor_the_source(tmp_path):
    house = _box((0, 0, 0), (6, 5, 6))
    footing = _box((-0.2, -18, -0.2), (6.2, 0.45, 6.2))      # its lid lies flat inside the house
    tri = np.concatenate([house, footing])
    stands = chm.standing(tri)
    assert stands[:12].all() and not stands[12:].any()
    p95, most = chm.moved(tri, stands, house)
    assert most < 1e-9


def test_a_house_whose_walls_run_into_the_ground_still_stands():
    tri = _box((0, -18, 0), (6, 5, 6))
    split = np.concatenate([tri, _box((1, 0, 1), (2, 7, 2))])
    stands = chm.standing(split)
    assert stands[12:].all()                                  # its chimney
    assert stands[:12].sum() == 2                             # its top; the walls' long faces reach underground


@pytest.mark.parametrize("angle,sliver", [(5.0, True), (7.0, False)])
def test_a_sliver_is_an_angle_under_the_limit(angle, sliver):
    tri = np.array([[(0, 0, 0), (1, 0, 0), (1, math.tan(math.radians(angle)), 0)]], float)
    assert chm.sliver_share(tri) == float(sliver)


def test_a_triangle_without_area_is_a_sliver():
    assert chm.sliver_share(np.array([[(0, 0, 0), (1, 0, 0), (2, 0, 0)], [(0, 0, 0), (0, 0, 0), (1, 0, 0)]], float)) == 1.0


def test_the_distance_to_a_triangle_is_exact():
    tri = np.array([[(0, 0, 0), (4, 0, 0), (0, 0, 4)]] * 4, float)
    p = np.array([(1, 3, 1), (-3, 4, 1), (4, 0, 4), (-3, 0, -4)], float)      # over it, past an edge, past the slope, past a corner
    assert chm.to_triangle(p, tri) == pytest.approx([3.0, 5.0, math.sqrt(8.0), 5.0])


def test_the_distance_to_a_surface_is_never_too_near_and_hardly_too_far():
    rng = np.random.default_rng(3)
    tri = rng.random((60, 3, 3)) * 10
    p = rng.random((200, 3)) * 10
    every = np.min([chm.to_triangle(p, np.repeat(t[None], len(p), axis=0)) for t in tri], axis=0)
    over = chm.to_surface(p, tri, rng) - every
    spacing = math.sqrt(chm.areas(tri).sum() / chm.CLOUD)
    assert over.min() > -1e-9 and over.max() < spacing


def test_a_surface_cut_otherwise_has_not_moved_and_a_lifted_one_has():
    fine, coarse = _sheet(20), _sheet(1)
    assert chm.moved(coarse, np.ones(2, bool), fine)[1] < chm.MOVED_P95 / 10
    p95, most = chm.moved(_sheet(1, y=0.1), np.ones(2, bool), fine)
    assert p95 == pytest.approx(0.1 / math.hypot(10, 10), rel=1e-6)
    assert p95 <= most < p95 + chm.MOVED_P95 / 10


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


def test_too_many_triangles_fail_and_a_scored_condition_does_not(tmp_path):
    house = _box((0, 0, 0), (6, 5, 6))
    path = _write(tmp_path / "h.glb", [("hh_wall_h", house, house[:, :, :2])], 64)
    rows = {}
    for cond, must, ok, _what in chm.check(path, 11):
        rows.setdefault(cond, []).append((must, ok))
    assert (True, False) in rows["F1"]
    assert rows["F4"] == [(False, False)]      # three vertices a triangle: low, not a miss
