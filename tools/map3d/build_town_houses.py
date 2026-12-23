#!/usr/bin/env python3
"""Makes the 21 town and farm buildings of the 3D map from Tommy's models ("North Street", eight
families of two to four buildings; the archives are not in the repo).

  python3 tools/map3d/build_town_houses.py <folder with 01_Merchants ... 08_Trades> [type ...]

A source .glb stands as the map wants it: twice life size, on the middle of its plot, its front
towards +z, its footing 18 m deep. It holds the building four times, LOD0 to LOD3, and its panes.
This writes assets/3D/buildings/<type>/<type>.glb with each level split into roof and wall, which
tools/map3d/house_lods_import.gd folds into one mesh when Godot imports it; each family's two
pictures to assets/3D/buildings/town_kit/; and the types' entries in houses.json. The materials are
in town_kit/ too, the scenes in scenes/models/buildings/. Needs numpy and Pillow.
"""
import json
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "palaces"))
from build_palaces import OUT, TILE_M, write_glb  # noqa: E402
from scale_houses import read_glb  # noqa: E402

TYPES = {
    "merchant_a": ("01_Merchants", "Merchant"), "merchant_b": ("01_Merchants", "Steps"), "merchant_c": ("01_Merchants", "Stone"),
    "dwelling_a": ("02_Dwellings", "Weaver"), "dwelling_b": ("02_Dwellings", "Gabled"),
    "dwelling_c": ("02_Dwellings", "Loft"), "dwelling_d": ("02_Dwellings", "Mason"),
    "corner_a": ("03_Corners", "Corner"), "corner_b": ("03_Corners", "Oriel"),
    "longhouse_b": ("04_Longhouses", "Dormers"), "longhouse_c": ("04_Longhouses", "OldHall"),
    "farmhouse_a": ("05_Farms", "Byre"), "farmhouse_b": ("05_Farms", "HillFarm"), "farmhouse_c": ("05_Farms", "YardFarm"),
    "barn_b": ("06_Barns", "Threshing"), "barn_c": ("06_Barns", "Granary"),
    "warehouse_a": ("07_Warehouses", "Quay"), "warehouse_b": ("07_Warehouses", "Bond"),
    "bakery": ("08_Trades", "Baker"), "inn": ("08_Trades", "Inn"), "potter": ("08_Trades", "Potter"),
}
# The atlas's rectangles that are roof, in pixels of its 2048 from its foot: tiles, slates, and the two ridges.
ROOF = ((6, 6, 1018, 472), (1030, 6, 2042, 472), (1751, 904, 1840, 1030), (1953, 904, 2042, 1030))


def meshes(path):
    """Every mesh of the file by its name: position, normal, UV and red of each corner, (n, 3, 9)."""
    doc, blob = read_glb(path)

    def read(index):
        a = doc["accessors"][index]
        view = doc["bufferViews"][a["bufferView"]]
        kind = {5123: np.uint16, 5125: np.uint32, 5126: np.float32}[a["componentType"]]
        wide = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        return np.frombuffer(blob, kind, a["count"] * wide, view.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, wide)
    out = {}
    for node in doc["nodes"]:
        primitive = doc["meshes"][node["mesh"]]["primitives"][0]
        have = primitive["attributes"]
        columns = [read(have[k]) for k in ("POSITION", "NORMAL", "TEXCOORD_0")]
        columns.append(read(have["COLOR_0"])[:, :1] if "COLOR_0" in have else np.ones((len(columns[0]), 1)))
        out[node["name"]] = np.hstack(columns).astype(float)[read(primitive["indices"]).reshape(-1, 3).astype(int)]
    return out


def surface(corners, coloured=False):
    rows = corners.reshape(-1, 9)
    colour = np.ones((len(rows), 4))
    if coloured:
        colour[:, 0] = rows[:, 8]
    return {"p": rows[:, :3], "n": rows[:, 3:6], "uv": rows[:, 6:8], "c": colour}


def valley(corners):
    """The yard farmhouse's wing ends at the house's wall, below the house's own roof, and leaves its
    loft open there: its two slopes and its ridge go on until they meet that roof."""
    eave, top, x, meet = 5.82, 11.82, 5.5, 4.0
    end = corners[:, :, 2][(abs(corners[:, :, :2] - (x, top)) < 0.02).all(2)].max()
    ridge = corners[(corners[:, :, 1] > 11.6).all(1) & (abs(corners[:, :, 0] - x) < 0.3).all(1) & (np.ptp(corners[:, :, 2], 1) > 1.0)].copy()
    ridge[:, :, 2] = np.where(ridge[:, :, 2] > -5.0, meet, end)
    slopes = []
    for side in (-1.0, 1.0):
        points = [(x + side * 4.5, eave, end, 0.003, 0.997), (x, top, end, 0.003, 0.77), (x, top, meet, 0.265, 0.77)]
        slopes.append([(a, b, c, side * 0.8, 0.6, 0.0, u, v, 1.0) for a, b, c, u, v in points[::int(side)]])
    return np.concatenate([corners, ridge, np.array(slopes)])


def build(source, name, houses):
    family, model = TYPES[name]
    found = meshes(os.path.join(source, family, model + ".glb"))
    if "Goods" in found:                    # the wares on the counter, near only
        found["LOD0"] = np.concatenate([found["LOD0"], found["Goods"]])
    surfaces, tris = {}, 0
    for level in range(4):
        corners = valley(found["LOD%d" % level]) if name == "farmhouse_c" else found["LOD%d" % level]
        middle = corners[:, :, 6:8].mean(1) * 2048
        middle[:, 1] = 2048 - middle[:, 1]
        roof = np.any([(middle > box[:2]).all(1) & (middle < box[2:]).all(1) for box in ROOF], 0)
        surfaces["roof%d" % level], surfaces["wall%d" % level] = surface(corners[roof]), surface(corners[~roof])
        tris += len(corners) if level == 0 else 0
    if "Window" in found:                   # leaded glass, in metres; red is the window's own number
        panes = found["Window"]
        n = panes[:, :, 3:6]
        along = np.stack([n[..., 2], 0 * n[..., 0], -n[..., 0]], -1)
        panes[:, :, 6] = (panes[:, :, :3] * along).sum(-1) / TILE_M["glass"]
        panes[:, :, 7] = -panes[:, :, 1] / TILE_M["glass"]
        surfaces["window0"] = surface(panes, True)
        tris += len(panes)
    folder = os.path.join(OUT, name)
    os.makedirs(folder, exist_ok=True)
    write_glb(os.path.join(folder, name + ".glb"), name, surfaces)
    points = found["LOD0"][:, :, :3].reshape(-1, 3)
    size = points.max(0) - points.min(0)
    houses[name] = {"footing_m": round(-points[:, 1].min(), 3), "footprint_m": round(max(size[0], size[2]), 2),
        "height_m": round(points[:, 1].max(), 2), "source": "tools/map3d/build_town_houses.py", "tris": tris}
    print(name, houses[name])


def main():
    source, wanted = sys.argv[1], sys.argv[2:] or list(TYPES)
    manifest = os.path.join(OUT, "houses.json")
    with open(manifest) as f:
        houses = json.load(f)
    kit = os.path.join(OUT, "town_kit")
    os.makedirs(kit, exist_ok=True)
    for family in sorted({TYPES[name][0] for name in wanted}):
        for picture, end, quality in (("Albedo", "atlas", 88), ("Normal", "nrm", 80)):
            Image.open(os.path.join(source, family, picture + ".png")).convert("RGB").save(
                os.path.join(kit, "%s_%s.jpg" % (family[3:].lower(), end)), quality=quality)
    for name in wanted:
        build(source, name, houses)
    with open(manifest, "w") as f:
        f.write(json.dumps(houses, indent=1, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
