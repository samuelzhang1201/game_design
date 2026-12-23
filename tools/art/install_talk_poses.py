#!/usr/bin/env python3
"""Install a character's talk-pose pictures beside their full-body art.

The talk sheet draws a speaker from `assets/2D/portraits/cast/full/<id>__<pose>.png`
(`TalkPose`, `docs/design/DATA_ARCHITECTURE.md`) and cuts every pose the same way
as today's `<id>.png`: the head at the top, the same share of the height down to
below the waist (`SpeakerDossier.figure_rect`). So each pose is installed on a
canvas framed like `<id>.png`: the same aspect, the listening head at the same
place and the same size, at the pose art's own resolution (no resampling).

Input: a work folder holding `<id>__<pose>.norm.png` for each pose, cut out
(RGBA) and already head-matched to that character's listening picture, so one
placement serves all of them. Listening is required: it sets the placement.

The head is measured the same way on both sides: its top is the first opaque
row, its width the median silhouette width 40-100 px (pose-art px) below it.
Where the silhouette is not the head (a raised hood, a broad hat), give the
face read by eye instead: `--face ID=EYE,CHIN:EYE,CHIN`, the eye line and the
chin's foot in `<id>.png` px and then in the listening picture's px. The scale
is then the face's height and the chins line up.

Needs Pillow and numpy.
Usage:  python3 tools/art/install_talk_poses.py WORK_DIR ID [ID ...] [--face ID=E,C:E,C] [--dry-run]
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image

POSES = ("listening", "speaking", "pleased", "displeased", "angry", "afraid", "scheming")
FULL_DIR = Path(__file__).resolve().parent.parent.parent / "assets/2D/portraits/cast/full"
HEAD_ROWS = (40, 100)  # pose-art px below the head's top: the head, above the shoulders


def head(alpha: np.ndarray, rows: tuple[int, int]) -> tuple[int, float, float]:
    """(top, width, centre x) of the head in an opaque-or-not mask."""
    top = int(np.where(alpha.any(1))[0][0])
    spans = []
    for y in range(top + rows[0], top + rows[1]):
        xs = np.where(alpha[y])[0]
        if len(xs):
            spans.append((xs[0], xs[-1]))
    widths = [b - a for a, b in spans]
    centres = [(a + b) / 2 for a, b in spans]
    return top, float(np.median(widths)), float(np.median(centres))


def install(work: Path, who: str, face: tuple[float, float, float, float] | None,
                dry_run: bool) -> None:
    full = Image.open(FULL_DIR / f"{who}.png").convert("RGBA")
    listening = Image.open(work / f"{who}__listening.norm.png").convert("RGBA")
    n_top, n_w, n_cx = head(np.array(listening)[..., 3] > 128, HEAD_ROWS)
    # First pass at the full art's scale guesses the ratio; the second measures
    # the same rows of the head the pose art was measured on.
    ratio = n_w / head(np.array(full)[..., 3] > 128, HEAD_ROWS)[1]
    rows = (round(HEAD_ROWS[0] / ratio), round(HEAD_ROWS[1] / ratio))
    f_top, f_w, f_cx = head(np.array(full)[..., 3] > 128, rows)
    ratio = n_w / f_w
    at_y = f_top * ratio - n_top
    if face is not None:
        f_eye, f_chin, n_eye, n_chin = face
        ratio = (n_chin - n_eye) / (f_chin - f_eye)
        at_y = f_chin * ratio - n_chin
    size = (round(full.width * ratio), round(full.height * ratio))
    at = (round(f_cx * ratio - n_cx), round(at_y))
    print(f"{who}: x{ratio:.3f} canvas {size[0]}x{size[1]} offset {at}")
    for pose in POSES:
        src = work / f"{who}__{pose}.norm.png"
        if not src.exists():
            print(f"  {pose}: none")
            continue
        art = Image.open(src).convert("RGBA")
        out = Image.new("RGBA", size, (0, 0, 0, 0))
        out.paste(art, at, art)
        dst = FULL_DIR / f"{who}__{pose}.png"
        print(f"  {pose}: {dst.name}")
        if not dry_run:
            out.save(dst, optimize=True)


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("work", type=Path)
    p.add_argument("ids", nargs="+")
    p.add_argument("--face", action="append", default=[], metavar="ID=E,C:E,C")
    p.add_argument("--dry-run", action="store_true")
    a = p.parse_args()
    faces = {}
    for f in a.face:
        who, lines = f.split("=")
        full, listening = lines.split(":")
        faces[who] = tuple(float(v) for v in full.split(",") + listening.split(","))
    for who in a.ids:
        install(a.work, who, faces.get(who), a.dry_run)


if __name__ == "__main__":
    main()
