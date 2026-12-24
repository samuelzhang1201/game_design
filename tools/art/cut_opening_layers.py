#!/usr/bin/env python3
"""Cut one still of the opening into the layers a layered shot draws (OpeningLayerShot).

    python3 tools/art/cut_opening_layers.py tools/art/opening_cuts/throne.json \
        <the still> assets/2D/opening/throne [--check <folder>]

The cut file names the layers front to back, each by a rough outline in the still's own
pixels. OpenCV's GrabCut finds each layer's edge near its outline, and what a layer hides of
the ones behind it is filled by OpenCV's inpaint (Telea) from the pixels round it: nothing is
generated or painted. Out come `<name>.png` for each layer, with its mask as alpha, and
`<back>.png`, the still with every layer filled away, all `out_width` wide.

`--check` also writes, into that folder, the still with each layer tinted, to judge the
edges by eye. Needs opencv-python and numpy.
"""
import argparse
import json
import pathlib

import cv2
import numpy as np

GRABCUT_ROUNDS = 6
EDGE_IN_PX = 1        # a layer's mask is drawn in by this much, so no rim of what is behind shows
EDGE_SOFT_PX = 1.2    # and its edge is this soft
FILL_OUT_PX = 6       # what is filled behind a layer reaches this far beyond its mask
FILL_RADIUS = 5


def disc(radius):
    return cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2 * radius + 1, 2 * radius + 1))


def filled(shape, outlines):
    mask = np.zeros(shape, np.uint8)
    for outline in outlines:
        cv2.fillPoly(mask, [np.array(outline, np.int32)], 255)
    return mask


def layer_mask(still, layer):
    """The layer's mask: GrabCut within `band` of its outline, the largest piece kept."""
    shape = still.shape[:2]
    rough = filled(shape, [layer["outline"]])
    band = disc(int(layer["band"]))
    marks = np.full(shape, cv2.GC_BGD, np.uint8)
    marks[cv2.dilate(rough, band) > 0] = cv2.GC_PR_BGD
    marks[rough > 0] = cv2.GC_PR_FGD
    marks[cv2.erode(rough, band) > 0] = cv2.GC_FGD
    marks[filled(shape, layer.get("not", [])) > 0] = cv2.GC_BGD
    tight = filled(shape, layer.get("tight", []))
    ring = cv2.subtract(cv2.dilate(tight, disc(18)), cv2.dilate(tight, disc(2)))
    ring[int(layer.get("tight_above", 0)):, :] = 0
    marks[ring > 0] = cv2.GC_BGD
    marks[cv2.bitwise_or(tight, filled(shape, layer.get("sure", []))) > 0] = cv2.GC_FGD
    cv2.grabCut(still, marks, None, np.zeros((1, 65)), np.zeros((1, 65)), GRABCUT_ROUNDS, cv2.GC_INIT_WITH_MASK)
    mask = np.where((marks == cv2.GC_FGD) | (marks == cv2.GC_PR_FGD), 255, 0).astype(np.uint8)
    count, labels, stats, _ = cv2.connectedComponentsWithStats(mask)
    if count > 2:
        largest = 1 + int(np.argmax(stats[1:, cv2.CC_STAT_AREA]))
        mask = np.where(labels == largest, 255, 0).astype(np.uint8)
    return cv2.morphologyEx(mask, cv2.MORPH_CLOSE, disc(4))


def soft(mask):
    return cv2.GaussianBlur(cv2.erode(mask, disc(EDGE_IN_PX)), (0, 0), EDGE_SOFT_PX)


def cut(spec, still):
    """[(name, BGRA picture)] front to back, the back last, at the still's own size."""
    shape = still.shape[:2]
    out = []
    before = np.zeros(shape, np.uint8)   # every layer in front of the one in hand
    picture = still                       # the still with those layers filled away
    for layer in spec["layers"]:
        seen = cv2.bitwise_and(layer_mask(still, layer), cv2.bitwise_not(before))
        whole = cv2.bitwise_or(seen, cv2.bitwise_and(before, filled(shape, layer.get("behind", []))))
        out.append((layer["name"], np.dstack([picture, soft(whole)])))
        before = cv2.bitwise_or(before, seen)
        picture = cv2.inpaint(still, cv2.dilate(before, disc(FILL_OUT_PX)), FILL_RADIUS, cv2.INPAINT_TELEA)
        layer["seen"] = seen
    out.append((spec["back"], np.dstack([picture, np.full(shape, 255, np.uint8)])))
    return out


def tinted(still, spec):
    tints = [(0, 0, 255), (0, 255, 0), (255, 0, 0), (0, 255, 255), (255, 0, 255)]
    view = cv2.convertScaleAbs(still, alpha=1.5, beta=20)
    for layer, tint in zip(spec["layers"], tints):
        at = layer["seen"] > 0
        view[at] = (view[at] * 0.55 + np.array(tint) * 0.45).astype(np.uint8)
    return view


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("cut", type=pathlib.Path)
    parser.add_argument("still", type=pathlib.Path)
    parser.add_argument("out", type=pathlib.Path)
    parser.add_argument("--check", type=pathlib.Path)
    args = parser.parse_args()
    spec = json.loads(args.cut.read_text())
    still = cv2.imread(str(args.still))
    if still is None or [still.shape[1], still.shape[0]] != spec["size"]:
        raise SystemExit("%s is not the %dx%d still this cut was drawn on" % (args.still, *spec["size"]))
    width = int(spec["out_width"])
    size = (width, round(width * still.shape[0] / still.shape[1]))
    args.out.mkdir(parents=True, exist_ok=True)
    for name, picture in cut(spec, still):
        cv2.imwrite(str(args.out / (name + ".png")), cv2.resize(picture, size, interpolation=cv2.INTER_AREA))
        print("%s.png %dx%d" % (name, *size))
    if args.check:
        args.check.mkdir(parents=True, exist_ok=True)
        cv2.imwrite(str(args.check / (args.cut.stem + "_cut.jpg")), tinted(still, spec))


if __name__ == "__main__":
    main()
