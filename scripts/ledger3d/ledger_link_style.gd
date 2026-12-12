class_name LedgerLinkStyle
extends RefCounted
## The LEDGER galaxy's links as strands: each link split into its strands, their
## widths by flow or count, colours by cluster or kind, the lineage's light and
## the rest's fade, rebuilt on a restyle and relaid as the stars move.
## LedgerView3D makes one (`link_style`) over its Links mesh.

## The view whose state and camera the links follow.
var host: LedgerView3D
var mesh: MeshInstance3D
## Every strand of every link, styled at the last restyle (ends refreshed as the chart moves).
var styled: Array = []
## LedgerLinkMesh.arrays of `styled`, its ends moved in place while settling.
var arrays: Array = []
## The window scale `styled` was styled at.
var styled_ws := 0.0


func _init(view: LedgerView3D, links_mesh: MeshInstance3D) -> void:
	host = view
	mesh = links_mesh


## Styles every link afresh (a new snapshot, selection, cluster or window
## scale) and draws it.
func rebuild() -> void:
	styled = build_strands()
	styled_ws = host.window_scale()
	arrays = LedgerLinkMesh.arrays(styled)
	host.st.segs = styled.filter(func(seg: Dictionary) -> bool: return not (seg["a"] as Vector3).is_equal_approx(seg["b"]))
	mesh.mesh = LedgerLinkMesh.mesh_of(arrays)
	host.update_link_uniforms()


## Re-lays the links where their stars now stand, their styling kept (a
## settling or dragged chart): only the ends move. A link whose two ends meet
## draws nothing (its quad has no length) and is not picked.
func relay() -> void:
	var ends: Array = []
	host.st.segs = []
	for seg: Dictionary in styled:
		var a: Vector3 = host.st.drawn.get(String(seg["a_id"]), seg["a"])
		var b: Vector3 = host.st.drawn.get(String(seg["b_id"]), seg["b"])
		seg["a"] = a
		seg["b"] = b
		ends.append([a, b])
		if not a.is_equal_approx(b):
			host.st.segs.append(seg)
	if styled.is_empty():
		return
	LedgerLinkMesh.move_ends(arrays, ends)
	mesh.mesh = LedgerLinkMesh.mesh_of(arrays)


func running_links() -> Dictionary:
	var out := {}
	for lp: Dictionary in host.st.snap.get("loops", []):
		if bool(lp["running"]):
			for t: String in lp["links"]:
				out[t] = String(lp["kind"])
	return out


func pair_key(l: Dictionary) -> Array:
	var key := [String(l["from"]), String(l["to"])]
	key.sort()
	return key


func build_strands() -> Array:
	var out: Array = []
	var pairs := {}
	for l: Dictionary in host.st.snap.get("links", []):
		var key := pair_key(l)
		pairs[key] = int(pairs.get(key, 0)) + 1
	var running := running_links()
	var ws := host.window_scale()
	for l: Dictionary in host.st.snap.get("links", []):
		var a_id := String(l["from"])
		var b_id := String(l["to"])
		if not host.st.drawn.has(a_id) or not host.st.drawn.has(b_id):
			continue
		var a: Vector3 = host.st.drawn[a_id]
		var b: Vector3 = host.st.drawn[b_id]
		var cols := link_colours(l)
		var alpha := ink(l) * pow(link_fade(l), 2.2)
		var wide := host.st.repo.bal("ledger_focus_width") if lit_web(l) else 1.0
		var key := pair_key(l)
		var pair_shift := 0.0
		if int(pairs[key]) > 1:
			pair_shift = host.st.repo.bal("ledger_pair_offset_px") * (1.0 if a_id == key[0] else -1.0)
		var planned := String(l["status"]) == "planned" or bool(l.get("vacant", false))
		var speed := 0.0
		if not planned and host.look(l) == "flow" and l["flow"] != null and int(l["flow"]) > 0:
			var t := inverse_lerp(host.st.repo.bal("ledger_link_min_px"), host.st.repo.bal("ledger_link_max_px"), width_px(l))
			speed = host.st.repo.bal("ledger_light_speed") * (0.4 + 0.6 * clampf(t, 0.0, 1.0))
		var glow := {"virtuous": 1, "vicious": 2}.get(String(running.get(String(l["type"]), "")), 0) as int
		for st: Array in split(l):
			out.append({"id": String(st[0]), "link": String(l["id"]), "a_id": a_id, "b_id": b_id, "a": a, "b": b,
				"a_star": LedgerStarMotion.link_star(a_id, float(host.st.size[a_id]), a_id == host.st.selected),
				"b_star": LedgerStarMotion.link_star(b_id, float(host.st.size[b_id]), b_id == host.st.selected),
				"ca": Color(cols[0] as Color, alpha), "cb": Color(cols[1] as Color, alpha),
				"width_px": width_px(st[1]) * wide * ws, "shift_px": (float(st[2]) + pair_shift) * ws,
				"dashed": planned, "speed": speed, "glow": glow})
	return out


## The strands a link is drawn as: itself while its accounts agree; one per
## account when they differ — "<link id>#<i>", each its own width, side by side
## ledger_strand_gap_px apart edge to edge, the bundle centred on the link.
## Each entry is [thread id, the link as that strand, its shift in px].
func split(l: Dictionary) -> Array:
	var accs: Array = l.get("accounts", [])
	if accs.size() <= 1:
		return [[String(l["id"]), l, 0.0]]
	var items: Array = []
	var widths: Array[float] = []
	for acc: Dictionary in accs:
		var one := l.duplicate()
		one["flow"] = acc["value"]
		one["accounts"] = [acc]
		items.append(one)
		widths.append(width_px(one))
	var gap := host.st.repo.bal("ledger_strand_gap_px")
	var centres: Array[float] = [0.0]
	for i in range(1, items.size()):
		centres.append(centres[i - 1] + widths[i - 1] * 0.5 + gap + widths[i] * 0.5)
	var mid := (centres[0] - widths[0] * 0.5 + centres[-1] + widths[-1] * 0.5) * 0.5
	var out: Array = []
	for i in items.size():
		out.append(["%s#%d" % [l["id"], i], items[i], centres[i] - mid])
	return out


## The link a picked thread belongs to: a strand's id less its "#<i>".
static func link_id_of(thread_id: String) -> String:
	var at := thread_id.rfind("#")
	if at > 0 and thread_id.substr(at + 1).is_valid_int():
		return thread_id.substr(0, at)
	return thread_id


func width_px(l: Dictionary) -> float:
	match host.look(l):
		"tie", "kin":
			var feel := absf(float(l["flow"])) if l["flow"] != null else 0.0
			return lerpf(host.st.repo.bal("ledger_tie_min_px"), host.st.repo.bal("ledger_tie_max_px"),
				clampf(feel / host.st.repo.bal("ledger_tie_ref"), 0.0, 1.0))
		"structure":
			return count_width_px(l)
	if l["flow"] == null:
		return count_width_px(l)
	var f := float(l["flow"])
	if f <= 0.0:
		return host.st.repo.bal("ledger_link_min_px")
	var t := clampf(log(1.0 + f) / log(1.0 + host.st.repo.bal("ledger_thread_flow_ref")), 0.0, 1.0)
	return lerpf(host.st.repo.bal("ledger_link_min_px"), host.st.repo.bal("ledger_link_max_px"), t)


## A link with no figure (words only, or a structural tie) is as wide as
## how many links it stands for: log scale to ledger_link_count_ref.
func count_width_px(l: Dictionary) -> float:
	var n := maxf(float(l.get("count", 1)), 1.0)
	var t := clampf(log(1.0 + n) / log(1.0 + host.st.repo.bal("ledger_link_count_ref")), 0.0, 1.0)
	return lerpf(host.st.repo.bal("ledger_link_min_px"), host.st.repo.bal("ledger_link_max_px"), t)


## A link's two colours: its ends' clusters', yellowing with its report's
## age; a planned or vacant one grey. A court tie is no exception 
## (King Aldric's ties in tan, red and green "非常突兀，应该和周边类似"):
## its feeling is its width and its card, never a hue of its own.
func link_colours(l: Dictionary) -> Array:
	if String(l["status"]) == "planned" or bool(l.get("vacant", false)):
		return [host.st.pal["thread_planned"], host.st.pal["thread_planned"]]
	var ca: Color = host.st.cluster_col.get(host.cluster_of(String(l["from"])), host.st.pal["thread_live"])
	var cb: Color = host.st.cluster_col.get(host.cluster_of(String(l["to"])), host.st.pal["thread_live"])
	var accs: Array = l["accounts"]
	if not accs.is_empty():
		var age := clampf(float(int(host.st.snap["day"]) - int(accs[0]["day"])) / host.st.repo.bal("ledger_age_full_days"), 0.0, 1.0)
		ca = ca.lerp(host.st.pal["thread_aged"], age)
		cb = cb.lerp(host.st.pal["thread_aged"], age)
	return [ca, cb]


func ink(l: Dictionary) -> float:
	var accs: Array = l["accounts"]
	if accs.is_empty():
		return 1.0
	match String(accs[0]["level"]):
		"general":
			return host.st.repo.bal("ledger_ink_general")
		"basic":
			return host.st.repo.bal("ledger_ink_basic")
	return 1.0


## Whether a link is drawn ledger_focus_width wider: the selected star's
## web, or — at rest — the player's own web in their cluster, so the knot of
## their ties reads over the rest (Task 11 fix round 2, R4).
func lit_web(l: Dictionary) -> bool:
	var a := String(l["from"])
	var b := String(l["to"])
	if host.st.selected != "":
		return int(host.st.lineage_links.get(String(l["id"]), 0)) == LedgerLineage.FULL
	if not host.st.nodes.has(LedgerView3D.EGO_AT_REST) or (a != LedgerView3D.EGO_AT_REST and b != LedgerView3D.EGO_AT_REST):
		return false
	var c := host.cluster_of(LedgerView3D.EGO_AT_REST)
	return host.look(l) in ["tie", "kin"] or (host.cluster_of(a) == c and host.cluster_of(b) == c)


## How much of a link shows, as the EYE reads it (spec §6): the selected
## star's lineage lit (its far ties at ledger_lineage_far_fade) whatever the
## tab, the rest at ledger_focus_fade; at rest the court is read
## one person's web at a time (the player's ties lit, other ties at
## ledger_tie_rest_fade) and a link crossing clusters stands back at
## ledger_cross_rest_fade; a chosen cluster dims links that do not touch it.
func link_fade(l: Dictionary) -> float:
	var a := String(l["from"])
	var b := String(l["to"])
	var f := 1.0
	if host.st.selected != "":
		# a link of the selected lineage reads at its own level, whatever the
		# tab: the tab's dimming is only for what lies outside it
		match int(host.st.lineage_links.get(String(l["id"]), 0)):
			LedgerLineage.FULL:
				return 1.0
			LedgerLineage.FAR:
				return host.st.repo.bal("ledger_lineage_far_fade")
			_:
				f = host.st.repo.bal("ledger_focus_fade")
	elif host.st.nodes.has(LedgerView3D.EGO_AT_REST) and (host.look(l) in ["tie", "kin"] or (host.cluster_of(a) == host.cluster_of(LedgerView3D.EGO_AT_REST)
			and host.cluster_of(b) == host.cluster_of(LedgerView3D.EGO_AT_REST))):
		# at rest the player's own cluster (the court) is read one web at a
		# time: its ties AND its structure (member, sits) stand back unless
		# they touch the player (Task 11 fix round 1, F2)
		if a != LedgerView3D.EGO_AT_REST and b != LedgerView3D.EGO_AT_REST:
			f = host.st.repo.bal("ledger_tie_rest_fade")
	elif host.cluster_of(a) != host.cluster_of(b):
		f = host.st.repo.bal("ledger_cross_rest_fade")
	if host.st.cluster != "all" and host.cluster_of(a) != host.st.cluster and host.cluster_of(b) != host.st.cluster:
		f = minf(f, host.st.repo.bal("ledger_galaxy_other_fade"))
	return f
