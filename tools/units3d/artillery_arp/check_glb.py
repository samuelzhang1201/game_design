"""Check the INSTALLED gun crew against its source: the GLB imported back beside the rigs it was made from.

  Blender -b -y SOURCE.blend --python tools/units3d/artillery_arp/check_glb.py -- GLB [OUT.json]

Per clip: the name is there with the source's length; every game bone, every 6th frame, stands where the source's bone
stands (the export turns the piece half round: Blender -Y becomes the game's -Z); the skinned mesh never goes under the
ground further than the source does; a loop's last frame is its first. Prints CHECK_GLB and exits 1 on a failure.
"""
import importlib.util
import json
import sys
from pathlib import Path

import bpy
from mathutils import Matrix

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("artillery_game_export", HERE / "game_export.py")
ex = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ex)

TOL_BONE_M = 0.002
TOL_GROUND_M = 0.004
TOL_LOOP_M = 0.0005


def main(glb, out=None):
    before = set(bpy.data.objects)
    acts0 = set(bpy.data.actions)
    bpy.ops.import_scene.gltf(filepath=glb)
    new = [o for o in bpy.data.objects if o not in before]
    rig = next(o for o in new if o.type == "ARMATURE")
    mesh = next(o for o in new if o.type == "MESH")
    acts = {a.name.split(".")[0]: a for a in bpy.data.actions if a not in acts0}
    order, par, src = ex._bones()
    turn = Matrix.Rotation(3.141592653589793, 4, "Z")
    rep = {"bones": len(rig.data.bones), "tris": sum(len(p.vertices) - 2 for p in mesh.data.polygons), "clips": {}}
    fails = []
    missing = [n for n in order if n not in rig.data.bones]
    if missing:
        fails.append("bones missing: %s" % missing)
    linstock, _ = ex._linstock({})        # the source's linstock without the rammer, still on cannon_rig (DEATH lays it on the ground)
    scn = bpy.context.scene
    for clip in ex.GAME:
        if clip not in acts:
            fails.append("clip missing: " + clip)
            continue
        f0, f1 = ex.use(clip)
        a = acts[clip]
        rig.animation_data_create()
        rig.animation_data.action = a
        if a.slots:
            rig.animation_data.action_slot = a.slots[0]
        n = int(round(a.frame_range[1] - a.frame_range[0]))
        worst, where, low_src, low_glb = 0.0, None, 0.0, 0.0
        for f in sorted(set(list(range(f0, f1 + 1, 6)) + [f1])):
            scn.frame_set(f); scn.frame_set(f)
            want = {b: turn @ m for b, m in ex._pose(order, src).items()}
            dg = bpy.context.evaluated_depsgraph_get()
            low_src = min(low_src, min(min((o.matrix_world @ v.co).z for v in o.evaluated_get(dg).data.vertices)
                                       for o in (bpy.data.objects[ex.GUNNER], bpy.data.objects[ex.CANNON], linstock)))
            scn.frame_set(f - f0 + int(a.frame_range[0])); scn.frame_set(f - f0 + int(a.frame_range[0]))
            dg = bpy.context.evaluated_depsgraph_get()
            for b in order:
                if b not in rig.data.bones:
                    continue
                d = ((rig.matrix_world @ rig.pose.bones[b].matrix).translation - want[b].translation).length
                if d > worst:
                    worst, where = d, (b, f)
            me = mesh.evaluated_get(dg).data
            low_glb = min(low_glb, min((mesh.matrix_world @ v.co).z for v in me.vertices))
            scn.frame_set(f)
        info = {"frames": n + 1, "source_frames": f1 - f0 + 1, "bone_error_m": round(worst, 5), "at": where,
                "lowest_source_m": round(low_src, 4), "lowest_glb_m": round(low_glb, 4)}
        if n != f1 - f0:
            fails.append("%s: %d frames, the source has %d" % (clip, n + 1, f1 - f0 + 1))
        if worst > TOL_BONE_M:
            fails.append("%s: bone %s is %.1f mm from the source at frame %d" % (clip, where[0], worst * 1000, where[1]))
        if low_glb < low_src - TOL_GROUND_M:
            fails.append("%s: the mesh goes %.1f mm under the ground (the source %.1f)" % (clip, -low_glb * 1000, -low_src * 1000))
        if clip in ex.LOOPS:
            pos = []
            for f in (int(a.frame_range[0]), int(a.frame_range[1])):
                scn.frame_set(f); scn.frame_set(f)
                pos.append([(rig.matrix_world @ pb.matrix).translation.copy() for pb in rig.pose.bones])
            seam = max((p - q).length for p, q in zip(*pos))
            info["loop_seam_m"] = round(seam, 6)
            if seam > TOL_LOOP_M:
                fails.append("%s: the loop's last frame is %.2f mm from its first" % (clip, seam * 1000))
        rep["clips"][clip] = info
    rep["fails"] = fails
    text = json.dumps(rep, indent=1, default=str)
    if out:
        Path(out).write_text(text)
    print("CHECK_GLB", text)
    return fails


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    sys.exit(1 if main(*argv[:2]) else 0)
