"""File the models Tripo sent back, by name, into tripo_inbox/<category>/<object>/.

Exec'd in the open Blender through the MCP:
    P = "<repo>/tools/art_pipeline/tripo_intake.py"
    T = {"__file__": P}; exec(open(P).read(), T); print(T["intake"]())

`__file__` in the exec namespace is how the script finds `tripo_jobs` beside it.

A candidate is a scene root that is or holds a mesh (a model the DCC Bridge sent) or a `<name>.glb` in
~/Downloads whose stem is a model name. A candidate whose name matches a batched row of the job table is
filed at `tripo_jobs.next_glb_path`: a download is moved there (it is Tripo's own GLB, one conversion
fewer than the Bridge's FBX, so it wins over a Bridge object of the same name); a Bridge object is
exported as GLB from the origin, then moved into the `Tripo_Received` collection, on a 3 m grid along +X
so received models never stack; a shelved model is not a candidate again. Its row becomes received and
the table is saved at once. Any other candidate is reported and left alone, and so is a matched Bridge
object with a hidden or unselectable part (unhide it and run again).
"""
import os
import shutil
import sys
from pathlib import Path

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
sys.modules.pop("tripo_jobs", None)  # a long-lived Blender keeps modules: read the one beside this file
import tripo_jobs  # noqa: E402

RECEIVED = "Tripo_Received"
GRID = 3.0
ROW_Y = -4.0


def _bridge_roots() -> dict:
    """Mesh roots not yet shelved: a model already in `Tripo_Received` is never a new arrival."""
    shelf = bpy.data.collections.get(RECEIVED)
    roots = {}
    for obj in bpy.context.scene.objects:
        if obj.parent is None and not (shelf and obj.name in shelf.objects) \
                and any(o.type == "MESH" for o in [obj, *obj.children_recursive]):
            roots[obj.name] = obj
    return roots


def _download_names(downloads: Path) -> list:
    if not downloads.is_dir():
        return []
    return sorted(p.stem for p in downloads.glob("*.glb") if tripo_jobs.parse_name(p.stem))


def _selectable(root) -> bool:
    """A hidden or excluded part cannot be selected, and `use_selection` would export without it."""
    return all(o.visible_get() and not o.hide_select for o in [root, *root.children_recursive])


def _export(root, path: Path) -> None:
    location = root.location.copy()
    root.location = (0.0, 0.0, 0.0)
    for obj in bpy.context.view_layer.objects:
        obj.select_set(False)
    for obj in [root, *root.children_recursive]:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = root
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB", use_selection=True)
    finally:
        root.location = location


def _shelve(root) -> None:
    shelf = bpy.data.collections.get(RECEIVED)
    if shelf is None:
        shelf = bpy.data.collections.new(RECEIVED)
        bpy.context.scene.collection.children.link(shelf)
    taken = [o.location for o in bpy.context.scene.objects if o.parent is None and o is not root]
    k = 0
    while any(abs(t.x - k * GRID) < GRID / 2 and abs(t.y - ROW_Y) < GRID / 2 for t in taken):
        k += 1
    for obj in [root, *root.children_recursive]:
        for col in list(obj.users_collection):
            col.objects.unlink(obj)
        shelf.objects.link(obj)
    root.location = (k * GRID, ROW_Y, 0.0)


def intake(table: Path = tripo_jobs.TABLE, downloads: Path = tripo_jobs.DOWNLOADS,
           inbox: Path = tripo_jobs.INBOX) -> dict:
    rows = tripo_jobs.load(table)
    roots = _bridge_roots()
    names = list(dict.fromkeys([*roots, *_download_names(downloads)]))
    matched, unmatched = tripo_jobs.match(names, rows)
    filed, hidden = [], []
    for name, row in matched.items():
        path = tripo_jobs.next_glb_path(row["category"], row["object"], inbox)
        download = tripo_jobs.download_for(name, downloads)
        if download is None and not _selectable(roots[name]):
            hidden.append(name)
            continue
        if download is not None:
            path.parent.mkdir(parents=True, exist_ok=True)
            shutil.move(str(download), str(path))
            source = "download"
        else:
            _export(roots[name], path)
            source = "bridge"
        if name in roots:
            _shelve(roots[name])
        tripo_jobs.receive(row, path)
        tripo_jobs.save(rows, table)  # each filed model at once: a later failure cannot unrecord it
        filed.append((name, path.relative_to(tripo_jobs.REPO).as_posix(), source))
    return {"filed": filed, "unmatched": unmatched, "hidden": hidden}
