class_name Map3DDuelPairing
extends RefCounted
## Who fights whom this frame (Map3DDuelDriver's pairing): in each battle the
## pairs already fighting keep their exchange while both stand within reach,
## the free front figures pair across (Map3DDuel.pairs) or, in the scrum, by
## lane (Map3DDuelScrum.pair), and a front figure left over guards toward a foe.
## Static: it reads the driver's pairs and returns the frame's wanted pairs and
## waiting figures; the driver keeps them.


## {"wanted": key -> [figure, figure], "waiting": key -> {f, foes}} for `battles`
## (Map3DDuelDriver.gather), given the pairs fighting now and the scrum's passes `due`.
static func pair_up(battles: Array, pairs: Dictionary, scrum: Map3DDuelScrum, due: Variant, tune: Dictionary) -> Dictionary:
	var wanted: Dictionary = {}
	var waiting: Dictionary = {}  ## key -> {f, foes}: this frame's front figures left unpaired
	for battle: Dictionary in battles:
		if int(battle["rounds"]) <= 0 or not (battle["a"] + battle["b"]).any(func(f: Dictionary) -> bool: return Map3DDuel.strikes(f["art"])):
			continue  # no one there strikes (archers against archers): they keep their blocks
		var figs: Dictionary = {}
		var h := 0.0
		for f: Dictionary in battle["a"] + battle["b"]:
			figs[f["key"]] = f
			h = maxf(h, float(f["h"]))
		var reach := float(tune["reach_h"]) * h
		var taken: Dictionary = {}
		if battle.get("scrum", false):
			scrum.pair(battle, figs, pairs, wanted, taken, tune, h, due)
		for key: String in ({} if battle.get("scrum", false) else pairs):  # a pair whose two figures still stand within reach keeps its exchange
			var ka := String(pairs[key]["figs"][0]["key"])
			var kb := String(pairs[key]["figs"][1]["key"])
			if figs.has(ka) and figs.has(kb) and not taken.has(ka) and not taken.has(kb) \
					and (figs[ka]["xz"] as Vector2).distance_to(figs[kb]["xz"]) <= reach:
				wanted[key] = [figs[ka], figs[kb]]
				taken[ka] = true
				taken[kb] = true
		var free := func(side: Array) -> Array: return side.filter(func(f: Dictionary) -> bool: return not taken.has(f["key"]))
		for p: Dictionary in ([] if battle.get("scrum", false) else Map3DDuel.pairs(free.call(battle["a"]), free.call(battle["b"]), battle["across"], reach)):
			wanted["%s|%s" % [p["a"], p["b"]]] = [figs[p["a"]], figs[p["b"]]]
			taken[p["a"]] = true
			taken[p["b"]] = true
		Map3DDuel.drop_strikeless(wanted, taken)
		for side: String in ["a", "b"]:  # no one fights air: the front left over guards toward a foe
			var foes: Array = battle["b" if side == "a" else "a"]
			if foes.is_empty():
				continue
			for f: Dictionary in battle[side]:
				if not taken.has(f["key"]) and Map3DDuel.strikes(f["art"]):  # one that only takes blows keeps its piece's action
					waiting[f["key"]] = {"f": f, "foes": foes}
	return {"wanted": wanted, "waiting": waiting}
