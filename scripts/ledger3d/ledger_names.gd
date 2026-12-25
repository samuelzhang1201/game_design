class_name LedgerNames
extends RefCounted
## What the LEDGER galaxy's HUD writes over the stars: each star's drawn name
## (shortened by its type's rule), the hubs named when the view is wide, the
## clusters' titles, the selection's ring and the lineage's dashed paths.
## LedgerView3D makes one (`names`) over its Hud.

## The view whose state and camera the names follow.
var host: LedgerView3D
var hud: LedgerHud


func _init(view: LedgerView3D, view_hud: LedgerHud) -> void:
	host = view
	hud = view_hud


func update_hud() -> void:
	if host.st.repo == null:
		return
	var entries: Array = []
	var obstacles: Array = []
	var dimmed: Array = []   # the discs outside the selected star's lineage: its own ties' names may cross them
	var label_px := host.st.repo.bal("ledger_label_px")
	var strong_px := host.st.repo.bal("ledger_label_strong_px")
	var title_px := host.st.repo.bal("ledger_title_px")
	var lift := host.st.repo.bal("ledger_label_lift_px")
	var chrome := host.st.repo.bal("ledger_frame_top_px")
	var seen := seen()   # id -> [its screen place, its screen radius], for the stars in view
	var middle := Vector2.ZERO
	for id: String in seen:
		middle += seen[id][0] as Vector2
	if not seen.is_empty():
		middle /= float(seen.size())
	for id: String in seen:
		var at: Vector2 = seen[id][0]
		var r: float = seen[id][1]
		var outside := host.st.selected != "" and not host.st.near.has(id)
		(dimmed if outside else obstacles).append(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0))
	# The selected star first (always named, as a `keep` entry: never
	# pushed away from its own ring; when crowded it takes the least-covered
	# place round its own star), then the titles, the hubs (`keep` while not
	# dimmed), its neighbours and the hovered star.
	var named: Array[String] = []
	var big := {}   # names set in the larger size: the selected star and the hubs
	var keep := {}
	if host.st.selected != "":
		named.append(host.st.selected)
		big[host.st.selected] = true
		keep[host.st.selected] = true
	for id: String in hubs(seen):
		if not named.has(id):
			named.append(id)
		big[id] = true
		# a hub dimmed by the selection or the chosen cluster names itself
		# only where there is room: it never crosses a star to stand over
		# the web being read
		if host.star_colour(id).a >= 1.0:
			keep[id] = true
	if host.st.selected != "":
		# its lineage at full strength first; the far ties only where there
		# is room (they are dimmer, and a dimmed name drops rather than wander)
		for level: int in [LedgerLineage.FULL, LedgerLineage.FAR]:
			for id: String in host.st.near:
				if int(host.st.near[id]) == level and not named.has(id):
					named.append(id)
	if host.st.hovered != "" and not named.has(host.st.hovered):
		named.append(host.st.hovered)
	var titles: Array = []
	# Each cluster's title: over its highest star's disc and one
	# name line above that, set outward from the galaxy's middle — sideways,
	# and up but never down, nor into the screen's top chrome — so it never
	# sits on a star of its own.
	var members := {}   # cluster -> its stars in view, in their order
	for id: String in seen:
		(members.get_or_add(host.cluster_of(id), []) as Array).append(id)
	for row in host.st.repo.ledger_clusters:
		var c := row.cluster
		var n := 0
		var sum := Vector2.ZERO
		var left := INF
		var right := -INF
		var top := INF
		for id: String in members.get(c, []):
			var at: Vector2 = seen[id][0]
			var r: float = seen[id][1]
			n += 1
			sum += at
			left = minf(left, at.x)
			right = maxf(right, at.x)
			top = minf(top, at.y - r)
		if n == 0:
			continue
		var out := (sum / float(n) - middle).normalized()
		var title := "%s  ·  %d" % [Words.text(host.st.repo, null, row.named()), n]
		var place := Vector2((left + right) * 0.5, top - lift - label_px - title_px * 0.5)
		place += Vector2(out.x, minf(out.y, 0.0)) * title_px
		var half := title_width(title, title_px) * 0.5
		place.x = clampf(place.x, minf(half, host.size.x * 0.5), maxf(host.size.x - half, host.size.x * 0.5))
		place.y = maxf(place.y, chrome + title_px * 0.45)
		var ink: Color = (host.st.cluster_col[c] as Color).lerp(host.st.pal["label_ink"], LedgerView3D.TITLE_INK_BLEND)
		if host.st.cluster != "all" and c != host.st.cluster:
			ink.a = host.st.repo.bal("ledger_galaxy_other_fade")
		# the chosen cluster's title (every title in All) is `keep`: it may
		# cross a dimmed star of another cluster rather than go unnamed
		titles.append({"text": title, "strong": true, "title": true, "px": title_px, "ink": ink, "at": place,
			"keep": host.st.cluster == "all" or c == host.st.cluster})
	for id: String in named:
		var at: Variant = host.screen_pos_of(id)
		if at == null:
			continue
		var r := host.screen_radius(id)
		var px := strong_px if big.has(id) else label_px
		var e := {"id": id, "text": drawn_name(id), "px": px, "at": (at as Vector2) - Vector2(0, r + lift),
			"alt": (at as Vector2) + Vector2(0, r + lift + px), "beside": [at, r],
			"strong": id == host.st.selected or int(host.st.near.get(id, 0)) == LedgerLineage.FULL}
		# a star's gauges only for the selected and the hovered star (a row on
		# every hub only repeated the next)
		if id == host.st.selected or id == host.st.hovered:
			e["gauges"] = host.st.stars[id].gauges
		if keep.has(id):
			e["keep"] = true
		# a dimmed star's name dims with it
		var fade := host.star_colour(id).a
		if fade < 1.0 and id != host.st.selected:
			e["ink"] = Color(host.st.pal["label_ink"] as Color, 0.8 * fade)
		if id == host.st.selected:
			e["ring"] = r + host.st.repo.bal("ledger_ring_px") * LedgerView3D.RING_GAP_RINGS
			e["ring_at"] = at
			e["beside"] = [at, float(e["ring"]) + host.st.repo.bal("ledger_ring_px")]  # clear of its ring
			e["first"] = true  # placed first; no other name touches its label
		if id == host.st.selected or int(host.st.near.get(id, 0)) == LedgerLineage.FULL:
			e["lit"] = true    # off the planned dashes where a near place allows
		elif fade < 1.0:
			e["dim"] = true    # a ghost name drops rather than wander
		entries.append(e)
	var first := 1 if host.st.selected != "" and not entries.is_empty() and entries[0].has("ring") else 0
	entries = entries.slice(0, first) + titles + entries.slice(first)
	hud.show_entries(entries, obstacles, [Rect2(0.0, -host.size.y, host.size.x, host.size.y + chrome)], Rect2(Vector2.ZERO, host.size),
		dash_paths(), dimmed)


## The planned (dashed) links on the screen, [a, b] in design px: a lit label
## keeps off them where a near place allows.
func dash_paths() -> Array:
	var out: Array = []
	for seg: Dictionary in host.st.segs:
		if not bool(seg["dashed"]):
			continue
		var a: Variant = host.screen_pos_of(String(seg["a_id"]))
		var b: Variant = host.screen_pos_of(String(seg["b_id"]))
		if a != null and b != null:
			out.append([a, b])
	return out


## Whether a star may be an always-named hub: its type's `hub` is not 0, and
## in a chosen cluster it is that cluster's.
func may_be_hub(id: String) -> bool:
	if host.st.cluster != "all" and host.cluster_of(id) != host.st.cluster:
		return false
	return bool(host.st.hub_type.get(host.st.stars[id].type, true))


## The name a star is DRAWN with in the galaxy: its label less the words its
## type already says — the type's `short_name` in ledger_object_types.csv,
## a pattern whose `*` is the part kept, optionally followed by " -> " and a
## template the kept part is set in ("Supply line from * -> Supplies from *":
## "Supply line from Altnesbury to 10th (Rothbridbu) Foot" is drawn "Supplies
## from Altnesbury to 10th (Rothbridbu) Foot", so a supply line never reads as
## its unit); a label
## that does not match — or would leave a blank name — is kept whole. The
## card and the tooltip keep the full label.
func drawn_name(id: String) -> String:
	var label := String(host.st.stars[id].label)
	var type := Ledger.type_row(host.st.repo, host.st.stars[id].type)
	var rule := Words.text(host.st.repo, null, type.shortened()) if type != null else ""
	var pattern := rule.get_slice(" -> ", 0)
	var template := rule.get_slice(" -> ", 1) if rule.contains(" -> ") else "*"
	var star := pattern.find("*")
	if star < 0:
		return label
	var head := pattern.substr(0, star)
	var tail := pattern.substr(star + 1)
	if label.length() > head.length() + tail.length() and label.begins_with(head) and label.ends_with(tail):
		var kept := label.substr(head.length(), label.length() - head.length() - tail.length()).strip_edges()
		var short := template.replace("*", kept).strip_edges()
		if short != "":
			return short
	return label


## The stars in view: id -> [its screen place (design px), its screen radius]
## (screen_pos_of and host.screen_radius, the window's scale read once).
func seen() -> Dictionary:
	var seen := {}
	var ws := host.window_scale()
	var view := Rect2(Vector2.ZERO, host.size)
	var cap_px := host.st.repo.bal("ledger_star_max_px") * ws
	for id: String in host.st.order:
		var p: Vector3 = host.st.drawn[id]
		if host.camera().is_position_behind(p):
			continue
		var at := host.camera().unproject_position(p) / ws
		if not view.has_point(at):
			continue
		var mpp := host.m_per_px_at(p)
		seen[id] = [at, minf(float(host.st.size[id]), cap_px * mpp) / mpp / ws]
	return seen


## The `ledger_label_hubs` largest stars in view (always named),
## largest first, ties by id.
func hubs(seen: Dictionary = {}) -> Array[String]:
	if seen.is_empty():
		seen = seen()
	# in a chosen cluster only its own stars are hubs (another cluster's
	# star named as a hub would read as one of this cluster's)
	# a type whose stars only mirror another's (`hub` 0 in
	# ledger_object_types.csv: a supply line mirrors its regiment) is never
	# an always-named hub; it is named on hover and selection
	# the largest few kept in order as the stars go by (no sort of every
	# star) — largest first, ties by id
	var want := int(host.st.repo.bal("ledger_label_hubs"))
	var out: Array[String] = []
	var sizes: Array[float] = []
	for id: String in host.st.order:
		if not seen.has(id) or not may_be_hub(id):
			continue
		var r := float(host.st.size[id])
		var at := out.size()
		while at > 0 and (sizes[at - 1] < r or (sizes[at - 1] == r and out[at - 1] > id)):
			at -= 1
		if at >= want:
			continue
		out.insert(at, id)
		sizes.insert(at, r)
		if out.size() > want:
			out.resize(want)
			sizes.resize(want)
	return out


## A title's width in design px, measured in the title font as the HUD cull
## measures it.
func title_width(text: String, px: float) -> float:
	if host.st.title_font == null:
		return float(text.length()) * px * 0.55
	return host.st.title_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x
