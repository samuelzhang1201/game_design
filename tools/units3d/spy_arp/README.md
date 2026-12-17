# The spy

A hooded rider on the light horse: the `spy` row of `data/screens/map3d/courier_art.csv`, drawn by the
courier layer (`Map3DLayerCouriers`).

```
Blender -b -y assets/3D/model_wip/blender_output/units/spy/spy_rig_05_ride.blend \
  --python tools/units3d/spy_arp/game_export.py -- . [OUT.json]
Godot --headless --path . --import
```

The source is a local work file; its folder's `README.md` and `scripts/` hold the decimation, the bake, the
rig and the clips. It is read only: nothing is saved into it. The export is the commander's
(`../commander_arp/game_export.py`) with no banner: the same skeleton contract, atlas layout, clip keying and
hoof lock. `game_export.py` here only names this rider's objects and clips.

| Clip | Source | Played |
| --- | --- | --- |
| `GALLOP` | `SPY_RUN`, 13 frames, hooves locked on 8 keys a frame | riding |
| `IDLE` | `SPY_IDLE`, 160 frames | paused, or not yet set out |
| `WALK` | `SPY_WALK`, 32 frames, stride 1.64 m | by nothing yet |

After a re-export, copy the printed `march.stride_m` to `stride_m` in `courier_art.csv` and to
`assets/3D/units/units3d.json`. The loops, the 240 Hz import and the uncompressed mesh are `spy.glb.import`'s; the
materials are edited in `scenes/models/units/spy.tscn`, which inherits the `.glb`, so a re-export carries over.
