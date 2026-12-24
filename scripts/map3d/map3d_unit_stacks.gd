class_name Map3DUnitStacks
extends RefCounted
## Which far symbols stand together as one stack of cards, and where the cards
## go when it is opened. Pure: points in, stacks out; the HUD keeps the last
## grouping (Map3DHudArmies). A stack counts units and is never handed their
## men, so it can give no hidden strength away.


## `points` as stacks. A stack stands on its LEAD's own
## ground — the household, then a land unit before a fleet, then the lower code —
## never on a centre between units, which could lie in the sea. A unit joins the
## nearest stack of its side whose lead is within `join` on both axes; one that
## `before` (code -> lead code) had there stays until it is past `leave`, so a
## small pan or zoom neither makes a stack nor breaks one.
static func group(points: Array[Map3DSymbolPoint], before: Dictionary, join: Vector2, leave: Vector2) -> Array[Map3DSymbolStack]:
	var order := points.duplicate()
	order.sort_custom(func(a: Map3DSymbolPoint, b: Map3DSymbolPoint) -> bool:
		if a.royal != b.royal: return a.royal
		if a.naval != b.naval: return b.naval
		return a.code < b.code)
	var out: Array[Map3DSymbolStack] = []
	for p: Map3DSymbolPoint in order:
		var home: Map3DSymbolStack = null
		var nearest := INF
		for stack in out:
			var lead := stack.lead
			if lead.side != p.side: continue
			var gap := (p.pos - lead.pos).abs()
			var held: bool = before.get(p.code, "") == lead.code
			var reach := leave if held else join
			var far := -1.0 if held else gap.length()
			if gap.x < reach.x and gap.y < reach.y and far < nearest:
				home = stack
				nearest = far
		if home == null: out.append(Map3DSymbolStack.new(p))
		else: home.members.append(p)
	return out


## The member on top: the household, else the first of the commonest arm.
static func top(members: Array[Map3DSymbolPoint]) -> Map3DSymbolPoint:
	var count: Dictionary[String, int] = {}
	for m in members: count[m.arm] = count.get(m.arm, 0) + 1
	var best := members[0]
	if best.royal: return best
	for m in members:
		if count[m.arm] > count[best.arm]: best = m
	return best


## Where `count` cards of `cell` stand round their place, as offsets: evenly on
## rings a card's diagonal apart, the place itself left open.
static func fan(count: int, cell: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	var step := cell.length()
	var ring := 1
	while out.size() < count:
		# neighbours on a ring are a whole diagonal apart, so no two cards can touch
		var room := int(floor(TAU / (2.0 * asin(0.5 / ring)) + 0.001))
		var here := mini(room, count - out.size())
		for i: int in here: out.append(Vector2.UP.rotated(TAU * i / here) * step * ring)
		ring += 1
	return out
