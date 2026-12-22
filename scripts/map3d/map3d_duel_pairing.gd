class_name Map3DDuelPairing
extends RefCounted
## Who fights whom this frame (Map3DDuelDriver's pairing): in each battle the
## pairs already fighting keep their exchange while both stand within reach,
## the free front figures pair across (Map3DDuel.pairs) or, in the scrum, by
## lane (Map3DDuelScrum.pair), and a front figure left over guards toward a foe.
## Static: it reads the driver's pairs and returns the frame's wanted pairs and
## waiting figures; the driver keeps them.


## A battle's figures that can duel this frame (Map3DDuelDriver.gather).
class Fight:
	var id := 0  ## the battle's
	var rounds := 0  ## how many it has fought: before its first nobody duels
	var a: Array[Map3DDuellist] = []  ## the attacking side's
	var b: Array[Map3DDuellist] = []
	var across := Vector2.ZERO  ## along the attackers' front
	var across_code := ""  ## the unit whose front that is
	var scrum := false  ## a mixed fight, both ranks in it

	## The figures of `side`, "a" or "b".
	func side(name: String) -> Array[Map3DDuellist]: return a if name == "a" else b
	func all() -> Array[Map3DDuellist]: return a + b


## Who fights and who waits this frame.
class Frame:
	var wanted: Dictionary[String, Array] = {}  ## pair key -> its two figures (Map3DDuellist.pair)
	var waiting: Dictionary[String, Map3DDuellist] = {}  ## key -> a front figure left unpaired
	var foes: Dictionary[String, Array] = {}  ## a waiting one's key -> the other side's figures


## The frame of `fights`, given the pairs fighting now (`pairs`: key -> Map3DDuelBout.Pair) and
## the scrum's passes `due`.
static func pair_up(fights: Array[Fight], pairs: Dictionary[String, Map3DDuelBout.Pair], scrum: Map3DDuelScrum, due: int,
		tune: Dictionary) -> Frame:
	var out := Frame.new()
	for fight in fights:
		if fight.rounds <= 0 or not fight.all().any(func(f: Map3DDuellist) -> bool: return Map3DDuel.strikes(f.art)):
			continue  # no one there strikes (archers against archers): they keep their blocks
		var figs: Dictionary[String, Map3DDuellist] = {}
		var h := 0.0
		for f in fight.all():
			figs[f.key] = f
			h = maxf(h, f.h)
		var taken: Dictionary = {}
		if fight.scrum:
			scrum.pair(fight, figs, pairs, out.wanted, taken, tune, h, due)
		else:
			_pair_front(fight, figs, pairs, out.wanted, taken, float(tune["reach_h"]) * h)
		Map3DDuel.drop_strikeless(out.wanted, taken)
		for side: String in ["a", "b"]:  # no one fights air: the front left over guards toward a foe
			var foes := fight.side("b" if side == "a" else "a")
			if foes.is_empty():
				continue
			for f in fight.side(side):
				if not taken.has(f.key) and Map3DDuel.strikes(f.art):  # one that only takes blows keeps its piece's action
					out.waiting[f.key] = f
					out.foes[f.key] = foes
	return out


## The front ranks' pairs: one whose two figures still stand within `reach` keeps its exchange, the free
## figures pair across the front.
static func _pair_front(fight: Fight, figs: Dictionary[String, Map3DDuellist], pairs: Dictionary[String, Map3DDuelBout.Pair],
		wanted: Dictionary[String, Array], taken: Dictionary, reach: float) -> void:
	for key in pairs:
		var a: Map3DDuellist = figs.get(pairs[key].figs[0].key)
		var b: Map3DDuellist = figs.get(pairs[key].figs[1].key)
		if a != null and b != null and not taken.has(a.key) and not taken.has(b.key) and a.xz.distance_to(b.xz) <= reach:
			wanted[key] = Map3DDuellist.pair(a, b)
			taken[a.key] = true
			taken[b.key] = true
	var free := func(f: Map3DDuellist) -> bool: return not taken.has(f.key)
	for pair: Array[Map3DDuellist] in Map3DDuel.pairs(fight.a.filter(free), fight.b.filter(free), fight.across, reach):
		wanted["%s|%s" % [pair[0].key, pair[1].key]] = pair
		taken[pair[0].key] = true
		taken[pair[1].key] = true
