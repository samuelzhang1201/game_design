"""Where do two machines' bakes of the 3D map part (issue #1220)? A tool for that one comparison.

Runs tools/map3d/bake_world.py unchanged and, after every statement of its main() (and of the
functions named with --inside), writes one line for each array, list or table that statement
touched: its shape, a hash of its bytes, a hash of it rounded to a millimetre, and a few of its
values. It bakes into a temporary folder: nothing in the repository changes.

    python bake_digest.py run OUT.jsonl [--inside settle,sow_patchwork] [--keep LINE:NAME:FILE.npy]
    python bake_digest.py compare A.jsonl B.jsonl
"""
import ast
import hashlib
import json
import os
import shutil
import sys
import tempfile
import types

import numpy as np

ROOT = os.getcwd()


def values(x, out, seen, depth=0):
    """Everything in `x` as a flat list of numbers and words."""
    if isinstance(x, np.ndarray):
        out.append(("a", x))
    elif isinstance(x, (bool, int, str, bytes, type(None), np.bool_, np.integer)):
        out.append(("w", repr(x)))
    elif isinstance(x, (float, np.floating)):
        out.append(("f", float(x)))
    elif depth > 12 or id(x) in seen:
        out.append(("w", "~"))
    elif isinstance(x, dict):
        for k, v in x.items():
            values(k, out, seen | {id(x)}, depth + 1)
            values(v, out, seen | {id(x)}, depth + 1)
    elif isinstance(x, (list, tuple)):
        for v in x:
            values(v, out, seen | {id(x)}, depth + 1)
    elif isinstance(x, (set, frozenset)):
        for v in sorted(x, key=repr):
            values(v, out, seen | {id(x)}, depth + 1)
    elif hasattr(x, "__dict__") and not isinstance(x, (type, types.ModuleType)) and not callable(x):
        values(vars(x), out, seen | {id(x)}, depth + 1)
    else:
        out.append(("w", type(x).__name__))


def digest(x):
    flat = []
    values(x, flat, frozenset())
    raw, mm, few, floats = hashlib.blake2b(digest_size=8), hashlib.blake2b(digest_size=8), [], []

    def flush():
        if floats:
            take(np.array(floats, dtype=np.float64))
            floats.clear()

    def take(a):
        a = np.ascontiguousarray(a)
        raw.update(a.tobytes())
        if a.dtype.kind == "f":
            r = np.round(a.astype(np.float64) * 1000.0)
            mm.update((r + 0.0).tobytes())  # no minus nought
            if len(few) < 24 and a.size:
                few.extend(float(v) for v in a.ravel()[:: max(a.size // 12, 1)][:12])
        else:
            mm.update(a.tobytes())

    for kind, v in flat:
        if kind == "f":
            floats.append(v)
            continue
        flush()
        if kind == "a":
            if v.dtype == object:
                raw.update(repr(v.tolist()).encode())
            else:
                take(v)
        else:
            raw.update(v.encode())
            mm.update(v.encode())
    flush()
    shape = list(x.shape) + [str(x.dtype)] if isinstance(x, np.ndarray) else [len(x), type(x).__name__]
    return {"shape": shape, "raw": raw.hexdigest(), "mm": mm.hexdigest(), "few": few}


BLOCKS = (ast.For, ast.While, ast.If, ast.With, ast.Try)


def statements(path, inside):
    """line -> (function, last line, names) of each simple statement of the functions named."""
    out = {}
    for node in ast.walk(ast.parse(open(path).read())):
        if isinstance(node, ast.FunctionDef) and node.name in inside:
            for s in ast.walk(node):
                if isinstance(s, ast.stmt) and not isinstance(s, BLOCKS + (ast.FunctionDef,)):
                    names = sorted({n.id for n in ast.walk(s) if isinstance(n, ast.Name)})
                    for line in range(s.lineno, s.end_lineno + 1):
                        out.setdefault(line, (s.lineno, names))
    return out


def run(out_path, inside, keep):
    sys.path.insert(0, os.path.join(ROOT, "tools", "map3d"))
    sys.path.insert(0, os.path.join(ROOT, "tools"))
    import bake_world as bw
    tmp = tempfile.mkdtemp(prefix="bake_digest_")
    real = bw.map3d_dir(bw.default_pack())
    shutil.copytree(os.path.join(real, "bake"), os.path.join(tmp, "bake"))
    bw.map3d_dir = lambda _map: tmp
    bw.bake_inputs.stamp = lambda *_: None  # the repository's record stays as it is
    lines = statements(bw.__file__, set(inside) | {"main"})
    out = open(out_path, "w")
    count = {}
    before = {}  # frame id -> the statement running in it

    def after(frame, was):
        start, names = was
        n = count[start] = count.get(start, 0) + 1
        if n > 3:  # in a loop: the first rounds only
            return
        for name in names:
            x = frame.f_locals.get(name)
            if isinstance(x, (np.ndarray, list, dict, tuple, set)):
                row = {"at": f"{frame.f_code.co_name}:{start}", "round": n, "name": name} | digest(x)
                out.write(json.dumps(row) + "\n")
                out.flush()
                if n == 1 and (str(start), name) in keep and isinstance(x, np.ndarray):
                    np.save(keep[(str(start), name)], x)

    def trace(frame, event, _arg):
        if event == "call":
            if frame.f_code.co_filename == bw.__file__ and frame.f_code.co_name in inside:
                return trace
            return None
        was = before.get(id(frame))
        now = lines.get(frame.f_lineno) if event == "line" else None
        if was and (now is None or now[0] != was[0]):
            after(frame, was)
        if event == "return":
            before.pop(id(frame), None)
        else:
            before[id(frame)] = now
        return trace

    inside = set(inside) | {"main"}
    sys.settrace(trace)
    try:
        bw.main([])
    finally:
        sys.settrace(None)
    for name in sorted(os.listdir(os.path.join(tmp, "bake"))):
        data = open(os.path.join(tmp, "bake", name), "rb").read()
        row = {"at": "file", "round": 1, "name": name, "shape": [len(data)],
               "raw": hashlib.blake2b(data, digest_size=8).hexdigest(), "mm": "", "few": []}
        out.write(json.dumps(row) + "\n")
    print("baked into", tmp)


def compare(a_path, b_path):
    a, b = ({(r["at"], r["round"], r["name"]): r for r in map(json.loads, open(p))} for p in (a_path, b_path))
    parted = 0
    for key, x in a.items():
        y = b.get(key)
        if y is None or x["raw"] == y["raw"]:
            continue
        parted += 1
        if parted <= 40:
            apart = max((abs(p - q) for p, q in zip(x["few"], y["few"])), default=0.0)
            print(*key, x["shape"], y["shape"], "last digits only" if x["mm"] == y["mm"] else "MORE THAN A MILLIMETRE",
                  f"(a few values: {apart:.3g} apart)")
    print(f"{parted} of {len(a)} lines differ; {len(set(a) ^ set(b))} are in one file only")


if __name__ == "__main__":
    if sys.argv[1] == "compare":
        compare(*sys.argv[2:4])
    else:
        inside, keep = [], {}
        for i, arg in enumerate(sys.argv):
            if arg == "--inside":
                inside = sys.argv[i + 1].split(",")
            if arg == "--keep":
                line, name, path = sys.argv[i + 1].split(":", 2)
                keep[(line, name)] = path
        run(sys.argv[2], inside, keep)
