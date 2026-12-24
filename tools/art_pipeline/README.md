# From Comfy references to Tripo models

New 3D models come from a picked Comfy image, through a saved workflow in Tripo Studio's Agentic Canvas, back into the open Blender. Only the Studio subscription is used: nothing here calls a Tripo API, CLI or MCP, which Tripo bills apart from the subscription. Generate on the **paid** plan only and set each model private: paid-plan outputs are ours (Tripo terms §5.2.2), free-tier ones are Tripo's.

**Buildings are not made this way.** They are built by hand, and Tripo's model is only the picture to model from: `docs/art_team/建筑模型验收标准.md`, "怎么做".

## The line

| | step | who | result |
| --- | --- | --- | --- |
| 1 | generate the references on the desktop ComfyUI | the agent, when asked | `assets/3D/model_wip/comfy-out/<category>/<object>/references/` |
| 2 | pick the pictures; add one row per model to `tripo_jobs.csv` (`status` = `picked`) | the artist | a row |
| 3 | `python3 tools/art_pipeline/tripo_jobs.py prepare <recipe>` | the agent | `assets/3D/model_wip/tripo_batch/<recipe>_<date>/`, rows `batched` |
| 4 | in Studio: run the recipe's workflow on the batch folder, review, rename, send | the artist | models in Blender (or `~/Downloads`) |
| 5 | intake in the open Blender (below) | the agent | `assets/3D/model_wip/tripo_inbox/<category>/<object>/<object>_tripo[_vN].glb`, rows `received` |
| 6 | the kind's own pipeline: units `tools/units3d/` | the agent | `assets/3D/<category>/<object>/` |

The two review gates are step 2 (the picture) and step 4 (the model). No credit is spent before step 4, and step 4 is the artist's click. The inbox's layout: `assets/3D/model_wip/tripo_inbox/README.md`.

## The job table

`tripo_jobs.csv`, one row per model: `category` (as in `assets/3D/<category>/`, e.g. `buildings`, `units/no-rigging`), `object`, `images` (repo-relative paths, `;` between them; several are a multiview in the order front, left, back, right), `recipe`, `status` (`picked` → `batched` → `received`), `glb` (where intake filed it). `tripo_jobs.py` reads and writes it; its tests, run by hand and not in CI: `python3 tools/art_pipeline/test_tripo_jobs.py`.

A model's **name** is `<category>__<object>`, a `/` in the category written as `+` (`buildings__cottage_a`, `units+no-rigging__courier`). `prepare` names each batch file by it (`<name>.png`, or `<name>__front.png` … for a multiview) and refuses, copying nothing, when an image is missing, when a name is taken by another picked or batched row, or when the category or object holds a character a name cannot carry (a space, `__`). The name is the only key intake goes by.

## In Studio (step 4)

1. Open the recipe's saved workflow in the Agentic Canvas and load the batch folder into its image input. A workflow is a canvas project named after its recipe (`building`, `figure`), under All projects.
2. Check the credit total the canvas shows, then run.
3. Review each result in the canvas.
4. **Rename each model you keep to its batch file's name** (`buildings__cottage_a`). Studio names a model itself (`building #12`); the Bridge gives the Blender object the name Studio shows, so an unrenamed model is never filed.
5. Send To → Blender (the Tripo DCC Bridge add-on). For a recipe marked "download", download the GLB instead; it lands in `~/Downloads/<name>.glb`.

## A batch of single pictures (the 3D workbench)

The canvas's image input takes one picture: it has no batch input. A batch of single pictures runs in Studio's 3D workbench instead (3D 工作台 → 生成 → the image input's batch mode, 批量图片转3D), ten pictures a run on the Pro plan. The plan also runs ten tasks at once, so a batch of ten fills it and nothing else starts until one of them ends.

- The high-detail model (H3.5) with 4K PBR was 70 credits a model on 2026-12-23.
- Fetch each result by download: 资产 → the model → 导出 → the file name set to the model's name (`buildings__dovecote`) → GLB, 4K. It lands in `~/Downloads/<name>.glb`, about 200 MB, and intake files it. The file's name is what intake reads, so Studio's own name for the model may stay.
- The export dialog's 发送至 (the Bridge) exists only in the workbench, not on the asset page.

## Recipes

| recipe | canvas workflow | send |
| --- | --- | --- |
| `building` | single image → four views (front, right, left, back) → smart-topology mesh → smart UV → texture 2K, de-lighting on → PBR | Bridge |
| `figure` | multiview front / left / back → model → segmentation into parts (the units' `parts.glb`) | Bridge |
| `prop`, `ship` | written here when the first batch is made | |

A kind whose game file keeps Tripo's own textures unchanged (the HD palaces) is marked "download".

## Intake (step 5)

In the open Blender, through the MCP:

```python
P = "<repo>/tools/art_pipeline/tripo_intake.py"
T = {"__file__": P}; exec(open(P).read(), T); print(T["intake"]())
```

It returns `{"filed": [(name, glb, "bridge" | "download")], "unmatched": [names], "hidden": [names]}`. A scene root holding a mesh, or a `~/Downloads/<name>.glb`, whose name matches a `batched` row is filed at the next free `<object>_tripo[_vN].glb` (never overwriting) and its row marked `received`. A download wins over a Bridge object of the same name and is moved into the inbox; a Bridge object is exported as GLB from the origin and then shelved in the `Tripo_Received` collection, on a 3 m grid along +X, so received models never stack; a shelved model is never a candidate again. The table is saved after each filed model. A name that matches no batched row (Studio's own name, a typo, a model already received) is reported and left alone; a matched Bridge object with a hidden or unselectable part is reported under `hidden` (unhide it and run again). Two sends of one model before an intake arrive as `<name>` and `<name>.001` and file as two versions; to file a model again after it was received, set its row back to `batched`.

## What a Tripo model is on arrival

- One fused mesh with one UV map and one PBR material: base colour 4096, normal 2048, roughness and metallic 4096 (a single-image `building`: 52,165 triangles).
- Normalised to 1 m on its longest side, Z up, origin at the centre of the base; not real-world scale (the kind's pipeline fits it).
- The Bridge sends FBX, roughness and metallic as separate JPGs, and deletes its temp file after import; the exported GLB packs them into one metal-roughness texture. Studio's GLB download has the same geometry and is one conversion fewer.
- A high-detail (H3.5) model from the workbench is another thing: about 5 million triangles in a few thousand loose parts, base colour, roughness and metallic at 4096, and a normal map that is flat, because every joint and tile is geometry. A building is not made from it: it is built by hand with this model as the picture for size and proportion (`docs/art_team/建筑模型验收标准.md`, 「怎么做」).
