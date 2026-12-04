"""Export the king's DEATH alone (decimate.py's glTF settings), for death_transplant.py.

    Blender -b royal_death.blend --python tools/units3d/royal_install/death_export.py -- OUT.glb

royal_death.blend (git-ignored, assets/3D/model_wip/blender_output/units/royal/death_2026-12-02/) is a copy of
knight_rig_anim_20k.blend - the same 20k mesh and rig the installed royal.glb was exported from - with the action DEATH
made by r1_death.py there (owner 2026-12-02: Blender 里做 DEATH; the horse falls on its left side, the king goes down
with it and slumps over it). Only DEATH is exported: the shipped clips stay the installed ones.
"""
import sys

import bpy

out = sys.argv[sys.argv.index("--") + 1]
rig = bpy.data.objects["knight_rig"]
act = bpy.data.actions["DEATH"]
rig.animation_data.action = act
rig.animation_data.action_slot = act.slots[0]
for t in rig.animation_data.nla_tracks:
    t.mute = True
bpy.ops.export_scene.gltf(filepath=out, export_format='GLB', export_animation_mode='ACTIVE_ACTIONS',
                          export_skins=True, export_yup=True, export_apply=False)
print("WROTE", out)
