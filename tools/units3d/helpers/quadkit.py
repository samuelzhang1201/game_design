"""
quadkit — all-quad, real-scale procedural modeling helpers for Blender (3.6 → 4.x/5.x).

Load once per Blender session (a build script, or the Blender MCP `execute_blender_code` tool):

    import sys, importlib.util
    p = "<repository>/tools/units3d/helpers/quadkit.py"
    spec = importlib.util.spec_from_file_location("quadkit", p)
    qk = importlib.util.module_from_spec(spec); spec.loader.exec_module(qk)
    sys.modules["quadkit"] = qk

Later calls:  import quadkit as qk

Conventions
-----------
* 1 Blender unit = 1 metre (scene.unit_settings.scale_length = 1.0). Author every
  dimension in millimetres with qk.mm(...) so the numbers in the spec sheet map 1:1.
* Every generator returns a mesh object built only from quads. Hard edges come from
  explicit supporting loops (argument `support`), so Subdivision Surface keeps them crisp.
* The gate: qk.audit_game(obj) for a mesh the game loads, qk.audit(obj) for a subdivided
  film-quality one. Nothing is "done" until its gate passes.
"""

import math
from contextlib import contextmanager

import bmesh
import bpy
from mathutils import Matrix, Vector

MM = 0.001


def mm(v):
    """Millimetres -> metres (Blender units)."""
    return v * MM


def to_mm(v):
    return v / MM


# --------------------------------------------------------------------------- scene
def setup_scene(length_unit="MILLIMETERS", clear=False, clip_start_mm=0.1, clip_end_m=1000.0):
    """Metric, 1 BU = 1 m, display in mm. Tightens viewport clipping for small parts."""
    sc = bpy.context.scene
    us = sc.unit_settings
    us.system = "METRIC"
    us.scale_length = 1.0
    us.length_unit = length_unit
    if clear:
        ensure_object_mode()
        for o in list(bpy.data.objects):
            bpy.data.objects.remove(o, do_unlink=True)
        for m in list(bpy.data.meshes):
            if m.users == 0:
                bpy.data.meshes.remove(m)
    for scr in bpy.data.screens:
        for area in scr.areas:
            if area.type == "VIEW_3D":
                for sp in area.spaces:
                    if sp.type == "VIEW_3D":
                        sp.clip_start = clip_start_mm * MM
                        sp.clip_end = clip_end_m
    return {"blender": bpy.app.version_string, "unit": length_unit, "scale_length": us.scale_length}


def ensure_object_mode():
    obj = bpy.context.view_layer.objects.active if bpy.context.view_layer else None
    if obj is not None and obj.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")


def get_collection(name):
    coll = bpy.data.collections.get(name)
    if coll is None:
        coll = bpy.data.collections.new(name)
        bpy.context.scene.collection.children.link(coll)
    return coll


def _link_new(name, bm, collection=None, location=(0, 0, 0)):
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    obj = bpy.data.objects.new(name, me)
    (collection or bpy.context.scene.collection).objects.link(obj)
    obj.location = location
    return obj


@contextmanager
def bm_edit(obj):
    """Edit an object's mesh with bmesh in Object Mode, writing back on exit."""
    ensure_object_mode()
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    try:
        yield bm
        bm.normal_update()
        bm.to_mesh(obj.data)
        obj.data.update()
    finally:
        bm.free()


# --------------------------------------------------------------------------- quad caps
def _perimeter(k):
    """Grid boundary of a k x k patch, CCW, starting at corner (0,0). 4k entries."""
    p = [(i, 0) for i in range(k)]
    p += [(k, j) for j in range(k)]
    p += [(i, k) for i in range(k, 0, -1)]
    p += [(0, j) for j in range(k, 0, -1)]
    return p


def fill_ring_quad_grid(bm, ring, relax=30):
    """Fill a closed ring of 4k verts (ordered around the hole) with a k x k all-quad
    patch (Coons patch + Laplacian relax). Replaces triangle fans / n-gon caps.
    The 4 patch corners become valence-3 poles on the rim — intended, on a flat cap."""
    n = len(ring)
    if n % 4:
        raise ValueError(f"ring has {n} verts; quad grid fill needs a multiple of 4")
    k = n // 4
    per = _perimeter(k)
    grid = {ij: ring[t] for t, ij in enumerate(per)}
    P = {ij: v.co.copy() for ij, v in grid.items()}

    def side(fn):
        return [P[fn(t)] for t in range(k + 1)]

    B = side(lambda t: (t, 0))
    T = side(lambda t: (t, k))
    L = side(lambda t: (0, t))
    R = side(lambda t: (k, t))
    c00, c10, c01, c11 = P[(0, 0)], P[(k, 0)], P[(0, k)], P[(k, k)]
    for i in range(1, k):
        for j in range(1, k):
            u, v = i / k, j / k
            co = ((1 - v) * B[i] + v * T[i] + (1 - u) * L[j] + u * R[j]
                  - ((1 - u) * (1 - v) * c00 + u * (1 - v) * c10 + (1 - u) * v * c01 + u * v * c11))
            grid[(i, j)] = bm.verts.new(co)
    interior = [(i, j) for i in range(1, k) for j in range(1, k)]
    for _ in range(relax):
        for ij in interior:
            i, j = ij
            grid[ij].co = (grid[(i - 1, j)].co + grid[(i + 1, j)].co
                           + grid[(i, j - 1)].co + grid[(i, j + 1)].co) / 4.0
    faces = []
    for i in range(k):
        for j in range(k):
            faces.append(bm.faces.new((grid[(i, j)], grid[(i + 1, j)],
                                       grid[(i + 1, j + 1)], grid[(i, j + 1)])))
    return faces


# --------------------------------------------------------------------------- generators
def lathe(name, profile, segments=32, cap_start=False, cap_end=False, close_loop=False,
          collection=None, location=(0, 0, 0), start_angle=-0.75 * math.pi):
    """Revolve a 2D profile [(radius, z), ...] (metres) around local Z into an all-quad
    surface. The main workhorse for turned / rotational parts (bezels, knobs, pillars,
    bottles, bolts, wheel hubs, goblets, cannon barrels...).

    * Put supporting points 0.3–1 mm from every hard corner in the profile.
    * Radius must stay > 0: an axis-touching profile makes a triangle fan. Stop at a small
      radius and use cap_start / cap_end (quad-grid caps, segments % 4 == 0).
    * close_loop=True revolves a closed cross-section (ring, torus-like bezel, tyre)."""
    if any(r <= 0 for r, _ in profile):
        raise ValueError("profile radius must be > 0 everywhere; end at r>0 and use a cap")
    if (cap_start or cap_end) and segments % 4:
        raise ValueError("segments must be a multiple of 4 when capping")
    bm = bmesh.new()
    angles = [start_angle + 2 * math.pi * t / segments for t in range(segments)]
    rings = [[bm.verts.new((r * math.cos(a), r * math.sin(a), z)) for a in angles]
             for r, z in profile]
    count = len(rings) if close_loop else len(rings) - 1
    for a in range(count):
        r0, r1 = rings[a], rings[(a + 1) % len(rings)]
        for t in range(segments):
            u = (t + 1) % segments
            bm.faces.new((r0[t], r0[u], r1[u], r1[t]))
    if cap_start:
        fill_ring_quad_grid(bm, rings[0])
    if cap_end:
        fill_ring_quad_grid(bm, rings[-1])
    return _link_new(name, bm, collection, location)


def _spaced(a, b, target):
    """Evenly spaced values strictly between a and b, spacing ~target."""
    n = max(0, int(round(abs(b - a) / target)) - 1) if target > 0 else 0
    return [a + (b - a) * (i + 1) / (n + 1) for i in range(n)]


def cap_rings(r_from, r_to, z, edge_len):
    """Concentric profile points on a flat cap from r_from to r_to (exclusive of r_from)."""
    return [(r, z) for r in _spaced(r_from, r_to, edge_len)] + [(r_to, z)]


def quad_cylinder(name, radius, height, segments=32, support=None, z_base=0.0, core=0.35,
                  collection=None, location=(0, 0, 0)):
    """Solid cylinder with supporting loops on both rims. Caps are concentric quad rings
    down to core*radius, then a small quad-grid patch — so the cap has circular edge
    loops (usable for circular insets) and its 4 poles sit in the flat centre."""
    s = support if support is not None else min(radius, height) * 0.05
    edge_len = 2 * math.pi * radius / segments
    z0, z1 = z_base, z_base + height
    rc = radius * core
    bottom = [(rc, z0)] + cap_rings(rc, radius - s, z0, edge_len)
    prof = bottom + [(radius, z0), (radius, z0 + s)]
    prof += [(radius, z) for z in _spaced(z0 + s, z1 - s, edge_len)]
    prof += [(radius, z1 - s), (radius, z1)]
    prof += list(reversed([(r, z1) for r, _ in bottom]))
    return lathe(name, prof, segments, cap_start=True, cap_end=True,
                 collection=collection, location=location)


def ring_profile(r_in, r_out, z0, z1, support, chamfer=0.0):
    """Closed rectangular cross-section (for lathe(close_loop=True)) with a supporting
    point next to each of its 4 corners; optional 45° chamfer on the outer-top corner."""
    s = support
    c = chamfer
    pts = [(r_in + s, z0), (r_out - s, z0), (r_out, z0), (r_out, z0 + s)]
    if c > 0:
        pts += [(r_out, z1 - c - s), (r_out, z1 - c), (r_out - c, z1), (r_out - c - s, z1)]
    else:
        pts += [(r_out, z1 - s), (r_out, z1), (r_out - s, z1)]
    pts += [(r_in + s, z1), (r_in, z1), (r_in, z1 - s), (r_in, z0 + s), (r_in, z0)]
    return pts


def quad_box(name, size, support=None, target_edge=None, collection=None, location=(0, 0, 0)):
    """Rounded-by-subdivision box (all quads) with supporting loops on all 12 edges.
    size = (x, y, z) in metres, centred on the origin. Corners are the only poles."""
    sx, sy, sz = size
    s = support if support is not None else min(size) * 0.05
    te = target_edge or max(size) / 10

    def axis(L):
        # odd interior count => a loop exactly on the centre plane (needed for mirroring)
        h = L / 2
        n = max(1, int(round((L - 2 * s) / te)) - 1)
        if n % 2 == 0:
            n += 1
        inner = [(-h + s) + (L - 2 * s) * (i + 1) / (n + 1) for i in range(n)]
        inner[n // 2] = 0.0
        return [-h, -h + s] + inner + [h - s, h]

    xs, ys, zs = axis(sx), axis(sy), axis(sz)
    nx, ny, nz = len(xs), len(ys), len(zs)
    bm = bmesh.new()
    vmap = {}

    def V(i, j, l):
        key = (i, j, l)
        if key not in vmap:
            vmap[key] = bm.verts.new((xs[i], ys[j], zs[l]))
        return vmap[key]

    for i in (0, nx - 1):
        for j in range(ny - 1):
            for l in range(nz - 1):
                bm.faces.new((V(i, j, l), V(i, j + 1, l), V(i, j + 1, l + 1), V(i, j, l + 1)))
    for j in (0, ny - 1):
        for i in range(nx - 1):
            for l in range(nz - 1):
                bm.faces.new((V(i, j, l), V(i + 1, j, l), V(i + 1, j, l + 1), V(i, j, l + 1)))
    for l in (0, nz - 1):
        for i in range(nx - 1):
            for j in range(ny - 1):
                bm.faces.new((V(i, j, l), V(i + 1, j, l), V(i + 1, j + 1, l), V(i, j + 1, l)))
    return _link_new(name, bm, collection, location)


# --------------------------------------------------------------------------- detailing
def select_faces(bm, predicate):
    """predicate(face) -> bool. Use face.calc_center_median() and face.normal (local)."""
    bm.faces.ensure_lookup_table()
    return [f for f in bm.faces if predicate(f)]


def angle_index(face, segments, start_angle=-0.75 * math.pi):
    """Which radial segment (0..segments-1) of a lathe()-built mesh a face belongs to.
    Use for alternating selections: knurling, flutes, crenellations, gear teeth, ribs."""
    c = face.calc_center_median()
    a = (math.atan2(c.y, c.x) - start_angle) % (2 * math.pi)
    return int(a / (2 * math.pi / segments)) % segments


def panel(obj, predicate, depth, support, margin=0.0, wall_draft=0.0):
    """Recess (depth < 0) or boss (depth > 0) a quad face region with crisp, supported
    edges: [margin] -> top support -> wall (3 rings: support / body / support) -> bottom
    support. All operations are inset_region, so a quad selection stays all-quad.
    Use for panel lines, screen recesses, buttons, rivet pads, window frames, carved trim."""
    with bm_edit(obj) as bm:
        faces = select_faces(bm, predicate)
        if not faces:
            raise ValueError("panel(): predicate selected no faces")
        kw = dict(use_even_offset=True, use_boundary=True)
        if margin > 0:
            bmesh.ops.inset_region(bm, faces=faces, thickness=margin, depth=0.0, **kw)
        bmesh.ops.inset_region(bm, faces=faces, thickness=support, depth=0.0, **kw)
        sgn = 1 if depth > 0 else -1
        d = abs(depth)
        s_w = min(support, d / 3)
        steps = [s_w, d - 2 * s_w, s_w]
        for st in steps:
            bmesh.ops.inset_region(bm, faces=faces, thickness=wall_draft * st, depth=sgn * st, **kw)
        bmesh.ops.inset_region(bm, faces=faces, thickness=support, depth=0.0, **kw)
    return obj


def apply_scale(obj):
    """Bake object scale into the mesh so bevel/subsurf widths are true millimetres."""
    if tuple(obj.scale) != (1.0, 1.0, 1.0):
        obj.data.transform(Matrix.Diagonal(obj.scale).to_4x4())
        obj.scale = (1.0, 1.0, 1.0)
        obj.data.update()


# --------------------------------------------------------------------------- modifiers
def add_mirror(obj, axes=("X",), clip=True, merge=mm(0.01)):
    m = obj.modifiers.new("Mirror", "MIRROR")
    m.use_axis = [a in axes for a in "XYZ"]
    m.use_clip = clip
    m.use_mirror_merge = True
    m.merge_threshold = merge
    return m


def add_bevel(obj, width, segments=2, angle_deg=30.0, profile=0.5, limit="ANGLE"):
    """Procedural bevel BEFORE subsurf, for parts without explicit support loops.
    Even segment counts keep 3-edge corners quad-only; audit() verifies it."""
    m = obj.modifiers.new("Bevel", "BEVEL")
    m.width = width
    m.segments = segments
    m.profile = profile
    m.limit_method = limit
    if limit == "ANGLE":
        m.angle_limit = math.radians(angle_deg)
    m.use_clamp_overlap = True
    m.harden_normals = False
    return m


def add_subsurf(obj, levels=2, render_levels=2, quality=3):
    m = obj.modifiers.new("Subdivision", "SUBSURF")
    m.subdivision_type = "CATMULL_CLARK"
    m.levels = levels
    m.render_levels = render_levels
    m.quality = quality
    m.use_limit_surface = True
    m.boundary_smooth = "PRESERVE_CORNERS"
    return m


def shade_smooth_by_angle(obj, angle_deg=30.0):
    """Shade smooth + 'auto smooth' at angle_deg, version-aware.
    <=4.0: mesh.use_auto_smooth. >=4.1: 'Smooth by Angle' modifier (pinned last) via
    shade_auto_smooth; falls back to mesh.set_sharp_from_angle if the asset is missing."""
    ang = math.radians(angle_deg)
    me = obj.data
    for p in me.polygons:
        p.use_smooth = True
    if bpy.app.version < (4, 1, 0):
        me.use_auto_smooth = True
        me.auto_smooth_angle = ang
        return "use_auto_smooth"
    try:
        with bpy.context.temp_override(object=obj, active_object=obj,
                                       selected_objects=[obj], selected_editable_objects=[obj]):
            bpy.ops.object.shade_auto_smooth(use_auto_smooth=True, angle=ang)
        mods = [m for m in obj.modifiers if m.type == "NODES" and m.node_group
                and "Smooth by Angle" in m.node_group.name]
        if mods:
            try:
                mods[-1].use_pin_to_last = True
            except AttributeError:
                pass
            return "smooth_by_angle_modifier"
    except Exception:
        pass
    me.set_sharp_from_angle(angle=ang)
    return "set_sharp_from_angle"


def finish(obj, subsurf_levels=2, render_levels=2, smooth_angle=30.0, bevel=None):
    """Standard stack: [Bevel] -> Subdivision(2/2) -> Smooth by Angle(30°).
    bevel = dict(width=..., segments=2) only for parts WITHOUT explicit support loops."""
    apply_scale(obj)
    if bevel:
        add_bevel(obj, **bevel)
    add_subsurf(obj, subsurf_levels, render_levels)
    method = shade_smooth_by_angle(obj, smooth_angle)
    return method


# --------------------------------------------------------------------------- materials / org
def material(name, color=(0.8, 0.8, 0.8, 1.0), metallic=0.0, roughness=0.5):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Metallic"].default_value = metallic
        bsdf.inputs["Roughness"].default_value = roughness
    mat.diffuse_color = color
    return mat


def assign(obj, mat):
    if mat.name not in [m.name for m in obj.data.materials if m]:
        obj.data.materials.append(mat)
    return obj


def parent_all(root_name, objs, collection=None):
    root = bpy.data.objects.get(root_name)
    if root is None:
        root = bpy.data.objects.new(root_name, None)
        root.empty_display_type = "PLAIN_AXES"
        (collection or bpy.context.scene.collection).objects.link(root)
    for o in objs:
        o.parent = root
    return root


def focus_view(objs=None):
    """Select objs and frame them in every 3D viewport (no-op in background mode)."""
    objs = objs or [o for o in bpy.context.scene.objects if o.type == "MESH"]
    for o in bpy.context.view_layer.objects:
        o.select_set(o in objs)
    if objs:
        bpy.context.view_layer.objects.active = objs[0]
    done = 0
    for win in bpy.context.window_manager.windows:
        for area in win.screen.areas:
            if area.type != "VIEW_3D":
                continue
            region = next((r for r in area.regions if r.type == "WINDOW"), None)
            try:
                with bpy.context.temp_override(window=win, area=area, region=region):
                    bpy.ops.view3d.view_selected()
                done += 1
            except Exception:
                pass
    return done


# --------------------------------------------------------------------------- QA
def _topo(faces):
    tri = ngon = quad = 0
    for f in faces:
        n = len(f.verts) if hasattr(f, "verts") else f.loop_total
        if n == 3:
            tri += 1
        elif n == 4:
            quad += 1
        else:
            ngon += 1
    return tri, quad, ngon


def audit(obj, expect_mm=None, tol_mm=0.2, allow_open=False, max_poles_listed=8):
    """Topology + scale + modifier gate. Returns a JSON-able dict; result['pass'] is the verdict.

    Checks (base mesh): tris == 0, n-gons == 0, no non-manifold/wire edges, no loose or
    duplicate verts, no degenerate faces, no valence>=6 poles, scale applied.
    Checks (evaluated WITHOUT subsurf, i.e. after bevel/mirror): tris == 0, n-gons == 0.
    Checks (stack): a Subdivision modifier with viewport & render levels >= 2.
    Poles (valence 3 / 5) are REPORTED, not failed: a closed quad surface needs them
    (Euler); the rule is to keep them on flat regions, away from hard edges."""
    ensure_object_mode()
    bm = bmesh.new()
    generated = len(obj.data.polygons) == 0  # profile/edge cage driven by Screw etc.
    if generated:
        subs0 = [(m, m.show_viewport) for m in obj.modifiers if m.type == "SUBSURF"]
        for m, _ in subs0:
            m.show_viewport = False
        dg0 = bpy.context.evaluated_depsgraph_get()
        dg0.update()
        tmp = bpy.data.meshes.new_from_object(obj.evaluated_get(dg0))
        for m, s in subs0:
            m.show_viewport = s
        bm.from_mesh(tmp)
        gen_smooth = all(p.use_smooth for p in tmp.polygons) if tmp.polygons else False
        bpy.data.meshes.remove(tmp)
    else:
        bm.from_mesh(obj.data)
    tri, quad, ngon = _topo(bm.faces)
    nm = sum(1 for e in bm.edges if not e.is_manifold and not e.is_boundary)
    boundary = sum(1 for e in bm.edges if e.is_boundary)
    loose = sum(1 for v in bm.verts if not v.link_edges)
    doubles = len(bmesh.ops.find_doubles(bm, verts=bm.verts[:], dist=1e-7)["targetmap"])
    degenerate = sum(1 for f in bm.faces if f.calc_area() < 1e-14)
    n_poles, e_poles, bad_poles, pole_pos = 0, 0, 0, []
    for v in bm.verts:
        if v.is_boundary or not v.link_edges:
            continue
        val = len(v.link_edges)
        if val == 3:
            n_poles += 1
        elif val == 5:
            e_poles += 1
        elif val >= 6:
            bad_poles += 1
        if val != 4 and len(pole_pos) < max_poles_listed:
            pole_pos.append([round(to_mm(c), 2) for c in v.co] + [val])
    lo = [min(v.co[i] for v in bm.verts) for i in range(3)] if bm.verts else [0, 0, 0]
    hi = [max(v.co[i] for v in bm.verts) for i in range(3)] if bm.verts else [0, 0, 0]
    base_dims = [round(to_mm((hi[i] - lo[i]) * obj.scale[i]), 3) for i in range(3)]
    bm.free()

    subs = [m for m in obj.modifiers if m.type == "SUBSURF"]
    saved = [(m, m.show_viewport) for m in subs]
    for m in subs:
        m.show_viewport = False
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    pre_tri, pre_quad, pre_ngon = _topo(me.polygons)
    bm_ev = bmesh.new()
    bm_ev.from_mesh(me)
    pre_boundary = sum(1 for e in bm_ev.edges if e.is_boundary)
    bm_ev.free()
    ev.to_mesh_clear()
    for m, s in saved:
        m.show_viewport = s
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    ev = obj.evaluated_get(dg)
    final_faces = len(ev.to_mesh().polygons)
    ev.to_mesh_clear()

    subsurf_ok = any(m.levels >= 2 and m.render_levels >= 2 for m in subs)
    smooth_ok = gen_smooth if generated else all(p.use_smooth for p in obj.data.polygons)
    scale_ok = all(abs(s - 1.0) < 1e-6 for s in obj.scale)
    eval_dims = [round(to_mm(d), 3) for d in obj.dimensions]

    fails = []
    if tri: fails.append(f"{tri} triangles")
    if ngon: fails.append(f"{ngon} n-gons")
    if pre_tri or pre_ngon: fails.append(f"pre-subsurf stack creates {pre_tri} tris / {pre_ngon} n-gons")
    if nm: fails.append(f"{nm} non-manifold edges")
    if pre_boundary and not allow_open:
        fails.append(f"{pre_boundary} open boundary edges after mirror/solidify "
                     "(gap at mirror plane or unclosed shell; pass allow_open=True if intended)")
    if loose: fails.append(f"{loose} loose verts")
    if doubles: fails.append(f"{doubles} duplicate verts")
    if degenerate: fails.append(f"{degenerate} zero-area faces")
    if bad_poles: fails.append(f"{bad_poles} poles with valence >= 6")
    if not scale_ok: fails.append(f"unapplied scale {tuple(round(s, 4) for s in obj.scale)}")
    if not subsurf_ok: fails.append("no Subdivision modifier with levels>=2 and render>=2")
    if not smooth_ok: fails.append("not shade-smooth")
    if expect_mm:
        for axis, want, got in zip("XYZ", expect_mm, base_dims):
            if want is not None and abs(want - got) > tol_mm:
                fails.append(f"dim {axis}: expected {want} mm, base mesh is {got} mm")
    return {
        "object": obj.name, "pass": not fails, "fails": fails,
        "base_source": "evaluated (generator modifiers)" if generated else "mesh data",
        "base": {"verts": len(obj.data.vertices), "quads": quad, "tris": tri, "ngons": ngon,
                 "boundary_edges": boundary},
        "pre_subsurf": {"quads": pre_quad, "tris": pre_tri, "ngons": pre_ngon,
                        "open_boundary_edges": pre_boundary},
        "final_faces": final_faces,
        "poles": {"n3": n_poles, "e5": e_poles, "ge6": bad_poles, "sample_mm_xyz_valence": pole_pos},
        "dims_mm": {"base": base_dims, "evaluated": eval_dims},
        "modifiers": [f"{m.name}:{m.type}" for m in obj.modifiers],
    }


def audit_all(objs=None, **kw):
    objs = objs or [o for o in bpy.context.scene.objects if o.type == "MESH"]
    reports = [audit(o, **kw) for o in objs]
    return {"all_pass": all(r["pass"] for r in reports),
            "failing": [{"object": r["object"], "fails": r["fails"]} for r in reports if not r["pass"]],
            "total_final_faces": sum(r["final_faces"] for r in reports),
            "reports": reports}


# ------------------------------------------------------------ GAME BUDGET QA
def audit_game(obj, budget_tris=20000, max_materials=None, need_uv=True, allow_open=True,
               armature_required=False, body=None, expect_height_m=None, tol_m=0.03):
    """Quality gate for REAL-TIME GAME assets, in place of audit()'s
    film gate. The mesh as it is IS the game mesh: no Subdivision is expected (one is
    reported as a FAIL, it would multiply the budget), triangles are allowed (the engine
    triangulates; fan caps on small hidden ends are fine), open one-sided plates are allowed.

    Fails on: evaluated triangle count > budget_tris; n-gons (>4 sides: they triangulate
    unpredictably and shade badly); non-manifold edges (3+ faces on an edge); loose or
    duplicate verts; zero-area faces; unapplied scale; a Subdivision modifier; more
    materials than max_materials; no UV map (need_uv); no Armature modifier when
    armature_required; height off expect_height_m. With `body` (a closed mesh object the
    plates sit on) it also counts faces whose normal points INTO the body - they bake
    black under ambient occlusion - and fails if any connected part faces inward by
    area-weighted vote."""
    ensure_object_mode()
    dg = bpy.context.evaluated_depsgraph_get()
    dg.update()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    ev.to_mesh_clear()
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    tri, quad, ngon = _topo(bm.faces)
    nm = sum(1 for e in bm.edges if len(e.link_faces) > 2)
    wire = sum(1 for e in bm.edges if not e.link_faces)
    boundary = sum(1 for e in bm.edges if e.is_boundary)
    loose = sum(1 for v in bm.verts if not v.link_edges)
    doubles = len(bmesh.ops.find_doubles(bm, verts=bm.verts[:], dist=1e-7)["targetmap"])
    degenerate = sum(1 for f in bm.faces if f.calc_area() < 1e-14)
    inward_parts = None
    if body is not None:
        from mathutils.bvhtree import BVHTree
        bb = bmesh.new()
        bb.from_mesh(body.data)
        tree = BVHTree.FromBMesh(bb)
        bb.free()
        bm.faces.ensure_lookup_table()
        seen, inward_parts = set(), 0
        for f0 in bm.faces:
            if f0.index in seen:
                continue
            comp, stack = [], [f0]
            seen.add(f0.index)
            while stack:
                f = stack.pop()
                comp.append(f)
                for e in f.edges:
                    for g in e.link_faces:
                        if g.index not in seen:
                            seen.add(g.index)
                            stack.append(g)
            vote = 0.0
            for f in comp:
                c = f.calc_center_median()
                loc, nor, _, _ = tree.find_nearest(c)
                if loc is None:
                    continue
                out = c - loc
                if out.length < 1e-4 or out.dot(nor) < 0:
                    out = nor
                vote += f.calc_area() * f.normal.dot(out.normalized())
            if vote < 0:
                inward_parts += 1
    bm.free()
    mats = len([m for m in obj.data.materials if m])
    subs = [m for m in obj.modifiers if m.type == "SUBSURF"]
    scale_ok = all(abs(s - 1.0) < 1e-6 for s in obj.scale)
    has_uv = bool(obj.data.uv_layers)
    has_arm = any(m.type == "ARMATURE" for m in obj.modifiers)
    height = obj.dimensions.z
    fails, notes = [], []
    if tris > budget_tris: fails.append(f"{tris} tris over the budget {budget_tris}")
    if ngon: fails.append(f"{ngon} n-gons")
    if nm: fails.append(f"{nm} non-manifold edges (3+ faces)")
    if wire: fails.append(f"{wire} wire edges")
    if loose: fails.append(f"{loose} loose verts")
    if doubles: fails.append(f"{doubles} duplicate verts")
    if degenerate: fails.append(f"{degenerate} zero-area faces")
    if not scale_ok: fails.append(f"unapplied scale {tuple(round(s, 4) for s in obj.scale)}")
    if subs: fails.append("a Subdivision modifier on a game mesh (it multiplies the budget; bake detail instead)")
    if max_materials is not None and mats > max_materials: fails.append(f"{mats} materials > {max_materials}")
    if need_uv and not has_uv: fails.append("no UV map")
    if armature_required and not has_arm: fails.append("no Armature modifier")
    if inward_parts: fails.append(f"{inward_parts} connected parts face INTO the body (they bake black)")
    if expect_height_m is not None and abs(height - expect_height_m) > tol_m:
        fails.append(f"height {height:.3f} m, expected {expect_height_m} m")
    if boundary and not allow_open: fails.append(f"{boundary} open boundary edges")
    if boundary and allow_open: notes.append(f"{boundary} open boundary edges (one-sided plates, allowed)")
    if tri: notes.append(f"{tri} triangles in the base mesh (allowed; keep them off silhouettes and joints)")
    return {"object": obj.name, "pass": not fails, "fails": fails, "notes": notes,
            "tris": tris, "budget": budget_tris, "base": {"quads": quad, "tris": tri, "ngons": ngon},
            "materials": mats, "uv": has_uv, "armature": has_arm, "height_m": round(height, 3),
            "inward_parts": inward_parts}
