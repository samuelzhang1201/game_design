"""The Tripo job table: which picked Comfy images go to the Tripo canvas, and where each model is filed.

`tripo_jobs.csv` holds one row per model: `category, object, images, recipe, status, glb`. `images` are
repo-relative paths separated by `;` (several = multiview, in the order front, left, back, right).
`status` runs picked -> batched (`prepare` copied it into a batch folder) -> received (`receive` filed
its GLB). A model's name, `<category>__<object>` with `/` in the category written as `+`, is the name of
its batch file and the name the owner gives the model in Tripo Studio; it is the only key intake goes
by. The line and the recipes: `tools/art_pipeline/README.md`.

Run: `python3 tools/art_pipeline/tripo_jobs.py prepare <recipe>`.
"""
import csv
import datetime
import re
import shutil
import sys
from pathlib import Path

COLUMNS = ("category", "object", "images", "recipe", "status", "glb")
STATUSES = ("picked", "batched", "received")
VIEWS = ("front", "left", "back", "right")
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
TABLE = HERE / "tripo_jobs.csv"
WIP = REPO / "assets" / "3D" / "model_wip"
INBOX = WIP / "tripo_inbox"
BATCHES = WIP / "tripo_batch"
DOWNLOADS = Path.home() / "Downloads"

_CATEGORY = re.compile(r"[A-Za-z0-9_+-]+")
_OBJECT = re.compile(r"[A-Za-z0-9_-]+")
_BLENDER_SUFFIX = re.compile(r"\.\d{3}$")


def load(table: Path = TABLE) -> list:
    with open(table, newline="") as f:
        return [dict(r) for r in csv.DictReader(f)]


def save(rows: list, table: Path = TABLE) -> None:
    with open(table, "w", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=COLUMNS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def model_name(row: dict) -> str:
    return f"{row['category'].replace('/', '+')}__{row['object']}"


def parse_name(name: str):
    """(category, object) of a model name; a Blender `.NNN` duplicate suffix is ignored. None otherwise."""
    parts = _BLENDER_SUFFIX.sub("", name).split("__")
    if len(parts) != 2 or not _CATEGORY.fullmatch(parts[0]) or not _OBJECT.fullmatch(parts[1]):
        return None
    return parts[0].replace("+", "/"), parts[1]


def prepare(recipe: str, rows: list, today: str, repo: Path = REPO, batches: Path = BATCHES) -> Path:
    """Copy the picked rows of `recipe` into one batch folder named by model; mark them batched.
    Every check runs before the first copy, so a refusal leaves no folder and no changed row."""
    todo = [r for r in rows if r["recipe"] == recipe and r["status"] == "picked"]
    if not todo:
        raise ValueError(f"no picked row for recipe {recipe}")
    names = [model_name(r) for r in todo]
    taken = [model_name(r) for r in rows if r["status"] == "batched"] + names
    dupes = sorted({n for n in names if taken.count(n) > 1})
    if dupes:
        raise ValueError(f"two rows share a model name: {', '.join(dupes)}")
    bad = [n for r, n in zip(todo, names) if parse_name(n) != (r["category"], r["object"])]
    if bad:
        raise ValueError(f"not a model name intake can match: {', '.join(bad)}")
    copies = []
    for r, name in zip(todo, names):
        images = [p for p in r["images"].split(";") if p]
        if not images or len(images) > len(VIEWS):
            raise ValueError(f"{name}: {len(images)} images, expected 1 to {len(VIEWS)}")
        for i, rel in enumerate(images):
            src = repo / rel
            if not src.is_file():
                raise ValueError(f"{name}: no image at {rel}")
            stem = name if len(images) == 1 else f"{name}__{VIEWS[i]}"
            copies.append((src, f"{stem}.png"))
    folder = batches / f"{recipe}_{today}"
    folder.mkdir(parents=True, exist_ok=True)
    for src, dst in copies:
        shutil.copyfile(src, folder / dst)
    for r in todo:
        r["status"] = "batched"
    return folder


def match(names: list, rows: list):
    """Each name to its batched row, and the names that match none."""
    batched = {(r["category"], r["object"]): r for r in rows if r["status"] == "batched"}
    matched, unmatched = {}, []
    for name in names:
        row = batched.get(parse_name(name))
        if row is None:
            unmatched.append(name)
        else:
            matched[name] = row
    return matched, unmatched


def next_glb_path(category: str, obj: str, inbox: Path = INBOX) -> Path:
    """`<object>_tripo.glb`, else the first free `_vN`: a filed model is never overwritten."""
    folder = inbox / category / obj
    path, n = folder / f"{obj}_tripo.glb", 1
    while path.exists():
        n += 1
        path = folder / f"{obj}_tripo_v{n}.glb"
    return path


def download_for(name: str, downloads: Path = DOWNLOADS):
    path = downloads / f"{name}.glb"
    return path if path.is_file() else None


def receive(row: dict, glb: Path, repo: Path = REPO) -> None:
    row["status"] = "received"
    row["glb"] = Path(glb).relative_to(repo).as_posix()


def main(argv: list) -> int:
    if len(argv) != 2 or argv[0] != "prepare":
        print("usage: tripo_jobs.py prepare <recipe>", file=sys.stderr)
        return 2
    rows = load()
    folder = prepare(argv[1], rows, datetime.date.today().isoformat())
    save(rows)
    print(folder)
    for image in sorted(folder.iterdir()):
        print(f"  {image.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
