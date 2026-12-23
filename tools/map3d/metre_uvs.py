"""Lay a second UV set, in METRES, on the built palace meshes.

  python3 tools/map3d/metre_uvs.py [type ...]      # default: the three palaces

Why: a palace wears Tripo's own 2K picture over 50,000 m2 of wall, about six
texels a metre, and a stone laid by the metre (the town walls': 2048 texels
every 7 m) cannot lie on it without knowing where each face is. TEXCOORD_0
stays Tripo's; TEXCOORD_1 (Godot's UV2) says, for every corner of every face:

  * u: metres ALONG the surface, level, growing to the right as seen from
    outside. It runs on round a tower and stops at a corner sharper than
    CREASE_DEG, as a mason's courses do.
  * v: metres DOWN the surface. On a wall (WALL_UP) it is exactly minus the
    height above the floor, so every course is level and the courses of two
    walls meet; on a roof it runs down the slope from the patch's own ridge;
    a face that lies flat (FLAT_UP) takes x and z.

Why this walks the built .glb and not the Blender build (tripo_houses.py
build_hd): the built palaces were rescaled by scale_houses.py, so building
again from the sources gives another size, footing and triangle count, and
the towns' bake stands on the built ones. Only the vertices that need two
places (a seam where the stone stops, SEAM_M) are doubled; positions, normals,
TEXCOORD_0, colours, pictures and triangles are what they were.

Run it again after a palace is exported: it replaces the set it finds.
"""
import math
import os
import struct
import sys
from collections import deque

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scale_houses import OUT, read_glb, write_glb  # noqa: E402

TYPES = ("palace", "palace_b", "palace_c")
WALL_UP = 0.5         # a face whose normal rises or falls less than this is a wall
FLAT_UP = 0.95        # one past this lies flat
CREASE_DEG = 40.0     # the stone does not run on round a sharper corner
SMOOTH = 2            # passes that even a rough wall's normals before its stone is laid
WELD_M = 1e-4         # the export doubled every vertex on a seam: closer than this is one place
SEAM_M = 0.03         # two faces that place a shared vertex closer than this share it: no seam is cut for less
UP = (0.0, 1.0, 0.0)  # glTF stands on y
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
PACK = {5121: "B", 5123: "H", 5125: "I", 5126: "f"}
ARRAY_BUFFER = 34962


def _sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def _cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def _unit(a):
    n = math.sqrt(_dot(a, a))
    return (a[0] / n, a[1] / n, a[2] / n) if n > 1e-12 else None


def lay(surfaces):
    """`surfaces`: one (positions, indices) per surface of a mesh. Returns
    (uv, report): uv[s][t] the three corners' (u, v) of triangle t of surface
    s, in metres."""
    place = {}
    faces = []      # (surface, triangle, welded vertices, positions, unit normal, area)
    for s, (pos, idx) in enumerate(surfaces):
        for t in range(len(idx) // 3):
            ps = [pos[idx[3 * t + k]] for k in range(3)]
            gs = [place.setdefault(tuple(round(c / WELD_M) for c in p), len(place)) for p in ps]
            n = _cross(_sub(ps[1], ps[0]), _sub(ps[2], ps[0]))
            area = math.sqrt(_dot(n, n)) / 2.0
            faces.append((s, t, gs, ps, _unit(n), area))
    kind = []       # 0 wall, 1 slope, 2 flat or too thin to say
    for _s, _t, gs, _ps, n, _a in faces:
        if n is None or len(set(gs)) < 3:
            kind.append(2)
        else:
            kind.append(2 if abs(n[1]) >= FLAT_UP else (0 if abs(n[1]) < WALL_UP else 1))
    edges = {}
    for f, face in enumerate(faces):
        if kind[f] == 2:
            continue
        gs = face[2]
        for k in range(3):
            a, b = gs[k], gs[(k + 1) % 3]
            edges.setdefault((a, b) if a < b else (b, a), []).append(f)
    bend = math.cos(math.radians(CREASE_DEG))
    near = [[] for _ in faces]      # (neighbour, the edge's two welded vertices)
    for (a, b), fs in edges.items():
        for f in fs:
            for g in fs:
                if g != f and kind[g] == kind[f] and _dot(faces[f][4], faces[g][4]) > bend:
                    near[f].append((g, a, b))
    even = [tuple(c * face[5] for c in face[4]) if face[4] else (0.0, 0.0, 0.0) for face in faces]
    for _ in range(SMOOTH):
        nxt = []
        for f, e in enumerate(even):
            x, y, z = e
            for g, _a, _b in near[f]:
                x += even[g][0]
                y += even[g][1]
                z += even[g][2]
            nxt.append((x, y, z))
        even = nxt

    def frame(f):
        n = _unit(even[f]) or faces[f][4]
        along = _unit(_cross(UP, n)) or _unit(_cross(UP, faces[f][4])) or (1.0, 0.0, 0.0)
        return along, _unit(_cross(n, along))

    out = [[None] * (len(idx) // 3) for _pos, idx in surfaces]
    held = {}       # face -> {welded vertex: (u, metres up)}
    patches = 0
    for seed in sorted(range(len(faces)), key=lambda f: -faces[f][5]):
        if seed in held:
            continue
        gs, ps = faces[seed][2], faces[seed][3]
        if kind[seed] == 2:
            held[seed] = {g: (p[0], -p[2]) for g, p in zip(gs, ps)}
            continue
        patches += 1
        wall = kind[seed] == 0
        along, rise = frame(seed)
        held[seed] = {g: (_dot(p, along), p[1] if wall else _dot(p, rise)) for g, p in zip(gs, ps)}
        queue = deque([seed])
        while queue:
            f = queue.popleft()
            for g, a, b in near[f]:
                if g in held:
                    continue
                along, rise = frame(g)
                got = {}
                for v, p in zip(faces[g][2], faces[g][3]):
                    if v == a or v == b:
                        got[v] = held[f][v]
                        continue
                    u = h = 0.0
                    for w in (a, b):
                        d = _sub(p, faces[f][3][faces[f][2].index(w)])
                        u += held[f][w][0] + _dot(d, along)
                        h += held[f][w][1] + _dot(d, rise)
                    got[v] = (u / 2.0, p[1] if wall else h / 2.0)
                held[g] = got
                queue.append(g)
    for f, (s, t, gs, _ps, _n, _a) in enumerate(faces):
        out[s][t] = [(held[f][g][0], -held[f][g][1]) for g in gs]
    seams = 0
    for (a, b), fs in edges.items():
        if len(fs) == 2 and (fs[1], a, b) in near[fs[0]]:
            f, g = fs
            if any(math.dist(held[f][v], held[g][v]) > 0.05 for v in (a, b)):
                seams += 1
    return out, {"patches": patches, "seam_edges": seams}


def _view(doc, blob, acc):
    """(accessor, its bytes, bytes a row): every accessor of a built house
    has a buffer view of its own."""
    a = doc["accessors"][acc]
    bv = doc["bufferViews"][a["bufferView"]]
    row = struct.calcsize(PACK[a["componentType"]]) * WIDTH[a["type"]]
    assert a.get("byteOffset", 0) == 0 and bv.get("byteStride", row) == row and "sparse" not in a, "accessor %d shares its view" % acc
    off = bv.get("byteOffset", 0)
    return a, bytes(blob[off:off + a["count"] * row]), row


def _rows(doc, blob, acc):
    a, raw, row = _view(doc, blob, acc)
    fmt = "<%d%s" % (WIDTH[a["type"]], PACK[a["componentType"]])
    return [struct.unpack_from(fmt, raw, i * row) for i in range(a["count"])]


def relay(path):
    """Write the metres into the .glb at `path`; returns what changed."""
    doc, blob = read_glb(path)
    assert len(doc["meshes"]) == 1, "%s holds %d meshes" % (path, len(doc["meshes"]))
    prims = doc["meshes"][0]["primitives"]
    surfaces = [(_rows(doc, blob, p["attributes"]["POSITION"]), [i[0] for i in _rows(doc, blob, p["indices"])]) for p in prims]
    uv, report = lay(surfaces)
    fresh = {}      # buffer view -> its new bytes
    before = after = 0
    for p, (pos, idx), corners in zip(prims, surfaces, uv):
        new_of, old_of, metres, new_idx = {}, [], [], []
        for t, tri in enumerate(corners):
            for k, at in enumerate(tri):
                i = idx[3 * t + k]
                j = next((j for j in new_of.setdefault(i, []) if math.dist(metres[j], at) < SEAM_M), None)
                if j is None:
                    j = len(old_of)
                    new_of[i].append(j)
                    old_of.append(i)
                    metres.append(at)
                new_idx.append(j)
        before += len(pos)
        after += len(old_of)
        for name, acc in p["attributes"].items():
            if name == "TEXCOORD_1":
                continue
            a, raw, row = _view(doc, blob, acc)
            fresh[a["bufferView"]] = b"".join(raw[i * row:(i + 1) * row] for i in old_of)
            a["count"] = len(old_of)
        a = doc["accessors"][p["indices"]]
        a["componentType"] = 5125 if len(old_of) > 65535 else 5123
        fresh[a["bufferView"]] = struct.pack("<%d%s" % (len(new_idx), PACK[a["componentType"]]), *new_idx)
        if "TEXCOORD_1" not in p["attributes"]:
            doc["bufferViews"].append({"buffer": 0, "byteLength": 0, "target": ARRAY_BUFFER})
            doc["accessors"].append({"bufferView": len(doc["bufferViews"]) - 1, "componentType": 5126, "type": "VEC2"})
            p["attributes"]["TEXCOORD_1"] = len(doc["accessors"]) - 1
        a = doc["accessors"][p["attributes"]["TEXCOORD_1"]]
        a["count"] = len(old_of)
        fresh[a["bufferView"]] = struct.pack("<%df" % (2 * len(metres)), *[c for m in metres for c in m])
    out = bytearray()
    for i, bv in enumerate(doc["bufferViews"]):
        data = fresh[i] if i in fresh else bytes(blob[bv.get("byteOffset", 0):bv.get("byteOffset", 0) + bv["byteLength"]])
        out += b"\0" * (-len(out) % 4)
        bv["byteOffset"] = len(out)
        bv["byteLength"] = len(data)
        out += data
    doc["buffers"][0]["byteLength"] = len(out) + (-len(out) % 4)
    write_glb(path, doc, out)
    report.update(vertices_before=before, vertices=after)
    return report


def main():
    for t in sys.argv[1:] or TYPES:
        print(t, relay(os.path.join(OUT, t, t + ".glb")))


if __name__ == "__main__":
    main()
