"""Render the settlement buildings' photoreal REFERENCE images on ComfyUI (each
model on its machine: the Windows desktop for zimage / qwen2512desk4, the Mac for
qwen2512fast) from assets/imagegen/house_ref_prompts.csv, one picture per type per
model, into assets/3D/model_wip/comfy-out/buildings/<type>/<type>_ref_<model>.png
(a type whose folder already has a references/ folder keeps using it).

  python3 tools/map3d/gen_house_refs.py [--set houses|ships] [--model zimage,qwen2512desk4] [--only a,b] [--seed N] [--variants N] [--tag T] [--force] [--front]

The models are Z-Image Turbo and Qwen-Image-2512 (both side by side to
pick from), filled from
assets/imagegen/generate.py's MODEL_PRESETS and templates with the SAME prompt
every model gets. Z-Image has no negative path, so NEGATIVE reaches Qwen
only (with a row's own `negative` column added). Every job is queued first and
collected after; it waits its turn in ComfyUI's one shared queue unless
--front puts it ahead (the last model listed is queued first, so with
--front the first model listed runs first). --variants N renders N seeds
(seed, seed+1, ...) as <type>_ref_<model>_v1.png .. _vN.png beside the one
picture. --tag T names them <type>_ref_<model>_T[_vN].png, so a re-render
with a changed prompt keeps the pictures already picked from. --set ships
renders the harbours' SHIPS from
assets/imagegen/ship_ref_prompts.csv into assets/3D/model_wip/comfy-out/ships/<type>/,
worded as a ship, not a building. A row whose `frame` cell is `plot` (a garden,
a green) is worded as a piece of ground with what grows on it, not as a building.

A file already there is kept unless --force. The pictures are what the
Tripo generations (tools/map3d/tripo_houses/, tripo_harbour/) are made from.
ComfyUI stops at the image: no 3D is generated here.
"""

import csv
import importlib.util
import json
import os
import sys
import time
import urllib.request
from pathlib import Path
import uuid

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PROMPTS = os.path.join(ROOT, "assets", "imagegen", "house_ref_prompts.csv")
BUILDINGS = os.path.join(ROOT, "assets", "3D", "buildings")

# The workflow, word for word around the subject.
PROMPT = ("a single {subject}, one building only, {features}, isolated on a "
          "plain pure white background, centered, three-quarter front view, "
          "slightly elevated camera, game asset concept art, clean crisp "
          "silhouette, soft even studio lighting, no ground plane, no cast "
          "shadow, no people, no text")
NEGATIVE = ("landscape, terrain, grass, trees, sky, multiple buildings, "
            "village, map, top-down, text, watermark, signature, cropped, "
            "out of frame, blurry, clutter, flags, banners, cartoon, toy")
# A row's `frame` cell: a plot is ground with plants, which the building's words forbid.
PLOT_PROMPT = ("a single {subject}, one plot only, {features}, the plot alone as "
               "a neat square piece of ground cut off clean at its edges, isolated "
               "on a plain pure white background, centered, three-quarter view, "
               "raised camera, game asset concept art, clean crisp silhouette, "
               "soft even studio lighting, no cast shadow, no people, no houses, "
               "no text")
PLOT_NEGATIVE = ("landscape, horizon, sky, houses, buildings, village, street, map, "
                 "top-down, text, watermark, signature, cropped, out of frame, "
                 "blurry, flags, banners, cartoon, toy")
FRAMES = {"plot": (PLOT_PROMPT, PLOT_NEGATIVE)}
SHIP_PROMPTS = os.path.join(ROOT, "assets", "imagegen", "ship_ref_prompts.csv")
SHIP_PROMPT = ("a single {subject}, one ship only, {features}, the whole hull "
               "out of the water, isolated on a plain pure white background, "
               "centered, three-quarter side view, slightly elevated camera, "
               "game asset concept art, clean crisp silhouette, soft even "
               "studio lighting, no water, no sea, no ground plane, no cast "
               "shadow, no people, no text")
SETS = {"houses": (PROMPTS, BUILDINGS, PROMPT),
        "ships": (SHIP_PROMPTS, os.path.join(ROOT, "assets", "3D", "ships"), SHIP_PROMPT)}
SEED = 20260923
MODELS = ["zimage", "qwen2512desk4"]  # both on the desktop; qwen2512fast = the Mac fallback
IMAGEGEN_DIR = os.path.join(ROOT, "assets", "imagegen")


def _generate_module():
    spec = importlib.util.spec_from_file_location("imagegen_generate", os.path.join(IMAGEGEN_DIR, "generate.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def rows(only, path=PROMPTS):
    with open(path, newline="") as f:
        out = [r for r in csv.DictReader(f)]
    return [r for r in out if not only or r["type"] in only]


def post(host, path, data):
    req = urllib.request.Request(host + path, data=json.dumps(data).encode(),
                                 headers={"Content-Type": "application/json"})
    body = urllib.request.urlopen(req).read()
    return json.loads(body) if body.strip() else {}


def image_graph(gen, model, row, seed, prompt=PROMPT):
    preset = gen.MODEL_PRESETS[model]
    frame = row.get("frame") or ""
    if frame and frame not in FRAMES:
        sys.exit("%s: no such frame: %s" % (row["type"], frame))
    prompt, negative = FRAMES.get(frame, (prompt, NEGATIVE))
    with open(os.path.join(IMAGEGEN_DIR, preset["template"])) as f:
        template = json.load(f)
    values = {"unet": preset["unet"], "steps": preset["steps"], "cfg": preset["cfg"],
              "guidance": preset["guidance"], "width": 1024, "height": 1024, "seed": seed,
              "prompt": prompt.format(subject=row["subject"], features=row["features"]),
              "negative": ", ".join(x for x in (negative, row.get("negative", "")) if x), "prefix": "house_ref/%s_%s" % (row["type"], model)}
    for key in ("lora_strength", "lora"):
        if key in preset:
            values[key] = preset[key]
    return gen.make_graph(template, values)


def main():
    args = sys.argv[1:]
    only = set(args[args.index("--only") + 1].split(",")) if "--only" in args else set()
    seed = int(args[args.index("--seed") + 1]) if "--seed" in args else SEED
    models = args[args.index("--model") + 1].split(",") if "--model" in args else MODELS
    gen = _generate_module()
    for m in models:
        if m not in gen.MODEL_PRESETS or gen.MODEL_PRESETS[m].get("edit"):
            sys.exit("not a model for the house references: %s" % m)
    variants = int(args[args.index("--variants") + 1]) if "--variants" in args else 1
    front = "--front" in args
    tag = "_" + args[args.index("--tag") + 1] if "--tag" in args else ""
    prompts, out_root, prompt = SETS[args[args.index("--set") + 1] if "--set" in args else "houses"]
    jobs = []
    for model in (list(reversed(models)) if front else models):
        host = gen.use_model_server(model)  # the desktop for a "remote" preset, else the Mac
        gen.switch_model(gen.MODEL_PRESETS[model]["unet"])  # one unload per model, never two models thrashing
        for row in rows(only, prompts):
            t = row["type"]
            wip = os.path.join(ROOT, "assets", "3D", "model_wip", "comfy-out", os.path.basename(out_root), t)
            if os.path.isdir(os.path.join(wip, "references")):  # the types made before the work folders went flat
                wip = os.path.join(wip, "references")
            os.makedirs(wip, exist_ok=True)
            for v in range(variants):
                name = "%s_ref_%s%s%s.png" % (t, model, tag, "_v%d" % (v + 1) if variants > 1 else "")
                ref = os.path.join(wip, name)
                if os.path.exists(ref) and "--force" not in args:
                    print("keep", ref)
                    continue
                pid = post(host, "/prompt", {"prompt": image_graph(gen, model, row, seed + v, prompt),
                                       "client_id": str(uuid.uuid4()), "front": front})["prompt_id"]
                jobs.append((pid, ref, model))
                print("queued", model, t, v + 1, pid, flush=True)
        gen.mark_loaded(gen.MODEL_PRESETS[model]["unet"])
    t0 = time.time()
    for pid, ref, model in jobs:
        gen.use_model_server(model)
        gen.download(gen.wait_for(pid, 4 * 3600)[0], Path(ref))  # over HTTP: the desktop's files are not on this disk
        print("%.0fs -> %s" % (time.time() - t0, ref), flush=True)
    for model in dict.fromkeys(m for _, _, m in jobs):  # unload on every machine this run used
        gen.use_model_server(model)
        gen.free_models()


if __name__ == "__main__":
    main()
