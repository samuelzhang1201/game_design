class_name Map3DDuelPairing
extends RefCounted
## Who fights whom this frame (Map3DDuelDriver's pairing): in each fight of the kernel's day the
## front men of the two blocks pair with the foe they stand before, nearest first, wherever a blow
## of either reaches the other; a pair keeps its exchange while it does. Whoever is left over
## stands ready in his place. Static: it reads the driver's pairs and returns the frame's.


## The front figures of one of the kernel's fights that stand in their places (Map3DDuelDriver.gather).
class Fight:
	var a: Array[Map3DDuellist] = []  ## the attacking side's
	var b: Array[Map3DDuellist] = []
	var loose: Array[Map3DDuellist] = []  ## those who strike, with no foe of their own to pair with


## The frame's pairs of `fights`, "a's key|b's key" -> its two figures (Map3DDuellist.pair), given
## the pairs fighting now (`pairs`).
static func pair_up(fights: Array[Fight], pairs: Dictionary[String, Map3DDuelBout.Pair]) -> Dictionary[String, Array]:
	var out: Dictionary[String, Array] = {}
	for fight in fights:
		var taken: Dictionary[String, bool] = {}
		for a in fight.a:
			for b in fight.b:
				var key := key_of(a, b)
				if pairs.has(key) and not taken.has(a.key) and not taken.has(b.key) and __meet(a, b):
					__take(out, taken, a, b)
		var free: Array = []
		for a in fight.a:
			for b in fight.b:
				if not taken.has(a.key) and not taken.has(b.key) and __meet(a, b):
					free.append([a.xz.distance_squared_to(b.xz), key_of(a, b), a, b])
		free.sort_custom(func(p: Array, q: Array) -> bool: return p[1] < q[1] if p[0] == q[0] else p[0] < q[0])
		for row: Array in free:
			if not taken.has(row[2].key) and not taken.has(row[3].key):
				__take(out, taken, row[2], row[3])
	return out


static func key_of(a: Map3DDuellist, b: Map3DDuellist) -> String:
	return "%s|%s" % [a.key, b.key]


static func __take(out: Dictionary[String, Array], taken: Dictionary[String, bool], a: Map3DDuellist, b: Map3DDuellist) -> void:
	out[key_of(a, b)] = Map3DDuellist.pair(a, b)
	taken[a.key] = true
	taken[b.key] = true


## Whether a blow of either reaches the other where they stand.
static func __meet(a: Map3DDuellist, b: Map3DDuellist) -> bool:
	return not Map3DDuel.strikes_from(a, b).is_empty() or not Map3DDuel.strikes_from(b, a).is_empty()
