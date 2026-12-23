"""Unit tests for the metres laid on a built mesh (metre_uvs.py).

  python3 -m pytest tools/map3d/test_metre_uvs.py
"""
import math
import struct

import metre_uvs
from scale_houses import read_glb, write_glb


def _tower(sides, radius, height):
    """A round tower's wall as (positions, indices), glTF's y up, facing out."""
    pos, idx = [], []
    for i in range(sides):
        a = 2.0 * math.pi * i / sides
        pos += [(radius * math.cos(a), 0.0, radius * math.sin(a)), (radius * math.cos(a), height, radius * math.sin(a))]
    for i in range(sides):
        lo, hi = 2 * i, 2 * i + 1
        nlo, nhi = 2 * ((i + 1) % sides), 2 * ((i + 1) % sides) + 1
        idx += [lo, hi, nlo, nlo, hi, nhi]
    return pos, idx


def _box(w, d, h):
    """Four walls and a flat top, each face with corners of its own."""
    quads = [
        [(0, 0, d), (w, 0, d), (w, h, d), (0, h, d)],      # +z
        [(w, 0, d), (w, 0, 0), (w, h, 0), (w, h, d)],      # +x
        [(w, 0, 0), (0, 0, 0), (0, h, 0), (w, h, 0)],      # -z
        [(0, 0, 0), (0, 0, d), (0, h, d), (0, h, 0)],      # -x
        [(0, h, d), (w, h, d), (w, h, 0), (0, h, 0)],      # top
    ]
    pos, idx = [], []
    for q in quads:
        n = len(pos)
        pos += [tuple(float(c) for c in p) for p in q]
        idx += [n, n + 1, n + 2, n, n + 2, n + 3]
    return pos, idx


def _corners(pos, idx, uv):
    for t, tri in enumerate(uv):
        yield [pos[idx[3 * t + k]] for k in range(3)], tri


def test_a_wall_is_laid_level_and_true_to_its_size():
    pos, idx = _box(4.0, 6.0, 3.0)
    (uv,), report = metre_uvs.lay([(pos, idx)])
    assert report["patches"] == 4          # a square corner stops the stone
    for ps, tri in list(_corners(pos, idx, uv))[:8]:
        for p, (u, v) in zip(ps, tri):
            assert v == -p[1]              # down the wall: minus the height
        for a in range(3):
            b = (a + 1) % 3
            assert math.isclose(math.dist(tri[a], tri[b]), math.dist(ps[a], ps[b]), abs_tol=1e-9)


def test_a_wall_reads_left_to_right_from_outside():
    pos, idx = _box(4.0, 6.0, 3.0)
    (uv,), _report = metre_uvs.lay([(pos, idx)])
    # the +z wall, seen from +z: x grows to the right, and so must u
    ps, tri = next(_corners(pos, idx, uv))
    assert tri[1][0] - tri[0][0] == ps[1][0] - ps[0][0] == 4.0


def test_a_flat_face_takes_its_place_on_the_ground():
    pos, idx = _box(4.0, 6.0, 3.0)
    (uv,), _report = metre_uvs.lay([(pos, idx)])
    for ps, tri in list(_corners(pos, idx, uv))[8:]:
        for p, at in zip(ps, tri):
            assert at == (p[0], p[2])


def test_the_stone_runs_on_round_a_tower_with_one_seam():
    pos, idx = _tower(24, 3.0, 10.0)
    (uv,), report = metre_uvs.lay([(pos, idx)])
    assert report == {"patches": 1, "seam_edges": 1}
    side = 2.0 * 3.0 * math.sin(math.pi / 24)
    for ps, tri in _corners(pos, idx, uv):
        us = [u for u, _v in tri]
        assert math.isclose(max(us) - min(us), side, rel_tol=0.01)
        assert all(v == -p[1] for p, (_u, v) in zip(ps, tri))


def _glb(path, pos, idx, picture):
    blob = struct.pack("<%df" % (3 * len(pos)), *[c for p in pos for c in p])
    views = [{"buffer": 0, "byteOffset": 0, "byteLength": len(blob), "target": 34962}]
    blob += b"\0" * (-len(blob) % 4)
    at = len(blob)
    blob += struct.pack("<%dH" % len(idx), *idx)
    views.append({"buffer": 0, "byteOffset": at, "byteLength": 2 * len(idx), "target": 34963})
    blob += b"\0" * (-len(blob) % 4)
    views.append({"buffer": 0, "byteOffset": len(blob), "byteLength": len(picture)})
    blob += picture
    doc = {"asset": {"version": "2.0"}, "buffers": [{"byteLength": len(blob)}], "bufferViews": views,
           "accessors": [{"bufferView": 0, "componentType": 5126, "count": len(pos), "type": "VEC3"},
                         {"bufferView": 1, "componentType": 5123, "count": len(idx), "type": "SCALAR"}],
           "images": [{"bufferView": 2, "mimeType": "image/jpeg"}],
           "meshes": [{"primitives": [{"attributes": {"POSITION": 0}, "indices": 1}]}]}
    write_glb(path, doc, blob)


def test_the_built_file_keeps_everything_but_gains_its_metres(tmp_path):
    path = str(tmp_path / "tower.glb")
    pos, idx = _tower(24, 3.0, 10.0)
    _glb(path, pos, idx, b"not a real picture")
    report = metre_uvs.relay(path)
    assert report["vertices"] == report["vertices_before"] + 2     # the seam's two vertices, doubled
    doc, blob = read_glb(path)
    prim = doc["meshes"][0]["primitives"][0]
    new_pos = metre_uvs._rows(doc, blob, prim["attributes"]["POSITION"])
    new_idx = [i[0] for i in metre_uvs._rows(doc, blob, prim["indices"])]
    metres = metre_uvs._rows(doc, blob, prim["attributes"]["TEXCOORD_1"])
    assert len(metres) == len(new_pos)
    assert [new_pos[i] for i in new_idx] == [struct.unpack("<3f", struct.pack("<3f", *pos[i])) for i in idx]
    picture = doc["bufferViews"][doc["images"][0]["bufferView"]]
    assert bytes(blob[picture["byteOffset"]:picture["byteOffset"] + picture["byteLength"]]) == b"not a real picture"
    once = open(path, "rb").read()
    metre_uvs.relay(path)
    assert open(path, "rb").read() == once                         # laid again, nothing moves
