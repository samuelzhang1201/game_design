# Tripo inbox

The staging folder for every 3D model generated in Tripo, waiting to be processed in Blender. Everything here but this README is git-ignored (`assets/3D/**/model_wip/**`), and the `.gdignore` one level up keeps Godot from importing the GLBs.

## Layout

```
tripo_inbox/<category>/<object>/
    REF_<picked reference>.png      the picture to upload to Tripo (copied from `assets/3D/model_wip/comfy-out/`)
    <object>_tripo[_vN].glb         what is exported from Tripo
```

`<category>/<object>` is the same pair as the object's home, `assets/3D/<category>/<object>/` (e.g. `buildings/wall_gate`, `ships/cog`). A folder for a new object is made when its reference is picked.

## Generating the model

A batch goes through the Tripo canvas and is filed here by `tools/art_pipeline/` (its README); the steps below are the single-model route by hand.

1. Upload the folder's `REF_*.png` to Tripo — on the PAID plan only (only paid generations are commercially ours, Tripo terms §5.2.2) — and set the model private.
2. Export a textured GLB and drop it into the same folder, named `<object>_tripo.glb` (`_v2`, `_v3` … for more tries). Any name works; the folder says what it is.

## Processing

in the open Blender (via the MCP), with the pipeline for the kind of object — buildings `tools/map3d/tripo_houses/`, units the arm's folder in `tools/units3d/` (its README lists them). The GLB stays here as the source; everything Blender makes from it (saves, test exports, review shots) goes to `assets/3D/model_wip/blender_output/<category>/<object>/`, and only the finished game files move to `assets/3D/<category>/<object>/` (the work folders: `CLAUDE.md`, Layout).
