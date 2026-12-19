#!/usr/bin/env python3
"""Keep an event picture's framing through a Qwen-Edit repaint.

The edit model zooms into its input by 3-7% and so crops the picture's edges.
`pad` shrinks the render into a frame with a soft margin, so the zoom eats
only the margin; after the repaint, `fit` aligns the repaint to the padded
input (SIFT matches, a RANSAC similarity), cuts the original area back out,
keeping only what the repaint really covers, and writes it at 1536x640.

    python3 assets/imagegen/event_repaint.py pad  render.png  padded.png
    python3 assets/imagegen/event_repaint.py fit  padded.png  repaint.png  final.png
    python3 assets/imagegen/event_repaint.py selftest
"""
import sys

import cv2
import numpy as np

OUT_W, OUT_H = 1536, 640        # the C-EVENT canvas
PAD_W, PAD_H = 1584, 656        # the padded frame the edit runs at
IN_W, IN_H = 1488, 616          # the render inside it
X0, Y0 = (PAD_W - IN_W) // 2, (PAD_H - IN_H) // 2


def pad(image: np.ndarray) -> np.ndarray:
    im = cv2.resize(image, (IN_W, IN_H), interpolation=cv2.INTER_AREA)
    big = cv2.copyMakeBorder(im, Y0, PAD_H - IN_H - Y0, X0, PAD_W - IN_W - X0, cv2.BORDER_REPLICATE)
    soft = cv2.GaussianBlur(big, (0, 0), 18)
    mask = np.zeros((PAD_H, PAD_W), np.float32)
    mask[Y0:Y0 + IN_H, X0:X0 + IN_W] = 1
    mask = cv2.GaussianBlur(mask, (0, 0), 3)[..., None]
    return (big * mask + soft * (1 - mask)).astype(np.uint8)


def align(padded: np.ndarray, repaint: np.ndarray) -> np.ndarray:
    """The 2x3 similarity that maps the repaint onto the padded input."""
    sift = cv2.SIFT_create(6000)
    ka, da = sift.detectAndCompute(cv2.cvtColor(padded, cv2.COLOR_BGR2GRAY), None)
    kb, db = sift.detectAndCompute(cv2.cvtColor(repaint, cv2.COLOR_BGR2GRAY), None)
    good = [m for m, n in cv2.BFMatcher().knnMatch(db, da, k=2) if m.distance < 0.7 * n.distance]
    if len(good) < 30:
        sys.exit("too few matches (%d): the repaint moved too far from its input" % len(good))
    src = np.float32([kb[m.queryIdx].pt for m in good])
    dst = np.float32([ka[m.trainIdx].pt for m in good])
    M, inliers = cv2.estimateAffinePartial2D(src, dst, method=cv2.RANSAC, ransacReprojThreshold=4)
    print("matches %d inliers %d scale %.4f" % (len(good), int(inliers.sum()), np.hypot(M[0, 0], M[1, 0])))
    return M


def fit(padded: np.ndarray, repaint: np.ndarray) -> np.ndarray:
    M = align(padded, repaint)
    h, w = repaint.shape[:2]
    corners = cv2.transform(np.float32([[[0, 0], [w, h]]]), M)[0]
    # The original area, shrunk to what the repaint covers, at the canvas's aspect.
    x0, y0 = max(X0, corners[0][0] + 2), max(Y0, corners[0][1] + 2)
    x1, y1 = min(X0 + IN_W, corners[1][0] - 2), min(Y0 + IN_H, corners[1][1] - 2)
    aspect = OUT_W / OUT_H
    if (x1 - x0) / (y1 - y0) > aspect:
        cx, cw = (x0 + x1) / 2, (y1 - y0) * aspect
        x0, x1 = cx - cw / 2, cx + cw / 2
    else:
        cy, ch = (y0 + y1) / 2, (x1 - x0) / aspect
        y0, y1 = cy - ch / 2, cy + ch / 2
    warped = cv2.warpAffine(repaint, M, (PAD_W, PAD_H), flags=cv2.INTER_LANCZOS4)
    cut = warped[int(round(y0)):int(round(y1)), int(round(x0)):int(round(x1))]
    return cv2.resize(cut, (OUT_W, OUT_H), interpolation=cv2.INTER_AREA)


def selftest() -> None:
    """A repaint faked as a 5% zoom of the padded input must fit back with no black border."""
    rng = np.random.default_rng(1)
    noise = cv2.resize(rng.integers(0, 255, (80, 192, 3), dtype=np.uint8), (OUT_W, OUT_H))
    image = cv2.GaussianBlur(noise, (0, 0), 1.5)
    padded = pad(image)
    zoom = cv2.getRotationMatrix2D((PAD_W / 2, PAD_H / 2), 0, 1.05)
    repaint = cv2.warpAffine(padded, zoom, (PAD_W, PAD_H))
    out = fit(padded, repaint)
    assert out.shape == (OUT_H, OUT_W, 3)
    assert out[:3].min(axis=2).mean() > 5 and out[-3:].min(axis=2).mean() > 5, "black border left"
    print("selftest ok")


def main() -> None:
    args = sys.argv[1:]
    if args[:1] == ["pad"] and len(args) == 3:
        cv2.imwrite(args[2], pad(cv2.imread(args[1])))
    elif args[:1] == ["fit"] and len(args) == 4:
        cv2.imwrite(args[3], fit(cv2.imread(args[1]), cv2.imread(args[2])))
    elif args == ["selftest"]:
        selftest()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
