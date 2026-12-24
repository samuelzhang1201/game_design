"""Measure a building model for the acceptance standard.

  python3 tools/map3d/check_house_models.py                        # every built house
  python3 tools/map3d/check_house_models.py cottage_a church       # some of them
  python3 tools/map3d/check_house_models.py cottage_a --glb new/cottage_a.glb
  python3 tools/map3d/check_house_models.py cottage_a --source cottage_a_tripo.glb [--yaw 0]

Read-only. It measures what a calculation can tell of a model, and its
thresholds are set here; docs/art_team/建筑模型验收标准.md asks only for the rest:

  * triangles and materials against the type's ceilings
  * vertices per triangle (a note, so it never fails a model)
  * texels a metre on what stands above the ground, the median by area,
    the walls and the roof each by itself
  * the share of slivers, triangles with an angle under SLIVER_DEG
  * with --source: how far the surface moved from the model it was reduced
    from, both ways, as a share of that model's diagonal

Exits 1 when a must is missed. Holes and flipped faces are
census_house_meshes.py's: a second census here would drift from it.

The ceilings come from the Blender add-on's specs.json, which
tools/art_kit/extract_specs.py writes, so the add-on and this tool cannot
disagree.

The source is a raw generation: it is turned by --yaw (JOBS in
tripo_houses/tripo_houses.py), scaled to the model's footprint, centred and
stood on the floor, as tripo_houses.load_all does.

The texels and the distance moved leave the footing out (`standing`): the game adds it, its stone may
overlap in the picture, and its flat lid, hidden in the house, is in no source.
"""
import argparse
import io
import json
import math
import os
import sys

import numpy as np
from PIL import Image
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components
from scipy.spatial import cKDTree

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from scale_houses import OUT, ROOT, read_glb  # noqa: E402

SPECS = os.path.join(ROOT, "tools", "art_kit", "blender", "cc_art_check", "specs.json")

MATERIALS_MAX = 5        # the windows' one included: a material is a draw call
VERTS_PER_TRI = 2.0
TEXELS_MIN = 24.0        # texels a metre
SLIVER_DEG = 6.0
SLIVER_SHARE = 0.03
MOVED_P95 = 0.003        # shares of the source's diagonal
MOVED_MAX = 0.02

FLOOR_M = -0.05          # a face that reaches lower is underground
FOOTING_TOP_M = 1.0      # a piece that comes from underground and rises no higher is the footing
WELD_M = 1e-3            # the export doubles a vertex on a seam: closer than this is one place
SAMPLES = 20000          # points measured each way for the distance moved
CLOUD = 300000           # points that stand for the surface they are measured to
NEAREST = 16             # of the cloud's points whose triangles are measured exactly
SEED = 1                 # the same model gives the same numbers

DTYPE = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
ROOFS = ("hh_roof_", "hh_slate_")
GLASS = ("hh_window_", "hh_glass_")


def _array(doc, blob, acc):
    a = doc["accessors"][acc]
    v = doc["bufferViews"][a["bufferView"]]
    kind, width = np.dtype(DTYPE[a["componentType"]]), WIDTH[a["type"]]
    row = v.get("byteStride") or kind.itemsize * width
    raw = np.ndarray((a["count"], width), kind, bytes(blob),
                     v.get("byteOffset", 0) + a.get("byteOffset", 0), (row, kind.itemsize))
    return raw.astype(np.int64 if kind.kind == "u" else np.float64)


def _image_size(doc, blob, material):
    """(width, height) of the material's colour picture, None without one."""
    tex = material.get("pbrMetallicRoughness", {}).get("baseColorTexture")
    if tex is None:
        return None
    v = doc["bufferViews"][doc["images"][doc["textures"][tex["index"]]["source"]]["bufferView"]]
    at = v.get("byteOffset", 0)
    return Image.open(io.BytesIO(bytes(blob[at:at + v["byteLength"]]))).size


def surfaces(path):
    """One dict per surface of the .glb: its material's name, its triangles
    `tri` (n, 3, 3) in metres, its vertex count, `texels` (n), the texels each
    triangle is given, None without a picture, and `standing` (n)."""
    doc, blob = read_glb(path)
    out = []
    for node in doc["nodes"]:
        if "mesh" not in node:
            continue
        # a generation carries a small shift on its node; a turn or a scale there is not expected
        assert not {"rotation", "scale", "matrix"} & set(node), "%s: a node is turned or scaled: apply it" % path
        for prim in doc["meshes"][node["mesh"]]["primitives"]:
            pos = _array(doc, blob, prim["attributes"]["POSITION"]) + np.array(node.get("translation", (0.0, 0.0, 0.0)))
            idx = _array(doc, blob, prim["indices"]).reshape(-1, 3)
            mat = doc["materials"][prim["material"]] if "material" in prim else {}
            size = _image_size(doc, blob, mat)
            texels = None
            if size and "TEXCOORD_0" in prim["attributes"]:
                uv = _array(doc, blob, prim["attributes"]["TEXCOORD_0"])[idx] * np.array(size)
                a, b = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
                texels = np.abs(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]) / 2
            out.append({"material": mat.get("name", ""), "tri": pos[idx], "verts": len(pos), "texels": texels})
    stands = standing(np.concatenate([s["tri"] for s in out]))
    for s, mine in zip(out, np.split(stands, np.cumsum([len(s["tri"]) for s in out])[:-1])):
        s["standing"] = mine
    return out


def areas(tri):
    return np.linalg.norm(np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0]), axis=1) / 2


def standing(tri):
    """Which triangles are the building itself: above the floor, and not of the footing."""
    _at, corner = np.unique(np.round(tri.reshape(-1, 3) / WELD_M).astype(np.int64), axis=0, return_inverse=True)
    corner = corner.reshape(-1, 3)
    n = corner.max() + 1
    ends = (np.concatenate([corner[:, 0], corner[:, 1]]), np.concatenate([corner[:, 1], corner[:, 2]]))
    _n, piece = connected_components(coo_matrix((np.ones(len(ends[0])), ends), (n, n)), directed=False)
    piece = piece[corner[:, 0]]
    low, high = np.full(piece.max() + 1, np.inf), np.full(piece.max() + 1, -np.inf)
    np.minimum.at(low, piece, tri[:, :, 1].min(axis=1))
    np.maximum.at(high, piece, tri[:, :, 1].max(axis=1))
    footing = (low < FLOOR_M) & (high < FOOTING_TOP_M)
    return (tri[:, :, 1].min(axis=1) >= FLOOR_M) & ~footing[piece]


def texels_a_metre(parts):
    """The median, by area, over what stands; None where nothing does."""
    density, weight = [], []
    for s in parts:
        a = areas(s["tri"])
        keep = s["standing"] & (a > 1e-6)
        texels = np.zeros(len(a)) if s["texels"] is None else s["texels"]
        density.append(np.sqrt(texels[keep] / a[keep]))
        weight.append(a[keep])
    if not density or not sum(len(w) for w in weight):
        return None
    density, weight = np.concatenate(density), np.concatenate(weight)
    order = np.argsort(density)
    run = np.cumsum(weight[order])
    return float(density[order][np.searchsorted(run, run[-1] / 2)])


def sliver_share(tri):
    """The share of triangles with an angle under SLIVER_DEG; one without area is a sliver."""
    least = np.full(len(tri), np.inf)
    for k in range(3):
        a, b = tri[:, (k + 1) % 3] - tri[:, k], tri[:, (k + 2) % 3] - tri[:, k]
        least = np.minimum(least, np.arctan2(np.linalg.norm(np.cross(a, b), axis=1), (a * b).sum(axis=1)))
    return float((least < math.radians(SLIVER_DEG)).mean())


def scatter(tri, count, rng):
    """`count` points spread evenly over the surface: (points, the triangle each lies on)."""
    a = areas(tri)
    of = rng.choice(len(tri), count, p=a / a.sum())
    r = rng.random((count, 2))
    r[r.sum(axis=1) > 1] = 1 - r[r.sum(axis=1) > 1]
    t = tri[of]
    return t[:, 0] + (t[:, 1] - t[:, 0]) * r[:, :1] + (t[:, 2] - t[:, 0]) * r[:, 1:], of


def to_triangle(p, tri):
    """The distance from each point p[i] to the triangle tri[i]."""
    best = np.full(len(p), np.inf)
    for k in range(3):
        a, ab = tri[:, k], tri[:, (k + 1) % 3] - tri[:, k]
        t = np.clip(((p - a) * ab).sum(axis=1) / np.maximum((ab * ab).sum(axis=1), 1e-18), 0, 1)
        best = np.minimum(best, np.linalg.norm(p - a - ab * t[:, None], axis=1))
    n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    size = np.linalg.norm(n, axis=1)
    flat = size > 1e-12
    n = n / np.maximum(size, 1e-12)[:, None]
    within = flat.copy()
    for k in range(3):
        edge = tri[:, (k + 1) % 3] - tri[:, k]
        within &= (np.cross(edge, p - tri[:, k]) * n).sum(axis=1) >= 0
    plane = np.abs(((p - tri[:, 0]) * n).sum(axis=1))
    return np.where(within, plane, best)


def to_surface(points, tri, rng):
    """The distance from each point to the surface `tri`. The nearest triangle is
    looked for among those of the nearest points of a dense cloud on it, which holds
    every triangle's middle so that none is too small to be found. Where it still
    misses the nearest, the answer is a little too far, never too near."""
    cloud, of = scatter(tri, CLOUD, rng)
    cloud, of = np.concatenate([cloud, tri.mean(axis=1)]), np.concatenate([of, np.arange(len(tri))])
    _d, near = cKDTree(cloud).query(points, k=NEAREST)
    return np.min([to_triangle(points, tri[of[near[:, k]]]) for k in range(NEAREST)], axis=0)


def stand(source, model, yaw_deg):
    """The source's triangles turned, scaled to the model's footprint, centred on it, on the floor."""
    a = math.radians(yaw_deg)
    # Blender's turn about its z, which is glTF's y
    turn = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]])
    tri = source @ turn.T
    lo, hi = tri.reshape(-1, 3).min(axis=0), tri.reshape(-1, 3).max(axis=0)
    mlo, mhi = model.reshape(-1, 3).min(axis=0), model.reshape(-1, 3).max(axis=0)
    k = max(mhi[0] - mlo[0], mhi[2] - mlo[2]) / max(hi[0] - lo[0], hi[2] - lo[2])
    foot = np.array([(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2])
    at = np.array([(mlo[0] + mhi[0]) / 2, 0.0, (mlo[2] + mhi[2]) / 2])
    return (tri - foot) * k + at


def moved(model, stands, source):
    """(p95, max) of the distance between the two surfaces, the worse way of the
    two, as shares of the source's diagonal. `stands`: the model's triangles that
    have a counterpart in the source."""
    rng = np.random.default_rng(SEED)
    pts = source.reshape(-1, 3)
    diagonal = np.linalg.norm(pts.max(axis=0) - pts.min(axis=0))
    ways = [to_surface(scatter(a, SAMPLES, rng)[0], b, rng) for a, b in
            ((model[stands], source), (source, model))]
    return (max(float(np.percentile(w, 95)) for w in ways) / diagonal,
            max(float(w.max()) for w in ways) / diagonal)


def check(path, ceiling, source=None, yaw_deg=0.0):
    """[(what, a must, passed, the figures)] of the model at `path`."""
    parts = surfaces(path)
    tri = np.concatenate([s["tri"] for s in parts])
    roofs = [s for s in parts if s["material"].startswith(ROOFS)]
    walls = [s for s in parts if not s["material"].startswith(ROOFS + GLASS)]
    out = [("triangles", True, len(tri) <= ceiling, "%d triangles, at most %d" % (len(tri), ceiling)),
           ("materials", True, len(parts) <= MATERIALS_MAX, "%d materials, at most %d" % (len(parts), MATERIALS_MAX))]
    ratio = sum(s["verts"] for s in parts) / len(tri)
    out.append(("vertices", False, ratio <= VERTS_PER_TRI, "%.2f vertices a triangle, at most %.1f" % (ratio, VERTS_PER_TRI)))
    for name, some in (("wall", walls), ("roof", roofs)):
        d = texels_a_metre(some)
        if d is not None:
            out.append(("texels", True, d >= TEXELS_MIN, "%s %.1f texels a metre, at least %.0f" % (name, d, TEXELS_MIN)))
    share = sliver_share(tri)
    out.append(("slivers", True, share <= SLIVER_SHARE, "%.1f%% slivers, at most %.0f%%" % (100 * share, 100 * SLIVER_SHARE)))
    if source is not None:
        high = np.concatenate([s["tri"] for s in surfaces(source)])
        stands = np.concatenate([s["standing"] for s in parts])
        p95, most = moved(tri, stands, stand(high, tri[stands], yaw_deg))
        out.append(("moved", True, p95 <= MOVED_P95, "95%% of the surface moved %.2f%% or less, at most %.1f%%" % (100 * p95, 100 * MOVED_P95)))
        out.append(("moved", True, most <= MOVED_MAX, "the most it moved is %.2f%%, at most %.0f%%" % (100 * most, 100 * MOVED_MAX)))
    return out


def main():
    ap = argparse.ArgumentParser(description="Measure building models for the acceptance standard.")
    ap.add_argument("types", nargs="*", help="house types; every built one by default")
    ap.add_argument("--glb", help="a file to measure in place of the built one (one type)")
    ap.add_argument("--source", help="the model it was reduced from, a .glb (one type)")
    ap.add_argument("--yaw", type=float, default=0.0, help="degrees that turn the source's door to the front")
    args = ap.parse_args()
    with open(SPECS, encoding="utf-8") as f:
        houses = json.load(f)["houses"]
    types = args.types or [t for t in houses if os.path.exists(os.path.join(OUT, t, t + ".glb"))]
    if (args.glb or args.source) and len(args.types) != 1:
        ap.error("--glb and --source go with exactly one type")
    unknown = [t for t in types if t not in houses]
    if unknown:
        ap.error("not in specs.json: %s (a new type: add its row and run extract_specs.py)" % ", ".join(unknown))
    missed = 0
    for t in types:
        rows = check(args.glb or os.path.join(OUT, t, t + ".glb"), houses[t]["tris"], args.source, args.yaw)
        bad = sum(1 for _c, must, ok, _m in rows if must and not ok)
        missed += bool(bad)
        print("%s: %s" % (t, "%d missed" % bad if bad else "passes"))
        for cond, must, ok, what in rows:
            print("  %-4s %-9s  %s" % ("ok" if ok else "MISS" if must else "low", cond, what))
    print("%d of %d models miss a must" % (missed, len(types)))
    return 1 if missed else 0


if __name__ == "__main__":
    sys.exit(main())
