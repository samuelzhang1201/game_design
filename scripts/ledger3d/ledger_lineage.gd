# scripts/ledger3d/ledger_lineage.gd
class_name LedgerLineage
extends RefCounted
## A selected star's LINEAGE (the hybrid): what the LEDGER lights when a star is
## clicked, not only its neighbours. Pure: a snapshot in, levels out.
##
## a. every link of the selected star itself (any look) — FULL;
## b. the FLOW chain: from the selected star itself, the links whose look is
##    `flow` followed in one direction to the end — downstream from → to,
##    upstream to → from, never turning back mid-walk — FULL. Its whole
##    upstream and downstream, never its SIBLINGS: an upstream star's other outflows, a
##    downstream star's other inflows are not walked;
## b'. from a neighbour joined by a STRUCTURE link only (a regiment's town or
##    province, a manor's province), its flow chain UPSTREAM to the end — what
##    feeds the place the star stands in (a clicked regiment shows what is
##    upstream of it) — FULL; never its downstream, whose other ends are the
##    star's siblings;
## c. people's ties: links whose look is `tie` or `kin` walked `tie_hops` from
##    the selected star, the hops past the first FAR (drawn dimmer);
## d. structure is never followed past the first hop; everything else is not
##    in the lineage.

const FULL := 1
const FAR := 2


## {"stars": {id: FULL|FAR}, "links": {link id: FULL|FAR}} for `id` in
## `snap` (Ledger.galaxy's nodes and links); `look_of` maps a link to its
## look (flow / tie / kin / structure). A planned link counts at the first
## hop only when `with_planned` (the camera's frame leaves it out); it is
## never walked further. Empty when `id` is not a star of the snapshot.
static func of(snap: Dictionary, id: String, look_of: Callable, tie_hops: int = 2,
		with_planned: bool = true) -> Dictionary:
	var stars := {}
	var links := {}
	var known := false
	for n: Dictionary in snap.get("nodes", []):
		if String(n["id"]) == id:
			known = true
			break
	if not known:
		return {"stars": stars, "links": links}
	var out_flow := {}   # star -> [link] whose look is flow, leaving it
	var in_flow := {}    # star -> [link] whose look is flow, entering it
	var ties := {}       # star -> [link] whose look is tie or kin
	var touching: Array[LedgerLink] = []
	for l: LedgerLink in snap.get("links", []):
		if l.touches(id) and (with_planned or not l.planned):
			touching.append(l)
		if l.planned:
			continue
		var look := String(look_of.call(l))
		if look == "flow":
			_push(out_flow, l.from, l)
			_push(in_flow, l.to, l)
		elif look == "tie" or look == "kin":
			_push(ties, l.from, l)
			_push(ties, l.to, l)
	stars[id] = FULL
	# a. every link of the star itself
	var flow_nb := {}     # neighbours joined by a live flow link
	var struct_nb := {}   # neighbours joined by a live structure link
	for l in touching:
		links[l.id] = FULL
		var other := l.other_end(id)
		stars[other] = FULL
		if l.planned:
			continue
		match String(look_of.call(l)):
			"flow":
				flow_nb[other] = true
			"structure":
				struct_nb[other] = true
	# b. the flow chain, down and up, from the star alone
	var starts: Array[String] = [id]
	_walk(starts, out_flow, stars, links)
	_walk(starts, in_flow, stars, links)
	# b'. upstream from each structure-only neighbour
	var places: Array[String] = []
	for nb: String in struct_nb:
		if not flow_nb.has(nb):
			places.append(nb)
	_walk(places, in_flow, stars, links)
	# c. the ties, hop by hop; the hops past the first FAR
	var ring: Array[String] = [id]
	var seen := {id: true}
	for hop in range(1, tie_hops + 1):
		var level := FULL if hop == 1 else FAR
		var next: Array[String] = []
		for s: String in ring:
			for l: LedgerLink in ties.get(s, []):
				if not links.has(l.id):
					links[l.id] = level
				var other := l.other_end(s)
				if not stars.has(other):
					stars[other] = level
				if not seen.has(other):
					seen[other] = true
					next.append(other)
		ring = next
	return {"stars": stars, "links": links}


## Every star `starts` reach through `edges` (star -> [the links that leave it,
## or those that enter it]): one direction, to the end.
static func _walk(starts: Array[String], edges: Dictionary, stars: Dictionary, links: Dictionary) -> void:
	var queue: Array[String] = starts.duplicate()
	var seen := {}
	for s: String in starts:
		seen[s] = true
	var i := 0
	while i < queue.size():
		var s: String = queue[i]
		i += 1
		for l: LedgerLink in edges.get(s, []):
			links[l.id] = FULL
			var nxt := l.other_end(s)
			stars[nxt] = FULL
			if not seen.has(nxt):
				seen[nxt] = true
				queue.append(nxt)


static func _push(m: Dictionary, k: String, l: LedgerLink) -> void:
	var arr: Array = m.get(k, [])
	arr.append(l)
	m[k] = arr
