class_name CourierNews
extends RefCounted
## The news bar's lines of the couriers' events (CourierSystem.event_of), and whom a courier rides to in words.


## The news bar's lines for a batch of courier events (setting_out's, or a
## day's ride_day), in order. A decree's couriers are said as the DECREE, not
## one by one: their setting out is ONE line per decree ("The decree on <law>
## is sent: N couriers."), their deliveries and weather nothing, and the
## event that closes the decree (`reach`, LawDecrees.close_rides) ONE line —
## "is in force everywhere" when it reached every place, else how many it
## reached. A decree's couriers set aside, lost or out of time in the batch
## are ONE counted line ("N couriers of the decree on <law> were set aside"),
## a lone one its `headline`, and one that a house lays aside is said by its place — so an event that overrides a riding decree is
## no flood. Every other courier is said by `headline`. The lines are
## messages.
static func news(repo: DataRepository, events: Array) -> Array:
	var counts := {}
	var missed := {}  # law#decree_id -> [set aside, lost or out of time]
	for e: Dictionary in events:
		if not e.has("law"):
			continue
		var k := "%s#%d" % [String(e["law"]), int(e.get("decree_id", 0))]
		var type := String(e.get("type", ""))
		if type == "set_out":
			counts[k] = int(counts.get(k, 0)) + 1
		elif type in ["stale", "lost", "fuse"]:
			var m: Array = missed.get(k, [0, 0])
			m[0 if type == "stale" else 1] += 1
			missed[k] = m
	var out: Array = []
	var said := {}
	for e: Dictionary in events:
		if not e.has("law"):
			var line: Variant = headline(repo, e)
			if not Msg.is_blank(line):
				out.append(line)
			continue
		var law := String(e["law"])
		var k := "%s#%d" % [String(e["law"]), int(e.get("decree_id", 0))]
		match String(e.get("type", "")):
			"set_out":
				if not said.has(k):
					said[k] = true
					var n := int(counts[k])
					out.append(Msg.make("news.decree.sent", {"law_label": law, "n": n}))
			"laid_aside":
				out.append(headline(repo, e))
			"stale", "lost", "fuse":
				var m: Array = missed[k]
				if int(m[0]) + int(m[1]) == 1:
					out.append(headline(repo, e))
				elif not said.has("missed " + k):
					said["missed " + k] = true
					var p := {"count": int(m[0]) + int(m[1]), "law_label": law}
					out.append(Msg.make("news.decree.set_aside", p) if int(m[1]) == 0
						else (Msg.make("news.decree.lost", p) if int(m[0]) == 0
						else Msg.make("news.decree.set_aside_or_lost", p)))
		if e.has("reach"):
			var r: Dictionary = e["reach"]
			var p := {"law_label": law, "reached": int(r["reached"]), "total": int(r["total"]), "n": int(r["days"])}
			if int(r["reached"]) >= int(r["total"]):
				out.append(Msg.make("news.decree.in_force_everywhere", p))
			else:
				out.append(Msg.make("news.decree.reached", p))
	return out.filter(func(l: Variant) -> bool: return not Msg.is_blank(l))


## The news bar's line for a ride_day event, a message ("" for none).
static func headline(repo: DataRepository, e: Dictionary) -> Variant:
	if e.has("law"):
		return __law_headline(repo, e)
	if e.has("house"):
		match String(e.get("type", "")):
			"set_out":
				return Msg.make("news.courier.summons_rides", {"house": String(e["house"])})
			"delivered":
				return Msg.make("news.courier.summons_delivered", {"house": String(e["house"])})
			"fuse":
				return Msg.make("news.courier.summons_fuse", {"house": String(e["house"])})
		return ""
	if e.has("battle_place"):
		return __report_headline(repo, e)
	var regiment: Variant = recipient(String(e.get("regiment", "")))
	match String(e.get("type", "")):
		"set_out":
			if not Msg.is_blank(e.get("place", "")):
				if int(e.get("capital", 0)) == 1:
					return Msg.make("news.courier.spy_leaves_capital", {"place": e["place"]})
				return Msg.make("news.courier.spy_rides", {"place": e["place"]})
			if String(e.get("town", "")) != "":
				if int(e.get("capital", 0)) == 1:
					return Msg.make("news.courier.supply_leaves_capital", {"town": String(e["town"]), "regiment": regiment})
				return Msg.make("news.courier.supply_rides", {"town": String(e["town"]), "regiment": regiment})
			if int(e.get("capital", 0)) == 1:
				return Msg.make("news.courier.leaves_capital", {"regiment": regiment})
			return Msg.make("news.courier.rides", {"regiment": regiment})
		"spy_report":
			return Msg.make("news.courier.spy_reports", {"place": e.get("place", "")})
		"delivered":
			if String(e.get("town", "")) != "":
				return Msg.make("news.courier.supply_delivered", {"regiment": regiment, "town": String(e["town"])})
			if Msg.is_message(regiment):
				return Msg.make("news.courier.letter_delivered", {"recipient": regiment})
			return Msg.make("news.courier.delivered", {"regiment": regiment})
		"stale":
			return Msg.make("news.courier.stale", {"regiment": regiment})
		"lapsed":
			return Msg.make("news.courier.seat_lapsed", {"regiment": regiment})
		"lost":
			return Msg.make("news.courier.lost", {"regiment": regiment})
		"fuse":
			if not Msg.is_blank(e.get("place", "")):
				return Msg.make("news.courier.spy_fuse", {"place": e["place"]})
			if Msg.is_message(regiment):
				return Msg.make("news.courier.letter_fuse", {"recipient": regiment})
			return Msg.make("news.courier.fuse", {"regiment": regiment})
		"slow":
			var wx: Variant = Weather.label_of(repo, String(e.get("weather", "")))
			if not Msg.is_blank(e.get("place", "")):
				return Msg.make("news.courier.spy_slow", {"place": e["place"], "weather_lower": wx})
			return Msg.make("news.courier.slow", {"regiment": regiment, "weather_lower": wx})
	return ""


## The line for a battle report's courier: it names the battle's place.
static func __report_headline(repo: DataRepository, e: Dictionary) -> Variant:
	var words := {"place": e["battle_place"]}
	match String(e["type"]):
		"set_out":
			return Msg.make("news.courier.report_rides", words)
		"delivered":
			return Msg.make("news.courier.report_delivered", words)
		"fuse":
			return Msg.make("news.courier.report_fuse", words)
		"slow":
			words["weather_lower"] = Weather.label_of(repo, String(e["weather"]))
			return Msg.make("news.courier.report_slow", words)
	return ""


## A decree's courier in the news (headline): the law by its label, the
## place by its name.
static func __law_headline(repo: DataRepository, e: Dictionary) -> Variant:
	var law := String(e["law"])
	var target := String(e.get("regiment", ""))
	var place := LawDecrees.place_label(repo, null, target)
	var to_place := target.begins_with(LawsHeld.PROVINCE_PREFIX) or target.begins_with(LawsHeld.TOWN_PREFIX)
	match String(e.get("type", "")):
		"set_out":
			if int(e.get("capital", 0)) == 1:
				return Msg.make("news.decree.courier_leaves_capital", {"place": place, "law_label": law})
			return Msg.make("news.decree.courier_rides", {"place": place, "law_label": law})
		"delivered":
			return Msg.make("news.decree.in_force_at", {"law_label": law, "place": place})
		"stale":
			return Msg.make("news.decree.stale", {"law_label": law, "place": place})
		"laid_aside":
			return Msg.make("news.decree.laid_aside", {"law_label": law, "place": place})
		"lost":
			if not to_place:
				return Msg.make("news.decree.unit_gone", {"law_label": law, "place": place})
			if target.begins_with(LawsHeld.PROVINCE_PREFIX):
				return Msg.make("news.decree.province_lost", {"law_label": law, "place": place})
			return Msg.make("news.decree.no_host", {"law_label": law, "place": place})
		"fuse":
			return Msg.make("news.decree.fuse", {"law_label": law, "place": place})
		"slow":
			var wx: Variant = Weather.label_of(repo, String(e.get("weather", "")))
			return Msg.make("news.decree.slow", {"law_label": law, "place": place, "weather_lower": wx})
	return ""


## Whom a courier's `target` names, for a line's {regiment}: the king ("" for a
## battle report, "king" for a prisoner letter's answer) and a foreign court
## ("realm:<kingdom>") as messages, else the regiment's code.
static func recipient(target: String) -> Variant:
	if target in ["", Courier.TO_KING]:
		return Msg.make("courier.to_king")
	if target.begins_with(Courier.TO_REALM):
		return Msg.make("courier.to_court", {"kingdom": target.trim_prefix(Courier.TO_REALM)})
	return target
